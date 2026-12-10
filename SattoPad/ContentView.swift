//
//  ContentView.swift
//  SattoPad
//
//  Created by keitao7gawa on 2025/08/25.
//

import SwiftUI
import AppKit
import Combine
import KeyboardShortcuts

struct ContentView: View {
    var closeEditor: () -> Void = {}
    var openSettings: () -> Void = {}
    var aboutVisibilityChanged: (Bool) -> Void = { _ in }

    @FocusState private var isEditorFocused: Bool
    @StateObject private var mdStore = MarkdownStore.shared
    @StateObject private var catalog = MemoCatalog.shared
    @State private var showConfirmReload: Bool = false
    @State private var errorMessage: String?
    @State private var showWarningAlert: Bool = false
    @State private var warningMessage: String = ""
    @State private var shortcutHint: String?

    var body: some View {
        let generation = mdStore.editorGeneration
        VStack(alignment: .leading, spacing: 8) {
            header

            statusSection

            TextEditor(text: Binding(
                get: { mdStore.text },
                set: { mdStore.setTextAndScheduleAutosave($0, generation: generation) }
            ))
            .id(generation)
            .disabled(mdStore.phase != .ready)
            .overlay(alignment: .topLeading) {
                editorOverlay
                    .padding(8)
                    .allowsHitTesting(false)
            }
            .font(.body)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(8)
            .focused($isEditorFocused)
            .accessibilityLabel("メモ本文")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            refreshShortcutHint()
            consumeStoreMessages()
            isEditorFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .sattoPadEditorWillShow)) { _ in
            refreshShortcutHint()
            consumeStoreMessages()
            isEditorFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .sattoPadShortcutDidChange)) { _ in
            refreshShortcutHint()
        }
        .onChange(of: mdStore.lastErrorMessage) { _, newValue in
            guard let message = newValue, !message.isEmpty else { return }
            errorMessage = message
            mdStore.lastErrorMessage = nil
        }
        .onChange(of: mdStore.lastWarningMessage) { _, newValue in
            guard let message = newValue, !message.isEmpty else { return }
            warningMessage = message
            showWarningAlert = true
            mdStore.lastWarningMessage = nil
        }
        .onChange(of: mdStore.phase) { _, newValue in
            if newValue == .loading || (newValue == .ready && !mdStore.saveIsBlocked) {
                errorMessage = nil
            }
        }
        .onChange(of: mdStore.saveIsBlocked) { _, newValue in
            if !newValue && mdStore.phase == .ready {
                errorMessage = nil
            }
        }
        .alert("未保存の変更", isPresented: $showConfirmReload) {
            Button("破棄して再読み込み", role: .destructive) { mdStore.reloadFromDisk() }
            Button("キャンセル", role: .cancel) { }
        } message: {
            if mdStore.saveBlock == .conflict {
                Text("外部の変更を読み込むと下書きは破棄されます。残す場合はキャンセルし、先に下書きをコピーしてください。")
            } else {
                Text("保存されていない変更があります。破棄して再読み込みしますか？")
            }
        }
        .alert("警告", isPresented: $showWarningAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(warningMessage)
        }
    }

    private var header: some View {
        OverlayHeaderView(
            memoName: selectedMemoName,
            memoEntries: memoEntries,
            selectedMemoID: catalog.state?.selectedID,
            canManageMemos: catalog.state != nil,
            selectMemo: { mdStore.selectMemo($0, in: catalog) },
            addMemo: { mdStore.pickMemo(in: catalog) },
            createMemo: { mdStore.createMemo(in: catalog) },
            reloadFromDisk: { requestReload() },
            openSettings: openSettings,
            close: closeEditor,
            aboutVisibilityChanged: aboutVisibilityChanged
        )
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            statusLine

            if let block = mdStore.saveBlock {
                HStack {
                    if block == .conflict {
                        Button("下書きをコピー") { copyDraft() }
                        Button("ファイルから再読み込み…") { requestReload() }
                    } else {
                        Button("保存を再試行") { mdStore.saveNow() }
                        Button("下書きをコピー") { copyDraft() }
                    }
                }
                .font(.caption)
            }

            ForEach(visibleErrors, id: \.self) { message in
                errorRow(message)
            }
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private var statusLine: some View {
        if hasStatusContent {
            HStack(spacing: 6) {
                if mdStore.isSaving {
                    ProgressView()
                        .controlSize(.small)
                    Text("保存中…")
                } else if mdStore.saveIsBlocked {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("保存できません。下書きは保持されています。")
                } else if mdStore.phase == .loading {
                    ProgressView()
                        .controlSize(.small)
                    Text("メモを読み込み中…")
                } else if mdStore.phase == .unavailable {
                    Image(systemName: "exclamationmark.octagon.fill")
                        .foregroundStyle(.red)
                    Text("メモを開けません")
                }

                Spacer(minLength: 0)

                if let recovery {
                    Button(recoveryTitle(recovery)) {
                        mdStore.recoverMemo(in: catalog)
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func errorRow(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)

            Text(message)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .font(.caption)
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    @ViewBuilder
    private var editorOverlay: some View {
        if mdStore.phase != .ready {
            Text(mdStore.previewText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
        } else if mdStore.text.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("ここに入力…")
                if let shortcutHint {
                    Text("\(shortcutHint) を押している間だけプレビュー")
                        .font(.caption)
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    private var memoEntries: [CatalogEntry] {
        catalog.state?.entries ?? []
    }

    private var selectedMemoName: String {
        if let entry = memoEntries.first(where: { $0.id == catalog.state?.selectedID }) {
            return entry.title
        }
        return mdStore.fileName.isEmpty ? "メモ" : mdStore.fileName
    }

    private var recovery: MarkdownStore.RecoveryTarget? {
        mdStore.recoveryTarget(in: catalog)
    }

    private func recoveryTitle(_ target: MarkdownStore.RecoveryTarget) -> LocalizedStringKey {
        switch target {
        case .current: "このメモを再指定…"
        case .failedSwitch: "切替先を再指定…"
        }
    }

    private var hasStatusContent: Bool {
        mdStore.isSaving
            || mdStore.saveIsBlocked
            || mdStore.phase == .loading
            || mdStore.phase == .unavailable
            || recovery != nil
    }

    private var visibleErrors: [String] {
        var messages: [String] = []
        if let message = errorMessage, !message.isEmpty {
            messages.append(message)
        }
        if let failure = mdStore.selectionFailure, failure.id == recovery?.id,
           !messages.contains(failure.message) {
            messages.append(failure.message)
        }
        if let message = catalog.error, !message.isEmpty, !messages.contains(message) {
            messages.append(message)
        }
        return messages
    }

    private func refreshShortcutHint() {
        shortcutHint = KeyboardShortcuts.getShortcut(for: .toggleSattoPad)?.description
    }

    private func consumeStoreMessages() {
        if let message = mdStore.lastErrorMessage, !message.isEmpty {
            errorMessage = message
            mdStore.lastErrorMessage = nil
        }
        if let message = mdStore.lastWarningMessage, !message.isEmpty {
            warningMessage = message
            showWarningAlert = true
            mdStore.lastWarningMessage = nil
        }
    }

    private func copyDraft() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(mdStore.text, forType: .string)
    }

    private func requestReload() {
        if mdStore.hasPendingChanges {
            showConfirmReload = true
        } else {
            mdStore.reloadFromDisk()
        }
    }
}

#Preview {
    ContentView()
}
