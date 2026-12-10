import AppKit
import Foundation
import KeyboardShortcuts

@main struct ShortcutSettingsRegression {
    @MainActor static func main() {
        guard Bundle.main.bundleIdentifier?.hasPrefix("test.sattopad.shortcuts.") == true,
              let home = ProcessInfo.processInfo.environment["SATTO_SHORTCUT_TEST_HOME"],
              URL(fileURLWithPath: home).resolvingSymlinksInPath() ==
                URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath(),
              CommandLine.arguments.count == 2 else {
            fatalError("Shortcut persistence must run in a disposable test bundle and home")
        }
        // This is the app's name/storage policy with test-only chords. Never construct the
        // production .toggleSattoPad in this executable; the library may register on writes.
        let modifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
        let initial = KeyboardShortcuts.Shortcut(.f18, modifiers: modifiers)
        let custom = KeyboardShortcuts.Shortcut(.f19, modifiers: modifiers)
        let name = KeyboardShortcuts.Name.sattoPreview(default: initial)
        switch CommandLine.arguments[1] {
        case "fresh":
            precondition(name.shortcut == initial, "fresh default did not initialize")
            name.shortcut = nil
            precondition(name.shortcut == nil, "clear did not disable shortcut")
        case "cleared":
            precondition(name.shortcut == nil, "shortcut was re-enabled across launch")
            name.shortcut = custom
        case "rebound":
            precondition(name.shortcut == custom, "custom shortcut did not persist")
            KeyboardShortcuts.reset(name)
        case "restored":
            precondition(name.shortcut == initial, "reset did not persist the default")
        default:
            fatalError("Unknown lifecycle check")
        }
        _ = UserDefaults.standard.synchronize()
        print("PASS shortcut setting: \(CommandLine.arguments[1])")
    }
}
