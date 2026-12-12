import AppKit
import SwiftUI

extension EditorRegression {
    static func checkHeaderTargets() {
        let names = ["短い名前", String(repeating: "長いファイル名", count: 20)]
        let entries = names.map {
            CatalogEntry(file: MemoFileReference.make(
                for: URL(fileURLWithPath: "/tmp/\($0).md"), bookmarkData: nil))
        }
        func descendants(_ node: NSView) -> [NSView] {
            node.subviews.flatMap { [$0] + descendants($0) }
        }
        for (width, memos, saving) in [(420.0, Array(entries.prefix(1)), false),
                                      (420.0, entries, false), (220.0, entries, true)] {
            let header = OverlayHeaderView(memoName: memos.last!.title, memoEntries: memos,
                selectedMemoID: memos.last!.id, canManageMemos: true, saveInProgress: saving,
                selectMemo: {_ in}, addMemo: {}, createMemo: {}, reloadFromDisk: {},
                openSettings: {}, close: {}, aboutVisibilityChanged: {_ in})
            let host = NSHostingView(rootView: header.padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: 100),
                styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            wait("AppKit memo menu") { descendants(host).contains { $0 is NSPopUpButton } }
            host.layoutSubtreeIfNeeded()
            let views = descendants(host)
            let popups = views.compactMap { $0 as? NSPopUpButton }
            require(popups.count == memos.count, "expected one actions menu and a selector only with multiple memos")
            guard let menu = popups.last, let container = menu.superview,
                  let close = views.compactMap({$0 as? NSButton}).last else {
                require(false, "native header controls not found")
                return
            }
            let bounds = menu.convert(menu.bounds, to: host)
            let wrapper = container.convert(container.bounds, to: host)
            // Some macOS versions draw this image in the button cell rather than a subview.
            let glyphRect = menu.subviews.first.map { $0.convert($0.bounds, to: host) } ?? bounds
            let closeRect = close.convert(close.bounds, to: host)
            let center = CGPoint(x: glyphRect.midX, y: glyphRect.midY)
            require(bounds.contains(center) && wrapper.contains(center),
                    "actions glyph lies outside the native menu hit region at width \(width): \(bounds), \(wrapper), \(glyphRect)")
            let probe = host.convert(center, to: host.superview)
            let hit = host.hitTest(probe)
            require(hit === menu || hit?.isDescendant(of: menu) == true,
                    "click on the actions glyph does not reach the native menu")
            require(bounds.maxX <= closeRect.minX, "actions menu and close overlap")
            if memos.count > 1 {
                let selector = popups[0].convert(popups[0].bounds, to: host)
                require(selector.maxX <= bounds.minX, "memo selector overlaps the actions menu")
            }
        }
        print("PASS: native actions menu remains reachable with one or multiple memos, including while saving")
    }
}
