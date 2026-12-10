import CoreGraphics

enum OverlayPresentation {
    case hidden, peek, adjusting, settingsPreview
}

/// AppKit and shortcut callbacks are inputs. Only the derived presentation drives the panel.
struct OverlayInteraction {
    enum Event {
        case keyDown, keyUp, editorOpened, editorClosed, aboutOpened, aboutClosed, interruptHold
        case settingsOpened, settingsClosed, settingsMiniaturized, settingsDeminiaturized
    }

    private var keyHeld = false
    private var editorOpen = false
    private var aboutOpen = false
    private var settingsOpen = false

    var presentation: OverlayPresentation {
        if editorOpen { return aboutOpen ? .hidden : .adjusting }
        if settingsOpen { return .settingsPreview }
        return keyHeld ? .peek : .hidden
    }

    mutating func apply(_ event: Event) {
        switch event {
        case .keyDown:
            // The active editor (including the shortcut recorder) and the open
            // settings window own input until they close.
            if !editorOpen && !settingsOpen { keyHeld = true }
        case .keyUp, .interruptHold:
            keyHeld = false
        case .editorOpened:
            keyHeld = false
            editorOpen = true
        case .editorClosed:
            keyHeld = false
            editorOpen = false
            aboutOpen = false
        case .aboutOpened:
            aboutOpen = editorOpen
        case .aboutClosed:
            aboutOpen = false
        case .settingsOpened, .settingsDeminiaturized:
            // A hold that was armed before Settings appeared must not leak back
            // into a peek after Settings closes.
            keyHeld = false
            settingsOpen = true
        case .settingsClosed, .settingsMiniaturized:
            keyHeld = false
            settingsOpen = false
        }
    }
}

enum OverlayPlacement {
    static func clamp(_ frame: CGRect, to visible: CGRect) -> CGRect {
        let width = min(frame.width, visible.width)
        let height = min(frame.height, visible.height)
        return CGRect(
            x: min(max(frame.minX, visible.minX), visible.maxX - width),
            y: min(max(frame.minY, visible.minY), visible.maxY - height),
            width: width,
            height: height
        )
    }
}
