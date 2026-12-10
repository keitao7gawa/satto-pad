//
//  SattoPadSettingsView.swift
//  SattoPad
//
//  Native settings window for the preview shortcut and appearance.
//

import SwiftUI
import AppKit
import KeyboardShortcuts

extension Notification.Name {
    static let sattoPadShortcutDidChange = Notification.Name("SattoPad.shortcutDidChange")
    static let sattoPadEditorWillShow = Notification.Name("SattoPad.editorWillShow")
}

struct SattoPadSettingsView: View {
    var shortcutChanged: () -> Void = {}

    @State private var opacity: Double = OverlaySettingsStore.opacity
    @State private var fontSize: Double = OverlaySettingsStore.fontSize
    @State private var isShortcutDisabled = KeyboardShortcuts.getShortcut(for: .toggleSattoPad) == nil

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("プレビューのショートカット")
                    Spacer()
                    KeyboardShortcuts.Recorder(for: .toggleSattoPad) { _ in
                        shortcutDidChange()
                    }
                }

                if isShortcutDisabled {
                    Text("プレビューのショートカットは無効です")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Button("ショートカットを無効にする") {
                        KeyboardShortcuts.setShortcut(nil, for: .toggleSattoPad)
                        shortcutDidChange()
                    }
                    Button("既定に戻す") {
                        KeyboardShortcuts.reset(.toggleSattoPad)
                        shortcutDidChange()
                    }
                }
            } header: {
                Text("ショートカット")
            }

            Section {
                HStack {
                    Text("背景の不透明度")
                    Spacer()
                    Text("\(opacityPercent)%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Slider(value: opacityBinding, in: 0.05...1.0, step: 0.01)
                    .accessibilityLabel("背景の不透明度")
                    .accessibilityValue("\(opacityPercent)パーセント")

                HStack {
                    Text("文字サイズ")
                    Spacer()
                    Text(fontSizeDescription)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Stepper("", value: fontSizeBinding, in: 8.0...36.0, step: 1.0)
                        .labelsHidden()
                        .accessibilityLabel("文字サイズ")
                        .accessibilityValue(fontSizeDescription)
                }
            } header: {
                Text("外観")
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .onAppear {
            isShortcutDisabled = KeyboardShortcuts.getShortcut(for: .toggleSattoPad) == nil
        }
    }

    private var opacityBinding: Binding<Double> {
        Binding(
            get: { opacity },
            set: { newValue in
                let clamped = min(max(newValue, 0.05), 1.0)
                let rounded = (clamped * 100).rounded() / 100
                guard abs(rounded - opacity) > 0.000_001 else { return }
                opacity = rounded
                OverlaySettingsStore.opacity = rounded
            }
        )
    }

    private var fontSizeBinding: Binding<Double> {
        Binding(
            get: { fontSize },
            set: { newValue in
                let clamped = min(max(newValue, 8.0), 36.0)
                guard abs(clamped - fontSize) > 0.000_001 else { return }
                fontSize = clamped
                OverlaySettingsStore.fontSize = clamped
            }
        )
    }

    private var opacityPercent: Int {
        Int((opacity * 100).rounded())
    }

    private var fontSizeDescription: String {
        let value = fontSize.formatted(.number.precision(.fractionLength(0...2)))
        return "\(value)pt"
    }

    private func shortcutDidChange() {
        isShortcutDisabled = KeyboardShortcuts.getShortcut(for: .toggleSattoPad) == nil
        shortcutChanged()
        NotificationCenter.default.post(name: .sattoPadShortcutDidChange, object: nil)
    }
}

#Preview {
    SattoPadSettingsView()
}
