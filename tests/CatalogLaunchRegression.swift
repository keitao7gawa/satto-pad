import Foundation

// Unhosted CLI. No installed app, network, real notes, or app settings are used.
@main struct CatalogLaunchRegression {
    @MainActor static func main() async throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        let a = dir.appendingPathComponent("default.md"), b = dir.appendingPathComponent("space.md")
        try Data("default-frozen".utf8).write(to: a)
        try Data("space-frozen".utf8).write(to: b)
        let make: (URL) -> [String: Any] = { ["id":UUID().uuidString,"displayName":$0.lastPathComponent,"path":$0.path] }
        let space = UUID().uuidString
        let old = try JSONSerialization.data(withJSONObject: [
            "defaultMemoFile":make(a), "activeDesktopID":space, "desktops":[["id":space,"name":"資料","memoFile":make(b)]]])
        precondition(Bundle.main.bundleIdentifier == nil)
        let suite = "SattoPad.scratch.\(UUID().uuidString)", defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        defaults.set(old, forKey:"sattoPad.memoAssignments.v1")
        let store = MarkdownStore(defaults:defaults,defaultURL:a)
        store.loadOnLaunch(catalog:MemoCatalog(defaults:defaults,defaultURL:a))
        for _ in 0..<200 where store.phase == .loading { try await Task.sleep(nanoseconds:10_000_000) }
        guard store.phase == .ready, store.text == "default-frozen" else {
            print("FAIL: staged upgrade opened last Space's file instead of old default"); exit(1)
        }
        guard defaults.data(forKey:"sattoPad.memoAssignments.v1") == old else { exit(1) }
        print("PASS: upgrade opens default, not the last active Space")
    }
}
