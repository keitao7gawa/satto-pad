import AppKit
import SwiftUI

/// The input method owns the live document and selection until composition ends.
struct MemoEditor: NSViewRepresentable {
    @ObservedObject var store: MarkdownStore
    let generation: UInt64
    let focusRequest: UInt

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = Editor.scrollableTextView()
        let editor = scroll.documentView as! Editor
        editor.store = store
        editor.generation = generation
        editor.isRichText = false
        editor.importsGraphics = false
        editor.allowsUndo = true
        // Undo/redo can edit the backing storage without a text-change callback.
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(editor, selector: #selector(Editor.undoDidChange(_:)),
                                                   name: name, object: editor.undoManager)
        }
        editor.font = NSFont.preferredFont(forTextStyle: .body)
        editor.setAccessibilityLabel("メモ本文")
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard generation == store.editorGeneration, let editor = scroll.documentView as? Editor else { return }
        let ready = store.phase == .ready
        if editor.isEditable != ready { editor.isEditable = ready }
        if !editor.hasMarkedText(), editor.string != store.text {
            // Only disk loads replace the buffer. Don't allow undo into a previous disk revision.
            editor.breakUndoCoalescing()
            editor.undoManager?.removeAllActions()
            editor.string = store.text
        }
        if ready, editor.lastFocusRequest != focusRequest {
            editor.lastFocusRequest = focusRequest
            editor.requestFocus()
        }
    }

    private final class Editor: NSTextView {
        // AppKit registers undo operations against internal typing objects, not the view.
        private let editorUndo = UndoManager()
        override var undoManager: UndoManager? { editorUndo }

        weak var store: MarkdownStore?
        var generation: UInt64 = 0
        var lastFocusRequest: UInt?
        private var focusPending = false

        func requestFocus() {
            focusPending = true
            if let window, window.makeFirstResponder(self) { focusPending = false }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if focusPending, window != nil { requestFocus() }
        }

        override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
            super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
            // Deleting the last marked character can clear the range *after* didChangeText.
            if !hasMarkedText(), store?.isComposing == true {
                store?.editorDidChange(self, generation: generation)
            }
        }

        @objc func undoDidChange(_ notification: Notification) {
            store?.editorDidChange(self, generation: generation)
        }

        override func didChangeText() {
            super.didChangeText()
            store?.editorDidChange(self, generation: generation)
        }
    }
}
