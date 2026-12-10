import Foundation

private struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

@main struct StorageRegression {
    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let cases: [(String, @MainActor (URL) async throws -> Void)] = [
            ("replacement must survive pending autosave", externalReplacement),
            ("external deletion must not recreate existing note", externalDeletion),
            ("invalid assignment never uses another note", invalidAssignment),
            ("unresolved bookmark never falls back to its former path", invalidBookmark),
            ("A → B → A saves only to the accepted target", switchRoundTrip),
            ("debounced autosave writes the latest edit", debouncedEdits),
            ("explicit reload waits for an in-flight write", reloadAfterSubmittedWrite),
            ("failed writes block both automatic and explicit selection", failedSwitch),
            ("superseded load cannot change the current editor", staleLoad),
            ("watcher survives atomic replacement and recent self-writes", watchAfterReplacement),
            ("missing default may initialize once but never recreate on restart", initialDefault),
            ("changed symlink does not redirect an existing draft", retargetedSymlink),
        ]
        var failures = 0
        for (index, entry) in cases.enumerated() {
            do {
                let directory = root.appendingPathComponent("case-\(index)")
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                try await entry.1(directory)
                print("PASS \(entry.0)")
            } catch {
                failures += 1
                print("FAIL \(entry.0): \(error)")
            }
        }
        print("\(cases.count - failures)/\(cases.count) storage behavior tests passed")
        if failures > 0 { exit(1) }
    }

    @MainActor private static func makeStore() -> (MarkdownStore, UserDefaults) {
        let name = "sattopad.unhosted-test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        // The CLI has its own random domain; tests register only in-memory defaults.
        return (MarkdownStore(defaults: defaults), defaults)
    }

    @MainActor private static func waitFor(_ label: String, _ ready: () -> Bool) async throws {
        for _ in 0..<250 {
            if ready() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        throw TestFailure(description: "timed out: \(label)")
    }

    private static func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw TestFailure(description: message) }
    }

    private static func put(_ text: String, _ url: URL) throws {
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    private static func get(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    @MainActor private static func flush(_ store: MarkdownStore) async -> Bool {
        await withCheckedContinuation { continuation in
            store.flush { continuation.resume(returning: $0) }
        }
    }

    @MainActor private static func externalReplacement(_ root: URL) async throws {
        let (store, _) = makeStore()
        let url = root.appendingPathComponent("a.md")
        try put("base", url)
        store.activateMemoFile(.make(for: url, bookmarkData: nil))
        try await waitFor("load A") { store.text == "base" }
        store.setTextAndScheduleAutosave("draft")
        try await waitFor("draft accepted") { store.text == "draft" }
        try put("external", url)
        store.saveNow()
        try await waitFor("write or conflict") {
            store.lastErrorMessage != nil || store.lastWarningMessage != nil || !store.hasPendingChanges
        }
        try check(try get(url) == "external", "external replacement was overwritten")
        try check(store.text == "draft" && store.hasPendingChanges, "draft not retained")
    }

    @MainActor private static func externalDeletion(_ root: URL) async throws {
        let (store, _) = makeStore()
        let url = root.appendingPathComponent("a.md")
        try put("base", url)
        store.activateMemoFile(.make(for: url, bookmarkData: nil))
        try await waitFor("load A") { store.text == "base" }
        store.setTextAndScheduleAutosave("draft")
        try await waitFor("draft accepted") { store.text == "draft" }
        try FileManager.default.removeItem(at: url)
        store.saveNow()
        try await waitFor("write or conflict") {
            store.lastErrorMessage != nil || store.lastWarningMessage != nil || !store.hasPendingChanges
        }
        try check(!FileManager.default.fileExists(atPath: url.path), "deleted file was recreated")
        try check(store.text == "draft" && store.hasPendingChanges, "draft not retained")
    }

    @MainActor private static func invalidAssignment(_ root: URL) async throws {
        let (store, defaults) = makeStore()
        let url = root.appendingPathComponent("a.md")
        let legacy = root.appendingPathComponent("legacy.md")
        try put("A", url)
        try put("legacy", legacy)
        defaults.register(defaults: ["sattoPad.markdownPath": legacy.path])
        store.activateMemoFile(.make(for: url, bookmarkData: nil))
        try await waitFor("load A") { store.text == "A" }
        store.activateMemoFile(MemoFileReference(id: UUID(), displayName: "unavailable", path: "", bookmarkData: nil))
        try await waitFor("unavailable or mistaken load") {
            store.lastErrorMessage != nil || store.text == "legacy"
        }
        try check(store.text.isEmpty && store.lastErrorMessage != nil, "invalid assignment displayed legacy contents")
        try check(try get(legacy) == "legacy", "legacy file was changed")
    }

    @MainActor private static func invalidBookmark(_ root: URL) async throws {
        let (store, _) = makeStore()
        let existing = root.appendingPathComponent("former.md")
        try put("new occupant of former path", existing)
        store.activateMemoFile(.make(for: existing, bookmarkData: Data([0xde, 0xad])))
        try await waitFor("unresolvable bookmark") { store.phase != .loading }
        try check(store.phase == .unavailable && store.text.isEmpty, "loaded the former path")
        store.setTextAndScheduleAutosave("must not be written")
        _ = await flush(store)
        try check(try get(existing) == "new occupant of former path", "former path was overwritten")
    }

    @MainActor private static func switchRoundTrip(_ root: URL) async throws {
        let (store, _) = makeStore()
        let a = root.appendingPathComponent("a.md")
        let b = root.appendingPathComponent("b.md")
        try put("A0", a)
        try put("B0", b)
        let refA = MemoFileReference.make(for: a, bookmarkData: nil)
        let refB = MemoFileReference.make(for: b, bookmarkData: nil)
        store.activateMemoFile(refA)
        try await waitFor("initial A") { store.text == "A0" }
        let firstA = store.editorGeneration
        store.setTextAndScheduleAutosave("A1")
        store.activateMemoFile(refB)
        try check(store.fileName == "a" && store.text == "A1", "selection changed before flush")
        store.activateMemoFile(refA)
        store.setTextAndScheduleAutosave("A2")
        try check(await flush(store), "latest A draft did not flush")
        try check(store.editorGeneration == firstA && store.fileName == "a", "obsolete B request survived A → B → A")
        let filesBeforeSwitch = try (get(a), get(b))
        try check(filesBeforeSwitch == ("A2", "B0"), "A or B was written to the wrong file")

        store.activateMemoFile(refB)
        try await waitFor("B load") { store.text == "B0" }
        store.setTextAndScheduleAutosave("B1")
        store.activateMemoFile(refA)
        try await waitFor("return to A") { store.text == "A2" && store.phase == .ready }
        store.setTextAndScheduleAutosave("stale A text event", generation: firstA)
        try check(await flush(store), "returning A should be clean")
        let filesAfterSwitch = try (get(a), get(b))
        try check(filesAfterSwitch == ("A2", "B1") && store.text == "A2", "stale binding or wrong target")
    }

    @MainActor private static func failedSwitch(_ root: URL) async throws {
        let (store, _) = makeStore()
        let a = root.appendingPathComponent("a.md")
        let b = root.appendingPathComponent("b.md")
        try put("A0", a)
        try put("B0", b)
        store.activateMemoFile(.make(for: a, bookmarkData: nil))
        try await waitFor("initial A") { store.text == "A0" }
        store.setTextAndScheduleAutosave("dirty A")
        try put("external A", a)
        store.activateMemoFile(.make(for: b, bookmarkData: nil))
        var moved = false
        store.afterSavingCurrentMemo { moved = true }
        // This is also the flush gate used by the normal Quit delegate.
        try check(!(await flush(store)), "conflicted flush falsely allowed exit")
        let files = try (get(a), get(b))
        try check(!moved && store.fileName == "a" && store.text == "dirty A" && store.saveIsBlocked,
                  "failed flush entered another selection or discarded A")
        try check(files == ("external A", "B0"), "a conflicted switch wrote either file")
    }

    @MainActor private static func debouncedEdits(_ root: URL) async throws {
        let (store, _) = makeStore()
        let a = root.appendingPathComponent("a.md")
        try put("A0", a)
        store.activateMemoFile(.make(for: a, bookmarkData: nil))
        try await waitFor("initial A") { store.text == "A0" }
        store.setTextAndScheduleAutosave("A1")
        store.setTextAndScheduleAutosave("A2")
        store.setTextAndScheduleAutosave("A3")
        try check(try get(a) == "A0", "write was not debounced")
        try await waitFor("debounced write completes") { !store.hasPendingChanges }
        try check(try get(a) == "A3", "most recent edit not saved")
    }

    @MainActor private static func reloadAfterSubmittedWrite(_ root: URL) async throws {
        let (store, _) = makeStore()
        let a = root.appendingPathComponent("a.md")
        try put("A0", a)
        store.activateMemoFile(.make(for: a, bookmarkData: nil))
        try await waitFor("initial A") { store.text == "A0" }
        store.setTextAndScheduleAutosave("submitted write")
        store.saveNow()
        try check(store.isSaving, "fixture did not enter the writing state")
        store.reloadFromDisk()
        try check(store.phase == .loading, "editor was not disabled during reload")
        store.setTextAndScheduleAutosave("must not save while reloading")
        try await waitFor("reload after write") { store.phase == .ready && !store.isSaving }
        try check(try get(a) == "submitted write" && store.text == "submitted write",
                  "reload changed the submitted write or accepted a stale edit")
    }

    @MainActor private static func staleLoad(_ root: URL) async throws {
        let (store, _) = makeStore()
        let a = root.appendingPathComponent("a.md")
        let b = root.appendingPathComponent("b.md")
        try put("A", a)
        try put("B", b)
        let refA = MemoFileReference.make(for: a, bookmarkData: nil)
        let refB = MemoFileReference.make(for: b, bookmarkData: nil)
        store.activateMemoFile(refA)
        store.activateMemoFile(refB)
        store.activateMemoFile(refA)
        try check(store.text.isEmpty && store.phase == .loading, "read showed earlier contents before completion")
        try await waitFor("final generation loaded") { store.phase == .ready }
        try check(store.fileName == "a" && store.text == "A", "old asynchronous completion won")
    }

    @MainActor private static func watchAfterReplacement(_ root: URL) async throws {
        let (store, _) = makeStore()
        let a = root.appendingPathComponent("a.md")
        try put("A0", a)
        store.activateMemoFile(.make(for: a, bookmarkData: nil))
        try await waitFor("load A") { store.text == "A0" }
        store.setTextAndScheduleAutosave("own write")
        try check(await flush(store), "own write failed")
        try put("first external", a)
        try await waitFor("first replacement after recent write") { store.text == "first external" }
        try put("second external", a)
        try await waitFor("monitor rearmed for next replacement") { store.text == "second external" }
        try check(!store.hasPendingChanges, "external reload was treated as editor input")
    }

    @MainActor private static func initialDefault(_ root: URL) async throws {
        let name = "sattopad.unhosted-bootstrap.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let url = root.appendingPathComponent("not-created/initial.md")
        let reference = MemoFileReference.make(for: url, bookmarkData: nil)
        let store = MarkdownStore(defaults: defaults, defaultURL: url)
        store.activateMemoFile(reference)
        try await waitFor("ready for first memo without setup") { store.phase == .ready }
        store.setTextAndScheduleAutosave("first content")
        try check(await flush(store), "first memo could not be created")
        try check(try get(url) == "first content", "first content not written")
        try FileManager.default.removeItem(at: url)
        let reopened = MarkdownStore(defaults: defaults, defaultURL: url)
        reopened.activateMemoFile(reference)
        try await waitFor("restart after external deletion") { reopened.phase != .loading }
        try check(reopened.phase == .unavailable && !FileManager.default.fileExists(atPath: url.path),
                  "deleted default again became writable")
    }

    @MainActor private static func retargetedSymlink(_ root: URL) async throws {
        let (store, _) = makeStore()
        let a = root.appendingPathComponent("a.md")
        let b = root.appendingPathComponent("b.md")
        try put("A0", a)
        try put("B0", b)
        store.activateMemoFile(.make(for: a, bookmarkData: nil))
        try await waitFor("A loaded") { store.text == "A0" }
        store.setTextAndScheduleAutosave("draft A")
        try FileManager.default.removeItem(at: a)
        try FileManager.default.createSymbolicLink(at: a, withDestinationURL: b)
        try check(!(await flush(store)), "a retargeted symlink became writable")
        try check(try get(b) == "B0" && store.text == "draft A", "another file or the draft was changed")
    }
}
