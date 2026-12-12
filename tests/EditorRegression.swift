import SwiftUI
import AppKit

// This is a real SwiftUI/AppKit edit session in an offscreen window, not a physical IME.
private struct Host: View {
    @ObservedObject var store: MarkdownStore

    var body: some View {
        VStack {
            if store.isSaving { Text("保存中…") }
            MemoEditor(store: store, generation: store.editorGeneration, focusRequest: 1)
                .id(store.editorGeneration)
        }
    }
}

@main @MainActor struct EditorRegression {
    static func findEditor(_ view: NSView) -> NSTextView? {
        if let editor = view as? NSTextView { return editor }
        for child in view.subviews {
            if let editor = findEditor(child) { return editor }
        }
        return nil
    }

    static func require(_ ok: Bool, _ message: String) {
        if !ok { print("FAIL: \(message)"); exit(1) }
    }

    static func wait(_ label: String, until ready: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: 5)
        while !ready() {
            require(Date() < deadline, "timeout: \(label)")
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    static func main() throws {
        _ = NSApplication.shared
        checkHeaderTargets()
        let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let a = dir.appendingPathComponent("a.md"), b = dir.appendingPathComponent("b.md")
        try Data("🍵AxyzB".utf8).write(to: a)
        try Data("別".utf8).write(to: b)
        let store = MarkdownStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.activateMemoFile(.make(for: a, bookmarkData: nil))
        wait("load") { store.phase == .ready }

        let window = NSWindow(contentRect: NSMakeRect(0, 0, 420, 520), styleMask: .titled, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: Host(store: store))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        wait("editor") { findEditor(host) != nil }
        let editor = findEditor(host)!
        require(window.firstResponder === editor, "editor not focused")
        let current = NSMakeRange(NSNotFound, 0)
        require(editor.accessibilityLabel() == "メモ本文", "accessibility label")
        editor.setSelectedRange(NSMakeRange(3, 0))
        editor.setMarkedText("かな", selectedRange: NSMakeRange(2, 0), replacementRange: current)
        editor.setMarkedText("", selectedRange: NSMakeRange(0, 0), replacementRange: current)
        require(!store.isComposing && !editor.hasMarkedText() && !store.hasPendingChanges, "cancel left a phantom draft")
        print("PASS: removing the last marked character cancels composition")

        editor.setSelectedRange(NSMakeRange(7, 0))
        editor.insertText("a1", replacementRange: current)
        require(store.text == "🍵AxyzBa1" && store.hasPendingChanges, "Latin edit")
        editor.setSelectedRange(NSMakeRange(3, 3))
        editor.setMarkedText("にほん", selectedRange: NSMakeRange(3, 0), replacementRange: current)
        wait("prior autosave") { !store.hasPendingChanges && !store.isSaving }
        host.layoutSubtreeIfNeeded()
        require(try String(contentsOf: a, encoding: .utf8) == "🍵AxyzBa1", "provisional text reached disk")
        require(store.previewText == "🍵AxyzBa1", "provisional text reached preview")
        require(editor.markedRange() == NSMakeRange(3, 3) && editor.selectedRange() == NSMakeRange(6, 0),
                "prior autosave discarded composition or moved caret")
        print("PASS: Latin autosave, preview and marked range during save")

        editor.setMarkedText("日本", selectedRange: NSMakeRange(0, 2), replacementRange: current)
        store.lastWarningMessage = "force a parent update"
        host.layoutSubtreeIfNeeded()
        require(editor.selectedRange() == NSMakeRange(3, 2) && editor.hasMarkedText(), "candidate selection")
        editor.insertText("日本", replacementRange: current)
        require(!editor.hasMarkedText() && editor.selectedRange() == NSMakeRange(5, 0), "commit caret")
        wait("commit autosave") { !store.hasPendingChanges && !store.isSaving }
        require(try String(contentsOf: a, encoding: .utf8) == "🍵A日本Ba1", "commit at wrong position")
        print("PASS: candidate replacement and UTF-16 selection after emoji")

        editor.setMarkedText("語", selectedRange: NSMakeRange(1, 0), replacementRange: current)
        editor.unmarkText()
        require(store.text == "🍵A日本語Ba1", "unmark without insert")
        editor.setMarkedText("！", selectedRange: NSMakeRange(1, 0), replacementRange: current)
        store.saveNow()
        wait("close") { !store.hasPendingChanges && !store.isSaving }
        require(try String(contentsOf: a, encoding: .utf8) == "🍵A日本語！Ba1", "close lost composition")
        print("PASS: unmark and close-time save")

        editor.setMarkedText("続", selectedRange: NSMakeRange(1, 0), replacementRange: current)
        store.activateMemoFile(.make(for: b, bookmarkData: nil))
        wait("switch") { store.phase == .ready && store.text == "別" && findEditor(host)?.string == "別" }
        require(try String(contentsOf: a, encoding: .utf8) == "🍵A日本語！続Ba1", "switch lost composition")
        editor.insertText("stale", replacementRange: current)
        require(store.text == "別", "stale edit leaked into new generation")
        print("PASS: switch flush and late callback isolation")

        let next = findEditor(host)!
        next.setSelectedRange(NSMakeRange(1, 0))
        next.insertText("🦋", replacementRange: current)
        store.saveNow()
        wait("before replacement") { !store.isSaving }
        require(next.undoManager?.canUndo == true, "typing lost undo")
        try Data("新".utf8).write(to: b, options: .atomic)
        wait("clean replacement") { next.string == "新" }
        require(next.undoManager?.canUndo == false, "stale undo can access an invalid range")
        print("PASS: external reload clears only this editor’s stale undo history")

        next.setSelectedRange(NSMakeRange(1, 0))
        next.insertText("X", replacementRange: current)
        wait("close undo group") { next.undoManager?.groupingLevel == 0 }
        next.undoManager?.undo()
        require(next.string == "新" && store.text == "新", "undo did not reach draft")
        next.undoManager?.redo()
        require(next.string == "新X" && store.text == "新X", "redo did not reach draft")
        next.undoManager?.undo()
        require(!store.hasPendingChanges, "undo back to disk still pending")
        print("PASS: Undo/Redo update the draft before autosave")

        next.setSelectedRange(NSMakeRange(1, 0))
        next.setMarkedText("めも", selectedRange: NSMakeRange(2, 0), replacementRange: current)
        try Data("外部".utf8).write(to: b, options: .atomic)
        wait("external conflict") { store.saveBlock == .conflict }
        require(next.hasMarkedText() && next.string == "新めも", "external write replaced composition")
        next.insertText("メモ", replacementRange: current)
        store.saveNow()
        require(store.text == "新メモ" && store.hasPendingChanges && store.saveBlock == .conflict, "draft lost")
        require(try String(contentsOf: b, encoding: .utf8) == "外部", "external content overwritten")
        print("PASS: external replacement keeps both versions")
    }
}
