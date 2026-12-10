import CoreGraphics
import Foundation

private struct RegressionFailure: Error, CustomStringConvertible {
    let description: String
}

@main struct OverlayRegression {
    static func main() throws {
        try scenario("a held shortcut only shows a read-only peek", [
            (.keyDown, .peek), (.keyDown, .peek), (.keyUp, .hidden), (.keyUp, .hidden)
        ])
        try scenario("entering the editor transfers ownership from a held shortcut", [
            (.keyDown, .peek), (.editorOpened, .adjusting), (.keyUp, .adjusting),
            (.keyDown, .adjusting), (.editorClosed, .hidden), (.keyUp, .hidden),
            (.keyDown, .peek), (.keyUp, .hidden)
        ])
        try scenario("closing the editor cannot resurrect a suspended long press", [
            (.keyDown, .peek), (.editorOpened, .adjusting), (.editorClosed, .hidden),
            (.keyUp, .hidden)
        ])
        try scenario("About suspends adjustment and only returns to its owning editor", [
            (.editorOpened, .adjusting), (.aboutOpened, .hidden),
            (.keyDown, .hidden), (.keyUp, .hidden), (.aboutClosed, .adjusting),
            (.editorClosed, .hidden), (.aboutClosed, .hidden)
        ])
        try scenario("an orphaned About dismissal cannot hide the next editor or show a popover", [
            (.aboutOpened, .hidden), (.editorOpened, .adjusting), (.aboutOpened, .hidden),
            (.editorClosed, .hidden), (.aboutClosed, .hidden), (.editorOpened, .adjusting)
        ])
        try scenario("rebinding or interrupting a hold leaves the editor alone", [
            (.keyDown, .peek), (.interruptHold, .hidden), (.keyUp, .hidden),
            (.editorOpened, .adjusting), (.interruptHold, .adjusting), (.editorClosed, .hidden)
        ])
        try placement()
        print("7/7 overlay behavior tests passed")
    }

    private static func scenario(_ name: String, _ steps: [(OverlayInteraction.Event, OverlayPresentation)]) throws {
        var state = OverlayInteraction()
        if state.presentation != .hidden { throw RegressionFailure(description: "a new launch displays a preview") }
        for (event, expected) in steps {
            state.apply(event)
            guard state.presentation == expected else {
                throw RegressionFailure(description: "\(name), event \(event): \(state.presentation) != \(expected)")
            }
        }
        print("PASS \(name)")
    }

    private static func placement() throws {
        let visible = CGRect(x: -900, y: 22, width: 900, height: 610)
        let inset = CGRect(x: -860, y: 43, width: 360, height: 220)
        let detachedScreen = CGRect(x: 1000, y: 830, width: 360, height: 220)
        let fallback = OverlayPlacement.clamp(detachedScreen, to: visible)
        guard OverlayPlacement.clamp(inset, to: visible) == inset,
              visible.contains(fallback), fallback.size == detachedScreen.size,
              fallback.maxX == visible.maxX, fallback.maxY == visible.maxY else {
            throw RegressionFailure(description: "the preview escaped the surviving display or moved gratuitously")
        }
        let smallDisplay = CGRect(x: 0, y: 10, width: 320, height: 160)
        guard OverlayPlacement.clamp(detachedScreen, to: smallDisplay) == smallDisplay else {
            throw RegressionFailure(description: "oversize preview did not fit into the surviving usable area")
        }
        print("PASS display clamp preserves layout when usable and fits small, detached, negative-origin screens")
    }
}
