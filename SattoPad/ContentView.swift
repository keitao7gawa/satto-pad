//
//  ContentView.swift
//  SattoPad
//
//  Created by keitao7gawa on 2025/08/25.
//

import SwiftUI
import AppKit
// Shared UI components and constants
import CoreGraphics
#if canImport(KeyboardShortcuts)
import KeyboardShortcuts
#endif

struct ContentView: View {
    @FocusState private var isEditorFocused: Bool
    @State private var escapeKeyMonitor: Any?
    @State private var overlayOpacity: Double = OverlaySettingsStore.opacity
    @State private var overlayFontSize: Double = OverlaySettingsStore.fontSize
    @Environment(\.dismiss) private var dismiss
    @StateObject private var mdStore = MarkdownStore.shared
    @StateObject private var catalog = MemoCatalog.shared
    @State private var showConfirmReload: Bool = false
    @State private var showErrorAlert: Bool = false
    @State private var errorMessage: String = ""
    @State private var showWarningAlert: Bool = false
    @State private var warningMessage: String = ""
    @State private var showHotkeySheet: Bool = false

    var body: some View {
        let generation = mdStore.editorGeneration
        VStack(alignment: .leading, spacing: 8) {
            OverlayHeaderView(
                overlayOpacity: $overlayOpacity,
                overlayFontSize: $overlayFontSize,
                addMemo: { mdStore.pickMemo(in: catalog) },
                createMemo: { mdStore.createMemo(in: catalog) },
                canManageMemos: catalog.state != nil,
                reloadFromDisk: { requestReload() },
                close: { closePopover() }
            )
            .padding(.horizontal, 8)
            .padding(.top, 8)

            HStack {
                if let state = catalog.state, state.entries.count > 1 {
                    Menu {
                        ForEach(state.entries) { entry in
                            Button {
                                mdStore.selectMemo(entry.id, in: catalog)
                            } label: {
                                let sameTitle = state.entries.filter { $0.title == entry.title }.count > 1
                                let title = sameTitle ? "\(entry.title) ・ \(entry.file.path)" : entry.title
                                if entry.id == state.selectedID { Label(title, systemImage: "checkmark") }
                                else { Text(title) }
                            }
                        }
                    } label: {
                        Text(catalog.selected?.displayName ?? "メモを切り替え").lineLimit(1)
                    }
                    .accessibilityLabel("メモを切り替え")
                } else {
                    Text(mdStore.fileName).lineLimit(1)
                }
                if let id = mdStore.unavailableSelectionID ?? (mdStore.phase == .unavailable ? catalog.selected?.id : nil) {
                    Button("ファイルを再指定…") { mdStore.pickMemo(in: catalog, replacing: id) }
                }
                if let error = catalog.error { Text(error).lineLimit(3) }
                Spacer()
                if mdStore.isSaving {
                    Text("保存中…")
                } else if mdStore.saveIsBlocked {
                    Button("保存を再試行") { mdStore.saveNow() }
                    Button("下書きをコピー") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(mdStore.text, forType: .string)
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)

            TextEditor(text: Binding(
                get: { mdStore.text },
                set: { mdStore.setTextAndScheduleAutosave($0, generation: generation) }
            ))
                .id(generation)
                .disabled(mdStore.phase != .ready)
                .overlay {
                    if mdStore.phase != .ready {
                        Text(mdStore.previewText)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(8)
                    }
                }
                .font(.body)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(8)
                .focused($isEditorFocused)
                .onChange(of: isEditorFocused) { _, focused in
                    // When the editor gets focus, ensure overlay is adjustable
                    if focused {
                        OverlayManager.shared.setAdjustable(true)
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            isEditorFocused = true
            // When the popover opens, show overlay and allow drag to reposition
            OverlayManager.shared.setAdjustable(true)
            OverlayManager.shared.show()
            escapeKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                // keyCode 53 == Escape
                if event.keyCode == 53 {
                    closePopover()
                    return nil // consume the key event
                }
                return event
            }
        }
        .onDisappear {
            if let monitor = escapeKeyMonitor {
                NSEvent.removeMonitor(monitor)
                escapeKeyMonitor = nil
            }
            // Flush pending saves when view disappears
            mdStore.saveNow()
            // Hide overlay and disable adjustments when popover closes
            OverlayManager.shared.hide()
            OverlayManager.shared.setAdjustable(false)
        }
        .onChange(of: mdStore.lastErrorMessage) { _, newValue in
            guard let msg = newValue, !msg.isEmpty else { return }
            errorMessage = msg
            showErrorAlert = true
            mdStore.lastErrorMessage = nil
        }
        .onChange(of: mdStore.lastWarningMessage) { _, newValue in
            guard let msg = newValue, !msg.isEmpty else { return }
            warningMessage = msg
            showWarningAlert = true
            mdStore.lastWarningMessage = nil
        }
        .onChange(of: overlayOpacity) { _, newValue in
            let clamped = max(0.05, min(1.0, newValue))
            // Round to 2 decimals to stabilize float errors for 1% steps
            let rounded = (clamped * 100).rounded() / 100
            if abs(rounded - overlayOpacity) > 0.000_001 {
                overlayOpacity = rounded
            }
            OverlaySettingsStore.opacity = rounded
        }
        .onChange(of: overlayFontSize) { _, newValue in
            let clamped = max(8.0, min(36.0, newValue))
            if abs(clamped - overlayFontSize) > 0.000_001 {
                overlayFontSize = clamped
            }
            OverlaySettingsStore.fontSize = clamped
        }
        .alert("未保存の変更", isPresented: $showConfirmReload) {
            Button("破棄して再読み込み", role: .destructive) { mdStore.reloadFromDisk() }
            Button("キャンセル", role: .cancel) { }
        } message: {
            Text("保存されていない変更があります。破棄して再読み込みしますか？")
        }
        .alert("エラー", isPresented: $showErrorAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage)
        }
        .alert("警告", isPresented: $showWarningAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(warningMessage)
        }
    }

    private func closePopover() {
        // Try SwiftUI dismissal first
        dismiss()
        // Fallback: close the key window (works for MenuBarExtra window/popover)
        NSApp.keyWindow?.performClose(nil)
        // Also ensure overlay is hidden when closing via ESC or button
        OverlayManager.shared.hide()
        OverlayManager.shared.setAdjustable(false)
    }

    private func requestReload() {
        if mdStore.hasPendingChanges {
            showConfirmReload = true
        } else {
            mdStore.reloadFromDisk()
        }
    }

    private func stepFont(_ delta: Double) {
        overlayFontSize = max(8.0, min(36.0, overlayFontSize + delta))
    }
}



#Preview {
    ContentView()
}
