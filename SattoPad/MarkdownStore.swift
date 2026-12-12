import AppKit
import Darwin
import Foundation
import UniformTypeIdentifiers

@MainActor
final class MarkdownStore: ObservableObject {
    static let shared = MarkdownStore()

    enum Phase: Equatable {
        case loading, ready, unavailable
    }

    /// A confirmed external change is recoverable only by copying the draft or explicitly
    /// discarding it. Other write failures may be retried without weakening that protection.
    enum SaveBlock: Equatable {
        case conflict
        case retryable
    }

    enum RecoveryTarget: Equatable {
        case current(UUID)
        case failedSwitch(UUID)

        var id: UUID {
            switch self {
            case .current(let id), .failedSwitch(let id): return id
            }
        }
    }

    struct SelectionFailure: Equatable {
        let id: UUID
        let message: String
    }

    @Published private(set) var text = ""
    @Published private(set) var phase = Phase.loading
    @Published private(set) var fileName = ""
    @Published private(set) var editorGeneration: UInt64 = 0
    @Published private(set) var isSaving = false
    @Published private(set) var isComposing = false
    private weak var composingEditor: NSTextView?
    @Published private(set) var saveBlock: SaveBlock?
    @Published private(set) var selectionFailure: SelectionFailure?
    @Published var lastErrorMessage: String?
    @Published var lastWarningMessage: String?

    var saveIsBlocked: Bool { saveBlock != nil }
    var unavailableSelectionID: UUID? { selectionFailure?.id }

    private struct Document {
        let reference: MemoFileReference
        let generation: UInt64
        var target: MemoTarget?
        var baseline: MemoSnapshot?
        var savedText = ""
        var canBootstrap = false
    }

    private struct WriteRequest {
        let generation: UInt64
        let target: MemoTarget
        let baseline: MemoSnapshot
        let text: String
    }

    // Document state has only one owner (the main actor). The worker never consults UI state.
    private let ioQueue = DispatchQueue(label: "dev.sattopad.markdown.io", qos: .utility)
    private lazy var disk = MemoDisk(queue: ioQueue)
    private let defaults: UserDefaults
    private let defaultURL: URL
    private let materializedKey = "sattoPad.builtInMemoMaterialized.v1"
    private var document: Document?
    private var nextSelection: MemoFileReference?
    private var saveTimer: DispatchWorkItem?
    private var timerVersion: UInt64 = 0
    private var flushWaiters: [(Bool) -> Void] = []
    private var reloadAfterWrite = false
    private var selectionIntent: UInt64 = 0

    init(defaults: UserDefaults = .standard, defaultURL: URL? = nil) {
        self.defaults = defaults
        self.defaultURL = defaultURL ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Documents/SattoPad/SattoPad.md")
    }

    var hasPendingChanges: Bool {
        guard let document else { return false }
        return text != document.savedText
    }

    var previewText: String {
        Self.previewText(text, phase: phase)
    }

    static func previewText(_ text: String, phase: Phase) -> String {
        switch phase {
        case .loading: return "メモを読み込み中…"
        case .ready: return text
        case .unavailable: return "メモを開けません。保存先とアクセス権を確認してください。"
        }
    }

    func loadOnLaunch(catalog: MemoCatalog? = nil) {
        let catalog = catalog ?? .shared
        guard let ref = catalog.selected else {
            phase = .unavailable
            lastErrorMessage = catalog.error
            return
        }
        activateMemoFile(ref)
    }

    func activateMemoFile(_ reference: MemoFileReference) {
        if document?.reference == reference {
            // A → B → A while A is saving: the latest selection cancels the queued switch.
            nextSelection = nil
            return
        }
        finishComposition()
        nextSelection = reference
        flush()
    }

    func editorDidChange(_ editor: NSTextView, generation: UInt64) {
        guard generation == editorGeneration, phase == .ready else { return }
        let marked = editor.hasMarkedText()
        if marked != isComposing {
            composingEditor = marked ? editor : nil
            isComposing = marked
        }
        guard !marked else { return }
        setTextAndScheduleAutosave(editor.string, generation: generation)
    }

    /// Finish only at an explicit boundary (close, switch, quit), never on the autosave timer.
    func finishComposition() {
        composingEditor?.unmarkText()
    }

