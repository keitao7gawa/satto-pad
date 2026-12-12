//
//  OverlayHeaderView.swift
//  SattoPad
//
//  Everyday header for the popover. The memo name leads; settings and
//  secondary memo actions live in the trailing menu.
//

import SwiftUI
import AppKit

struct OverlayHeaderView: View {
    let memoName: String
    let memoEntries: [CatalogEntry]
    let selectedMemoID: UUID?
    let canManageMemos: Bool
    let saveInProgress: Bool

    var selectMemo: (UUID) -> Void
    var addMemo: () -> Void
    var createMemo: () -> Void
    var reloadFromDisk: () -> Void
    var openSettings: () -> Void
    var close: () -> Void
    var aboutVisibilityChanged: (Bool) -> Void

    @State private var showAboutSheet: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            memoSelector
                .font(.headline)

            Spacer(minLength: 4)

            ZStack {
                if saveInProgress {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityLabel("保存中")
                }
            }
            .frame(width: 16, height: 16)
            .allowsHitTesting(false)

            Menu {
                Button("既存のメモを追加…", action: addMemo)
                    .disabled(!canManageMemos)
                Button("空のメモを作成…", action: createMemo)
                    .disabled(!canManageMemos)
                Button("ファイルから再読み込み", action: reloadFromDisk)

                Divider()

                Button("設定…", action: openSettings)

                Divider()

                Button("About SattoPad") { showAboutSheet = true }
                Button("終了する") { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 12))
                    .frame(width: 28, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28, height: 24)
            .accessibilityLabel("その他の操作")

            Button(action: close) {
                Image(systemName: "xmark")
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("メモ編集を閉じる")
        }
        .sheet(isPresented: $showAboutSheet) {
            AboutView()
        }
        .onChange(of: showAboutSheet) { _, open in
            aboutVisibilityChanged(open)
        }
    }

    @ViewBuilder
    private var memoSelector: some View {
        if memoEntries.count > 1 {
            Menu {
                ForEach(memoEntries) { entry in
                    Button {
                        selectMemo(entry.id)
                    } label: {
                        if entry.id == selectedMemoID {
                            Label(menuTitle(for: entry), systemImage: "checkmark")
                        } else {
                            Text(menuTitle(for: entry))
                        }
                    }
                    .accessibilityLabel(menuTitle(for: entry))
                    .accessibilityValue(entry.id == selectedMemoID ? "選択中" : "")
                    .accessibilityAddTraits(entry.id == selectedMemoID ? .isSelected : [])
                }
            } label: {
                HStack(spacing: 4) {
                    Text(memoName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .accessibilityLabel("メモを切り替え")
            .accessibilityValue(memoName)
        } else {
            Text(memoName)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityLabel("現在のメモ: \(memoName)")
        }
    }

    private func menuTitle(for entry: CatalogEntry) -> String {
        let duplicate = memoEntries.filter { $0.title == entry.title }.count > 1
        return duplicate ? "\(entry.title) ・ \(entry.file.path)" : entry.title
    }
}
