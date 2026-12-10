//
//  OverlayHeaderView.swift
//  SattoPad
//
//  Extracted header view for the popover. Keeps layout compact and responsive
//  without introducing a second row.
//

import SwiftUI
import AppKit
#if canImport(KeyboardShortcuts)
import KeyboardShortcuts
#endif

struct OverlayHeaderView: View {
    @Binding var overlayOpacity: Double
    @Binding var overlayFontSize: Double
    @State private var showAboutSheet: Bool = false

    var addMemo: () -> Void
    var createMemo: () -> Void
    var canManageMemos: Bool
    var reloadFromDisk: () -> Void
    var close: () -> Void
    var aboutVisibilityChanged: (Bool) -> Void
    var shortcutChanged: () -> Void

    var body: some View {
        HStack(spacing: HeaderLayoutConstants.headerSpacing) {
            Spacer(minLength: 0)

            // Opacity
            VStack(spacing: 2) {
                Text("透明度 \(Int((overlayOpacity * 100).rounded()))%")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(width: HeaderLayoutConstants.opacitySliderWidth)
                    .multilineTextAlignment(.center)
                NativeSlider(value: $overlayOpacity, range: 0.05...1.0, isContinuous: true)
                    .frame(width: HeaderLayoutConstants.opacitySliderWidth)
            }

            // Font stepper (compact)
            HStack(spacing: HeaderLayoutConstants.headerSpacing - 2) {
                RepeatButton(onTap: { stepFont(-1) }, onRepeat: { stepFont(-1) }) {
                    Image(systemName: "textformat.size.smaller").imageScale(.small)
                }
                Text("\(Int(overlayFontSize))pt")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: HeaderLayoutConstants.fontLabelMinWidth)
                RepeatButton(onTap: { stepFont(+1) }, onRepeat: { stepFont(+1) }) {
                    Image(systemName: "textformat.size.larger").imageScale(.small)
                }
            }

            // Hotkey recorder (when available)
            #if canImport(KeyboardShortcuts)
            KeyboardShortcuts.Recorder(for: .toggleSattoPad, onChange: { _ in shortcutChanged() })
                .accessibilityLabel("プレビューのショートカット")
            #endif

            // Trailing pair: … + ×
            HStack(spacing: HeaderLayoutConstants.trailingPairSpacing) {
                Menu {
                    Button("既存のメモを追加…", action: addMemo).disabled(!canManageMemos)
                    Button("空のメモを作成…", action: createMemo).disabled(!canManageMemos)
                    Button("ファイルから再読み込み", action: reloadFromDisk)
                    Divider()
                    #if canImport(KeyboardShortcuts)
                    Button("ショートカットを無効にする") {
                        KeyboardShortcuts.setShortcut(nil, for: .toggleSattoPad)
                        shortcutChanged()
                    }
                    Button("既定のショートカットに戻す") {
                        KeyboardShortcuts.reset(.toggleSattoPad)
                        shortcutChanged()
                    }
                    Divider()
                    #endif
                    Button("About SattoPad", action: { showAboutSheet = true })
                    Divider()
                    Button("終了する", action: { NSApplication.shared.terminate(nil) })
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 12))
                        .frame(width: HeaderLayoutConstants.trailingIconSize, height: HeaderLayoutConstants.trailingIconSize)
                        .contentShape(Circle())
                }
                .menuStyle(.borderlessButton)

                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("メモ編集を閉じる")
            }
        }
        .sheet(isPresented: $showAboutSheet) {
            AboutView()
        }
        .onChange(of: showAboutSheet) { _, open in aboutVisibilityChanged(open) }
    }

    private func stepFont(_ delta: Double) {
        overlayFontSize = max(8.0, min(36.0, overlayFontSize + delta))
    }
}
