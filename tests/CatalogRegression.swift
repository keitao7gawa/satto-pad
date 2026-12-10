import AppKit
import Foundation

private struct OldSpace: Codable {
    let id = UUID()
    let name: String
    let memoFile: MemoFileReference?
    enum CodingKeys: String, CodingKey { case id, name, memoFile }
}
private struct OldCatalog: Encodable {
    let defaultMemoFile: MemoFileReference
    let desktops: [OldSpace]
    let activeDesktopID: UUID?
}
private enum Failure: Error { case assertion(String) }

@main @MainActor struct CatalogRegression {
    static func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure.assertion(message) }
    }
    static func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<400 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        throw Failure.assertion("async condition timed out")
    }

    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let suite = "SattoPad.scratch.\(UUID().uuidString)", prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let key = "sattoPad.memoAssignments.v1", pathKey = "sattoPad.markdownPath", bookKey = "sattoPad.markdownBookmark"
        let a = root.appendingPathComponent("default.md"), b = root.appendingPathComponent("same.md")
        let c = root.appendingPathComponent("sub/same.md"), missing = root.appendingPathComponent("absent.md")
        let link = root.appendingPathComponent("symlink.md"), hard = root.appendingPathComponent("hardlink.md")
        let hardSource = root.appendingPathComponent("hard-source.md")
        try FileManager.default.createDirectory(at: c.deletingLastPathComponent(), withIntermediateDirectories: true)
        for url in [a,b,c,hardSource] { try Data(url.lastPathComponent.utf8).write(to: url) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: a)
        // Keep the hardlink pair on its own inode so the bookmark for `a` cannot resolve to it.
        try FileManager.default.linkItem(at: hardSource, to: hard)
        let file = { (u: URL) in MemoFileReference.make(for: u, bookmarkData: nil) }
        let first = file(a), second = file(b), third = file(c), gone1 = file(missing), gone2 = file(missing)
        let token = try a.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        var viaBookmark = file(b); viaBookmark.bookmarkData = token  // recorded path B, bookmark actually resolves A
        var badBookmark = file(a); badBookmark.bookmarkData = Data([0x13, 0x37])
        let hardSourceRef = file(hardSource), hardRef = file(hard)
        let old = OldCatalog(defaultMemoFile:first, desktops:[
            OldSpace(name:"Default alias", memoFile:nil), OldSpace(name:"Symlink", memoFile:file(link)),
            OldSpace(name:"Bookmark",memoFile:viaBookmark), OldSpace(name:"Same name 1",memoFile:second),
            OldSpace(name:"Same name 2",memoFile:third), OldSpace(name:"Unavailable 1",memoFile:gone1),
            OldSpace(name:"Unavailable 2",memoFile:gone2), OldSpace(name:"Invalid bookmark",memoFile:badBookmark),
            OldSpace(name:"Hardlink",memoFile:hardRef), OldSpace(name:"Hard source",memoFile:hardSourceRef)],
            activeDesktopID:nil)
        let blob = try JSONEncoder().encode(old)
        prefs.set(blob, forKey:key); prefs.set(b.path,forKey:pathKey); prefs.set(token,forKey:bookKey)
        let cat = MemoCatalog(defaults:prefs,defaultURL:a)
        try check(cat.error == nil && cat.selected?.id == first.id,"default not retained")
        try check(cat.state?.entries.count == 8,"verified identity / distinct hardlink source and link / missing or bad bookmark")
        try check(cat.selected?.bookmarkData == token,"valid bookmark from duplicate lost")
        try check(cat.state?.entries.first?.aliases == ["Default alias","Symlink","Bookmark"],"Space labels lost")
        let hardEntries = cat.state?.entries.filter { [hardSourceRef.id, hardRef.id].contains($0.id) } ?? []
        try check(hardEntries.count == 2 && Set(hardEntries.map(\.file.path)) == Set([hardSource.path, hard.path]),
                  "hardlink source and link merged or lost their paths")
        try check(Set(cat.state!.entries.map(\.id)).isSuperset(of:[second.id,third.id,gone1.id,gone2.id,badBookmark.id]),
                  "lost same-name or unavailable reference")
        let canonicalV2 = prefs.data(forKey:MemoCatalog.key)
        _ = MemoCatalog(defaults:prefs,defaultURL:a)
        try check(prefs.data(forKey:MemoCatalog.key)==canonicalV2,"idempotence")
        print("PASS: v1 labels, bookmarks, positive file identity, stale paths, distinct/unavailable files, stable IDs")
        let store = MarkdownStore(defaults:prefs,defaultURL:a)
        store.loadOnLaunch(catalog:cat)
        try await wait { store.phase == .ready }
        store.selectMemo(second.id,in:cat)
        try await wait { cat.selected?.id == second.id && store.text == "same.md" }
        let restarted = MemoCatalog(defaults:prefs,defaultURL:a)
        try check(restarted.selected?.id == second.id,"did not remember last choice")
        let lastSelected = prefs.data(forKey:MemoCatalog.key)
        NSWorkspace.shared.notificationCenter.post(name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        NotificationCenter.default.post(name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NSWorkspace.shared.notificationCenter.post(name:NSWorkspace.didActivateApplicationNotification,object:nil)
        try check(cat.selected?.id==second.id && prefs.data(forKey:MemoCatalog.key)==lastSelected,"automatic switch")
        // Try to open a valid destination, then remove it before an in-flight save can finish on MainActor.
        store.setTextAndScheduleAutosave("new draft B")
        store.selectMemo(third.id,in:cat)
        try FileManager.default.removeItem(at:c)
        try await wait { store.unavailableSelectionID == third.id }
        try check(cat.selected?.id==second.id && store.text=="new draft B","failed open displaced current memo")
        try check(try String(contentsOf:b,encoding:.utf8)=="new draft B","current draft not written to its own file")
        try check(!FileManager.default.fileExists(atPath:c.path),"missing target recreated")
        print("PASS: explicit selection survives relaunch/Space/app/display changes; missing-during-flush keeps old memo")
        store.setTextAndScheduleAutosave("conflicted draft B")
        try Data("other writer".utf8).write(to:b,options:.atomic)
        store.selectMemo(first.id,in:cat)
        try await wait { store.saveIsBlocked }
        try check(cat.selected?.id==second.id && store.text=="conflicted draft B","failed save changed catalog or draft")
        try check(try String(contentsOf:b,encoding:.utf8)=="other writer","overwrote external edit")
        try check(prefs.data(forKey:key)==blob && prefs.string(forKey:pathKey)==b.path && prefs.data(forKey:bookKey)==token,"mutated v1/legacy")
        try check(try String(contentsOf:a,encoding:.utf8)=="default.md","wrong target")
        print("PASS: failed save preserves current choice, draft, external bytes and rollback settings")

        for invalid in [Data("bad".utf8), Data(#"{"version":99,"entries":[]}"#.utf8)] {
            prefs.set(invalid,forKey:MemoCatalog.key)
            let rejected=MemoCatalog(defaults:prefs,defaultURL:a)
            try check(rejected.state==nil && rejected.error != nil && prefs.data(forKey:MemoCatalog.key)==invalid,
                      "corrupt/newer v2 silently replaced")
        }
        prefs.removeObject(forKey:MemoCatalog.key)
        prefs.set(42,forKey:key)
        try check(MemoCatalog(defaults:prefs).state==nil && prefs.object(forKey:MemoCatalog.key)==nil,"corrupt v1 replaced")
        prefs.removeObject(forKey:key)
        let legacy = MemoCatalog(defaults:prefs,defaultURL:a)
        try check(legacy.selected?.path==b.path && legacy.selected?.bookmarkData==token,"legacy-only references lost")
        prefs.removeObject(forKey:MemoCatalog.key); prefs.removeObject(forKey:pathKey); prefs.removeObject(forKey:bookKey)
        let fresh=MemoCatalog(defaults:prefs,defaultURL:missing)
        try check(fresh.state?.entries.count==1 && fresh.selected?.path==missing.path && !FileManager.default.fileExists(atPath:missing.path),"fresh migration wrote a file")
        print("PASS: unknown/corrupt configurations preserved; fresh and legacy-only catalogs")
    }
}
