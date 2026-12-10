//
//  KeyboardShortcutsSupport.swift
//  SattoPad
//
//  KeyboardShortcuts integration helpers.
//

import Foundation
#if canImport(KeyboardShortcuts)
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    // The library distinguishes an absent default from the explicit disabled value.
    static let toggleSattoPad = sattoPreview(default: .init(.t, modifiers: [.command, .shift]))

    static func sattoPreview(default shortcut: KeyboardShortcuts.Shortcut) -> Self {
        Self("toggleSattoPad", default: shortcut)
    }
}
#endif