    func setTextAndScheduleAutosave(_ newText: String, generation: UInt64? = nil) {
        guard phase == .ready, !reloadAfterWrite, generation == nil || generation == editorGeneration else { return }
        if text != newText {
            text = newText
        } else if saveBlock == nil || hasPendingChanges {
            return
        }
        if saveBlock != nil, !hasPendingChanges, let document, let target = document.target {
            saveBlock = nil
            installMonitor(target, generation: document.generation)
            return
        }
        if !isSaving, saveBlock == nil { scheduleSave() }
    }

    func saveNow() {
        finishComposition()
        flush()
    }

    func flush(_ completion: ((Bool) -> Void)? = nil) {
        if let completion { flushWaiters.append(completion) }
        cancelTimer()
        guard !isSaving else { return }
        guard hasPendingChanges else {
            completeFlush(success: true)
            return
        }
        guard !reloadAfterWrite, let document, let target = document.target, let baseline = document.baseline else {
            completeFlush(success: false)
            return
        }
        let request = WriteRequest(generation: document.generation, target: target, baseline: baseline, text: text)
        let disk = self.disk
        isSaving = true
        ioQueue.async { [weak self] in
            let result = Result { try disk.save(request.text, to: request.target, baseline: request.baseline) }
            DispatchQueue.main.async { [weak self] in
                self?.finishWrite(request, result: result)
            }
        }
    }

    func reloadFromDisk() {
        selectionIntent &+= 1
        guard let document else { return }
        cancelTimer()
        nextSelection = nil
        if isSaving {
            // Cannot retract a write already submitted. Discard/reload follows that serial write.
            reloadAfterWrite = true
            phase = .loading
        } else {
            startSelection(document.reference)
        }
    }

    private func finishWrite(_ request: WriteRequest, result: Result<MemoSnapshot, Error>) {
        guard document?.generation == request.generation else { return }
        isSaving = false
        if reloadAfterWrite, let reference = document?.reference {
            reloadAfterWrite = false
            completeFlush(success: false)
            startSelection(reference)
            return
        }
        switch result {
        case .success(let snapshot):
            document?.baseline = snapshot
            document?.savedText = request.text
            document?.canBootstrap = false
            markDefaultMaterialized(request.target)
            saveBlock = nil
            installMonitor(request.target, generation: request.generation)
            // The user may have typed again while the earlier immutable write was running.
            if hasPendingChanges && (nextSelection != nil || !flushWaiters.isEmpty) {
                flush()
            } else {
                completeFlush(success: true)
                if hasPendingChanges { scheduleSave() }
            }
        case .failure(let error):
            reportBlockedSave(error)
            completeFlush(success: false)
        }
    }

    private func completeFlush(success: Bool) {
        let callbacks = flushWaiters
        flushWaiters.removeAll()
        if success, let selection = nextSelection {
            nextSelection = nil
            startSelection(selection)
        }
        for completion in callbacks { completion(success) }
    }

    @discardableResult
    private func beginSelection(_ reference: MemoFileReference) -> UInt64 {
        cancelTimer()
        composingEditor = nil
        isComposing = false
        editorGeneration &+= 1
        let generation = editorGeneration
        phase = .loading
        fileName = reference.displayName
        text = ""
        saveBlock = nil
        selectionFailure = nil
        lastErrorMessage = nil
        lastWarningMessage = nil
        let canBootstrap = reference.bookmarkData == nil &&
            reference.url.standardizedFileURL == defaultURL.standardizedFileURL &&
            !defaults.bool(forKey: materializedKey)
        document = Document(reference: reference, generation: generation, canBootstrap: canBootstrap)
        return generation
    }

    private func startSelection(_ reference: MemoFileReference) {
        let generation = beginSelection(reference)
        let disk = self.disk
        ioQueue.async { [weak self] in
            disk.stopWatching()
            let result = Result { () -> (MemoTarget, MemoSnapshot) in
                let target = try MemoTarget(reference)
                return (target, try disk.read(target))
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.document?.generation == generation else { return }
                switch result {
                case .success(let (target, snapshot)):
                    self.document?.target = target
                    self.applySnapshot(snapshot)
                    self.installMonitor(target, generation: generation)
                case .failure(let error):
                    // An unreadable target can recover on retry. No other memo is consulted.
                    self.phase = .unavailable
                    self.lastErrorMessage = "メモを読み込めません: \(error.localizedDescription)"
                }
            }
        }
    }

