import AppKit
import Foundation

struct MemoFileReference: Codable, Equatable, Identifiable {
    var id: UUID
    var displayName: String
    var path: String
    var bookmarkData: Data?

    var url: URL { URL(fileURLWithPath: (path as NSString).expandingTildeInPath) }

    static func make(for url: URL, bookmarkData: Data?) -> Self {
        Self(id: UUID(), displayName: url.deletingPathExtension().lastPathComponent,
             path: url.path, bookmarkData: bookmarkData)
    }
}

private struct DesktopAssignmentV1: Codable {
    let id: UUID
    let name: String
    let memoFile: MemoFileReference?
}

private struct AssignmentsV1: Decodable {
    let defaultMemoFile: MemoFileReference
    let desktops: [DesktopAssignmentV1]
}

struct CatalogEntry: Codable, Identifiable {
    var file: MemoFileReference
    // Store the original mappings too: a merged entry may have multiple labels and valid bookmarks.
    fileprivate var previousSpaces: [DesktopAssignmentV1] = []

    // Explicit so CatalogEntry(file:) stays usable outside this file; the synthesized
    // memberwise initializer is fileprivate because of previousSpaces.
    init(file: MemoFileReference) {
        self.file = file
        self.previousSpaces = []
    }
    var id: UUID { file.id }
    var aliases: [String] { previousSpaces.map(\.name) }
    var title: String {
        let labels = aliases.filter { !$0.isEmpty }
        return labels.isEmpty ? file.displayName : "\(file.displayName)（\(labels.joined(separator: "・"))）"
    }
}

struct CatalogState: Codable {
    let version: Int
    var entries: [CatalogEntry]
    let defaultID: UUID
    var selectedID: UUID

    fileprivate var isValid: Bool {
        let ids = Set(entries.map(\.id))
        return version == 2 && ids.count == entries.count && ids.contains(defaultID) && ids.contains(selectedID)
    }
}

/// Metadata only. Migration never creates, changes, or removes a note or a legacy preference.
@MainActor
final class MemoCatalog: ObservableObject {
    static let shared = MemoCatalog()
    static let key = "sattoPad.memoCatalog.v2"
    @Published private(set) var state: CatalogState?
    @Published private(set) var error: String?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, defaultURL: URL? = nil) {
        self.defaults = defaults
        do {
            if let stored = defaults.object(forKey: Self.key) {
                guard let data = stored as? Data else { throw CatalogIssue.invalid }
                let loaded = try JSONDecoder().decode(CatalogState.self, from: data)
                guard loaded.isValid else { throw CatalogIssue.invalid }
                state = loaded
            } else {
                let legacy: AssignmentsV1
                if let stored = defaults.object(forKey: "sattoPad.memoAssignments.v1") {
                    guard let data = stored as? Data else { throw CatalogIssue.invalid }
                    legacy = try JSONDecoder().decode(AssignmentsV1.self, from: data)
                } else {
                    let rawPath = defaults.object(forKey: "sattoPad.markdownPath")
                    let rawBookmark = defaults.object(forKey: "sattoPad.markdownBookmark")
                    guard rawPath == nil || rawPath is String, rawBookmark == nil || rawBookmark is Data else {
                        throw CatalogIssue.invalid
                    }
                    let path = (rawPath as? String) ?? (defaultURL ?? URL(fileURLWithPath: NSHomeDirectory())
                        .appendingPathComponent("Documents/SattoPad/SattoPad.md")).path
                    legacy = AssignmentsV1(defaultMemoFile: .init(id: UUID(),
                        displayName: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent,
                        path: path, bookmarkData: rawBookmark as? Data), desktops: [])
                }
                try store(Self.migrate(legacy))
            }
        } catch {
            self.error = "メモ設定を読み込めません。元の設定とファイルは変更していません。"
        }
    }

    var selected: MemoFileReference? {
        guard let state else { return nil }
        return state.entries.first { $0.id == state.selectedID }?.file
    }

    private enum CatalogIssue: Error { case invalid }

    private static func migrate(_ legacy: AssignmentsV1) -> CatalogState {
        var entries = [CatalogEntry(file: legacy.defaultMemoFile)]
        for space in legacy.desktops {
            guard let ref = space.memoFile else { entries[0].previousSpaces.append(space); continue }
            if let i = identical(ref, in: entries) {
                entries[i].previousSpaces.append(space)
                if entries[i].file.bookmarkData == nil, ref.bookmarkData != nil {
                    entries[i].file.bookmarkData = ref.bookmarkData
                }
            } else {
                var entry = CatalogEntry(file: ref)
                entry.previousSpaces = [space]
                entries.append(entry)
            }
        }
        return CatalogState(version: 2, entries: entries, defaultID: legacy.defaultMemoFile.id,
                            selectedID: legacy.defaultMemoFile.id)
    }

    /// A bookmark can follow a rename; its old path is not evidence. Distinct hard-link paths
    /// intentionally stay distinct: atomic writes can split them. Unreachable files never merge.
    private struct Identity: Equatable { let path: String; let device: dev_t; let inode: ino_t }
    private static func identity(_ ref: MemoFileReference) -> Identity? {
        guard let target = try? MemoTarget(ref) else { return nil }
        let scoped = target.scopeURL.startAccessingSecurityScopedResource()
        defer { if scoped { target.scopeURL.stopAccessingSecurityScopedResource() } }
        var sb = stat()
        guard stat(target.fileURL.path, &sb) == 0, (sb.st_mode & S_IFMT) == S_IFREG else { return nil }
        return Identity(path: target.fileURL.path, device: sb.st_dev, inode: sb.st_ino)
    }

    private static func identical(_ ref: MemoFileReference, in entries: [CatalogEntry]) -> Int? {
        guard let key = identity(ref) else { return nil }
        return entries.firstIndex { identity($0.file) == key }
    }

    private func store(_ candidate: CatalogState) throws {
        guard candidate.isValid else { throw CatalogIssue.invalid }
        let bytes = try JSONEncoder().encode(candidate)
        defaults.set(bytes, forKey: Self.key)
        state = candidate
    }

    func select(_ id: UUID) throws {
        guard var next = state, next.entries.contains(where: { $0.id == id }) else { throw CatalogIssue.invalid }
        guard next.selectedID != id else { return }
        next.selectedID = id
        try store(next)
    }

    /// Called only after the previous draft was flushed and the new file was opened successfully.
    func addAndSelect(_ file: MemoFileReference, replacing id: UUID? = nil) throws {
        guard var next = state else { throw CatalogIssue.invalid }
        if let id {
            guard let i = next.entries.firstIndex(where: { $0.id == id }) else { throw CatalogIssue.invalid }
            if let other = Self.identical(file, in: next.entries), other != i { throw CatalogIssue.invalid }
            var replacement = file
            replacement.id = id
            next.entries[i].file = replacement
            next.selectedID = id
        } else if let i = Self.identical(file, in: next.entries) {
            if let bookmark = file.bookmarkData { next.entries[i].file.bookmarkData = bookmark }
            next.selectedID = next.entries[i].id
        } else {
            next.entries.append(CatalogEntry(file: file))
            next.selectedID = file.id
        }
        try store(next)
    }
}