    private func applySnapshot(_ snapshot: MemoSnapshot) {
        switch snapshot {
        case .missing where document?.canBootstrap != true:
            phase = .unavailable
            text = ""
            document?.baseline = nil
            document?.savedText = ""
            lastErrorMessage = "メモが見つかりません。保存先を再選択してください。"
        default:
            document?.baseline = snapshot
            document?.savedText = snapshot.text
            text = snapshot.text
            phase = .ready
            saveBlock = nil
            if case .file = snapshot, let target = document?.target {
                document?.canBootstrap = false
                markDefaultMaterialized(target)
            }
            if snapshot.size > 5_000_000 {
                lastWarningMessage = "ファイルサイズが大きい可能性があります (\(snapshot.size) bytes)"
            }
        }
    }

    private func markDefaultMaterialized(_ target: MemoTarget) {
        if target.fileURL == defaultURL.standardizedFileURL.resolvingSymlinksInPath(),
           !defaults.bool(forKey: materializedKey) {
            defaults.set(true, forKey: materializedKey)
        }
    }

    private func scheduleSave() {
        cancelTimer()
        let version = timerVersion
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.timerVersion == version else { return }
            self.flush()
        }
        saveTimer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: item)
    }

    private func cancelTimer() {
        timerVersion &+= 1
        saveTimer?.cancel()
        saveTimer = nil
    }

    private func reportBlockedSave(_ error: Error) {
        cancelTimer()
        if let issue = error as? MemoFileIssue, case .changed = issue {
            saveBlock = .conflict
        } else if saveBlock != .conflict {
            saveBlock = .retryable
        }
        lastErrorMessage = "「\(fileName)」の下書きを保持しました。保存せずに留まっています: \(error.localizedDescription)"
    }

    private func installMonitor(_ target: MemoTarget, generation: UInt64) {
        let disk = self.disk
        ioQueue.async { [weak self] in
            disk.watch(target) { result in
                DispatchQueue.main.async { [weak self] in
                    self?.consumeExternalEvent(result, generation: generation)
                }
            }
        }
    }

    private func consumeExternalEvent(_ result: Result<MemoSnapshot, Error>, generation: UInt64) {
        guard document?.generation == generation else { return }
        if isSaving {
            // A successful write re-arms the watch and scans after installing it.
            return
        }
        switch result {
        case .success(let snapshot):
            if document?.baseline == snapshot { return } // includes our own write's verified bytes
            if hasPendingChanges || isComposing {
                reportBlockedSave(MemoFileIssue.changed)
            } else {
                applySnapshot(snapshot)
            }
        case .failure(let error):
            if hasPendingChanges || isComposing {
                reportBlockedSave(error)
            } else {
                phase = .unavailable
                text = ""
                document?.baseline = nil
                document?.savedText = ""
                lastErrorMessage = "メモを読み込めません: \(error.localizedDescription)"
            }
        }
    }

    /// Confirm the current draft is saved before mutating a manual destination setting.
    func afterSavingCurrentMemo(_ action: @escaping () -> Void) {
        finishComposition()
        let generation = editorGeneration
        nextSelection = nil
        flush { [weak self] success in
            guard let self, success else { return }
            guard self.editorGeneration == generation else {
                self.lastWarningMessage = "メモが切り替わりました。保存先の変更をやり直してください。"
                return
            }
            action()
        }
    }

    // MARK: - Explicit selection. The catalog changes only after a readable target and a safe flush.

    func selectMemo(_ id: UUID, in catalog: MemoCatalog) {
        selectionIntent &+= 1
        guard let ref = catalog.state?.entries.first(where: { $0.id == id })?.file else { return }
        if document?.reference == ref, phase == .ready {
            // Choosing the already-active memo dismisses a stale failed switch without touching
            // a live draft or an unrelated save block.
            selectionFailure = nil
            nextSelection = nil
            return
        }
        openCandidate(ref, intent: selectionIntent, in: catalog, failedID: id) { try catalog.select(id) }
    }

    func recoveryTarget(in catalog: MemoCatalog) -> RecoveryTarget? {
        if phase == .unavailable {
            return catalog.selected.map { .current($0.id) }
        }
        guard phase == .ready, saveBlock == nil, let failure = selectionFailure else { return nil }
        return .failedSwitch(failure.id)
    }

    func recoverMemo(in catalog: MemoCatalog, chooseFile: (() -> URL?)? = nil) {
        guard let recovery = recoveryTarget(in: catalog) else { return }
        pickMemo(in: catalog, recovery: recovery, chooseFile: chooseFile)
    }

    func pickMemo(in catalog: MemoCatalog) {
        pickMemo(in: catalog, recovery: nil, chooseFile: nil)
    }

    private func pickMemo(in catalog: MemoCatalog, recovery: RecoveryTarget?, chooseFile: (() -> URL?)?) {
        guard catalog.state != nil else { return }
        selectionIntent &+= 1
        let intent = selectionIntent
        let url: URL?
        if let chooseFile {
            url = chooseFile()
        } else {
            let panel = NSOpenPanel()
            panel.title = recovery == nil ? "メモを追加" : "メモのファイルを再指定"
            panel.canChooseDirectories = false
            panel.allowedContentTypes = [.plainText] + ["md", "markdown"].compactMap { UTType(filenameExtension: $0) }
            url = panel.runModal() == .OK ? panel.url : nil
        }
        guard let url, intent == selectionIntent else { return }
        if let recovery, recoveryTarget(in: catalog) != recovery { return }
        addPickedFile(url, recovery: recovery, intent: intent, catalog: catalog)
    }

    func createMemo(in catalog: MemoCatalog) {
        guard catalog.state != nil else { return }
        selectionIntent &+= 1
        let intent = selectionIntent
        afterSavingCurrentMemo { [weak self] in
            guard let self, self.selectionIntent == intent else { return }
            let panel = NSSavePanel()
            panel.title = "空のメモを作成"
            panel.nameFieldStringValue = "SattoPad.md"
            guard panel.runModal() == .OK, let url = panel.url, intent == self.selectionIntent else { return }
            let disk = self.disk
            self.ioQueue.async {
                let result = Result { try disk.create(Data(), at: url) }
                DispatchQueue.main.async {
                    guard self.selectionIntent == intent else { return }
                    switch result {
                    case .success: self.addPickedFile(url, recovery: nil, intent: intent, catalog: catalog)
                    case .failure(let error): self.lastErrorMessage = "新しいメモを作成できません: \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    private func addPickedFile(_ url: URL, recovery: RecoveryTarget?, intent: UInt64, catalog: MemoCatalog) {
        do {
            let bookmark = try url.bookmarkData(options: .withSecurityScope,
                                                includingResourceValuesForKeys: nil, relativeTo: nil)
            let ref = MemoFileReference.make(for: url, bookmarkData: bookmark)
            openCandidate(ref, intent: intent, in: catalog, failedID: recovery?.id, recovery: recovery) {
                try catalog.addAndSelect(ref, replacing: recovery?.id)
            }
        } catch {
            lastErrorMessage = "このメモのアクセス権を保存できません。元のメモは変更していません。"
        }
    }

    private func openCandidate(_ ref: MemoFileReference, intent: UInt64, in catalog: MemoCatalog,
                               failedID: UUID?, recovery: RecoveryTarget? = nil, commit: @escaping () throws -> Void) {
        // A probe before flushing could open an obsolete file after a slow save. Keep the old
        // editor live. If it changes during this read, flush and acquire a fresh snapshot.
        let disk = self.disk
        afterSavingCurrentMemo { [weak self] in
            guard let self, self.selectionIntent == intent else { return }
            let activeGeneration = self.editorGeneration
            let canBootstrap = ref.bookmarkData == nil && ref.url.standardizedFileURL == self.defaultURL.standardizedFileURL &&
                !self.defaults.bool(forKey: self.materializedKey)
            self.ioQueue.async {
                let read = Result { () -> (MemoTarget, MemoSnapshot) in
                    let target = try MemoTarget(ref)
                    let snapshot = try disk.read(target)
                    if case .missing = snapshot, !canBootstrap { throw MemoFileIssue.unsafeDestination }
                    return (target, snapshot)
                }
                DispatchQueue.main.async {
                    guard self.selectionIntent == intent, self.editorGeneration == activeGeneration else { return }
                    if let recovery, self.recoveryTarget(in: catalog) != recovery { return }
                    switch read {
                    case .failure(let error):
                        let message = "「\(ref.displayName)」を開けません: \(error.localizedDescription)"
                        if let failedID {
                            self.selectionFailure = SelectionFailure(id: failedID, message: message)
                        } else {
                            self.lastErrorMessage = message
                        }
                    case .success(let (target, snapshot)):
                        if self.hasPendingChanges || self.isComposing || self.isSaving {
                            self.openCandidate(ref, intent: intent, in: catalog, failedID: failedID, recovery: recovery, commit: commit)
                            return
                        }
                        do {
                            try commit()
                            guard let selected = catalog.selected else { return }
                            let generation = self.beginSelection(selected)
                            self.document?.target = target
                            self.applySnapshot(snapshot)
                            self.installMonitor(target, generation: generation)
                        } catch {
                            self.lastErrorMessage = "メモ設定を変更できません。別の登録と重複していないか確認してください。"
                        }
                    }
                }
            }
        }
    }

}

private enum MemoFileIssue: LocalizedError {
    case invalidLocation, unavailableBookmark, changed, notPlainText, notRegular, unsafeDestination
    var errorDescription: String? {
        switch self {
        case .invalidLocation: return "メモの保存先が不明です。"
        case .unavailableBookmark: return "選択済みファイルへのアクセスを復元できません。ファイルを再選択してください。"
        case .changed: return "別のアプリで変更または削除されたため、自動で上書きしません。"
        case .notPlainText: return "ファイルを UTF-8 のテキストとして読み込めません。"
        case .notRegular: return "保存先は通常のファイルではありません。"
        case .unsafeDestination: return "保存先が変更されました。保存先を再選択してください。"
        }
    }
}

struct MemoTarget {
    let fileURL: URL
    let scopeURL: URL

    init(_ reference: MemoFileReference) throws {
        // A bookmark may track the chosen file across a move. Never borrow another memo's bookmark or path.
        if let bookmark = reference.bookmarkData {
            var stale = false
            guard let scoped = try? URL(resolvingBookmarkData: bookmark,
                                        options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                        relativeTo: nil, bookmarkDataIsStale: &stale),
                  scoped.isFileURL else { throw MemoFileIssue.unavailableBookmark }
            // A stale but resolvable bookmark is used inside its scope; automatic bookmark writes
            // are avoided so a delayed result cannot change a different saved assignment.
            scopeURL = scoped
            let opened = scoped.startAccessingSecurityScopedResource()
            defer { if opened { scoped.stopAccessingSecurityScopedResource() } }
            fileURL = Self.filePath(scoped)
            return
        }
        guard !reference.path.isEmpty, (reference.path as NSString).expandingTildeInPath.hasPrefix("/") else {
            throw MemoFileIssue.invalidLocation
        }
        scopeURL = reference.url
        fileURL = Self.filePath(scopeURL)
    }

    static func filePath(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }
}

private enum MemoSnapshot: Equatable {
    case missing
    case file(device: dev_t, inode: ino_t, bytes: Data, text: String)

    var text: String {
        if case .file(_, _, _, let text) = self { return text }
        return ""
    }

    var size: Int {
        if case .file(_, _, let bytes, _) = self { return bytes.count }
        return 0
    }
}

/// The main actor only retains this worker. All operations and monitor handlers run on its queue.
private final class MemoDisk: @unchecked Sendable {
    private let queue: DispatchQueue
    private var sources: [DispatchSourceFileSystemObject] = []
    private var watchedInode: ino_t?
    private var watchVersion: UInt64 = 0

    init(queue: DispatchQueue) { self.queue = queue }
    deinit { for source in sources { source.cancel() } }

    func read(_ target: MemoTarget) throws -> MemoSnapshot {
        dispatchPrecondition(condition: .onQueue(queue))
        return try withScope(target.scopeURL) {
            guard MemoTarget.filePath(target.scopeURL) == target.fileURL else { throw MemoFileIssue.unsafeDestination }
            return try snapshot(at: target.fileURL)
        }
    }

    func save(_ text: String, to target: MemoTarget, baseline: MemoSnapshot) throws -> MemoSnapshot {
        dispatchPrecondition(condition: .onQueue(queue))
        return try withScope(target.scopeURL) {
            guard MemoTarget.filePath(target.scopeURL) == target.fileURL else { throw MemoFileIssue.unsafeDestination }
            if baseline == .missing {
                // Only the unmaterialized built-in default can have a writable missing baseline.
                try FileManager.default.createDirectory(at: target.fileURL.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
            }
            let coordinator = NSFileCoordinator()
            var coordinationError: NSError?
            var result: Result<MemoSnapshot, Error>?
            coordinator.coordinate(writingItemAt: target.fileURL, options: .forReplacing,
                                   error: &coordinationError) { url in
                result = Result {
                    guard MemoTarget.filePath(url) == target.fileURL else { throw MemoFileIssue.unsafeDestination }
                    guard try snapshot(at: url) == baseline else { throw MemoFileIssue.changed }
                    let bytes = Data(text.utf8)
                    // A first-time creation must never clobber a file that appeared since the check.
                    try bytes.write(to: url, options: baseline == .missing ? .withoutOverwriting : .atomic)
                    let saved = try snapshot(at: url)
                    guard case .file(_, _, let persisted, _) = saved, persisted == bytes else { throw MemoFileIssue.changed }
                    return saved
                }
            }
            if let result { return try result.get() }
            throw coordinationError ?? MemoFileIssue.unsafeDestination
        }
    }

    func create(_ contents: Data, at url: URL) throws {
        dispatchPrecondition(condition: .onQueue(queue))
        try withScope(url) { try contents.write(to: url, options: .withoutOverwriting) }
    }

    private func snapshot(at url: URL) throws -> MemoSnapshot {
        // Open the exact pinned path, refusing a symlink substituted after resolution.
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        if fd == -1 {
            if errno == ENOENT { return .missing }
            throw posixError()
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var opened = stat()
        guard fstat(fd, &opened) == 0 else { throw posixError() }
        guard (opened.st_mode & S_IFMT) == S_IFREG else { throw MemoFileIssue.notRegular }
        let bytes = try handle.readToEnd() ?? Data()
        var current = stat()
        guard lstat(url.path, &current) == 0,
              opened.st_dev == current.st_dev, opened.st_ino == current.st_ino,
              opened.st_size == current.st_size,
              opened.st_mtimespec.tv_sec == current.st_mtimespec.tv_sec,
              opened.st_mtimespec.tv_nsec == current.st_mtimespec.tv_nsec else { throw MemoFileIssue.changed }
        guard let decoded = String(data: bytes, encoding: .utf8) else { throw MemoFileIssue.notPlainText }
        let normalized = decoded.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return .file(device: opened.st_dev, inode: opened.st_ino, bytes: bytes, text: normalized)
    }

    private func posixError() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }

    private func withScope<T>(_ url: URL, _ action: () throws -> T) rethrows -> T {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        return try action()
    }

    func watch(_ target: MemoTarget, changed: @escaping (Result<MemoSnapshot, Error>) -> Void) {
        dispatchPrecondition(condition: .onQueue(queue))
        stopWatching()
        let version = watchVersion
        let event: () -> Void = { [weak self] in
            guard let self, self.watchVersion == version else { return }
            let result = Result { try self.read(target) }
            let currentInode = self.inode(target.fileURL, scope: target.scopeURL)
            if currentInode != self.watchedInode {
                self.watch(target, changed: changed)
            } else {
                changed(result)
            }
        }
        // The directory remains observable when an editor swaps or removes the file's inode.
        addWatch(target.fileURL.deletingLastPathComponent(), scope: target.scopeURL, event: event)
        addWatch(target.fileURL, scope: target.scopeURL, event: event)
        watchedInode = inode(target.fileURL, scope: target.scopeURL)
        // Close the read-before-watch/atomic replacement gap without time-based event suppression.
        changed(Result { try read(target) })
    }

    func stopWatching() {
        dispatchPrecondition(condition: .onQueue(queue))
        watchVersion &+= 1
        for source in sources { source.cancel() }
        sources.removeAll()
        watchedInode = nil
    }

    private func inode(_ url: URL, scope: URL) -> ino_t? {
        withScope(scope) {
            var info = stat()
            guard lstat(url.path, &info) == 0 else { return nil }
            return info.st_ino
        }
    }

    private func addWatch(_ url: URL, scope: URL, event: @escaping () -> Void) {
        let scoped = scope.startAccessingSecurityScopedResource()
        let fd = open(url.path, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else {
            if scoped { scope.stopAccessingSecurityScopedResource() }
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib, .extend, .revoke], queue: queue)
        source.setCancelHandler {
            close(fd) // This source owns this descriptor; it never reads a mutable shared descriptor.
            if scoped { scope.stopAccessingSecurityScopedResource() }
        }
        source.setEventHandler(handler: event)
        sources.append(source)
        source.resume()
    }
}
