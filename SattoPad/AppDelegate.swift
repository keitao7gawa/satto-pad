//
//  AppDelegate.swift
//  SattoPad
//
//  Created by SattoPad Assistant on 2025/08/25.
//

import Foundation
import SwiftUI
import AppKit
import Combine
import KeyboardShortcuts

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var settingsWindowController: NSWindowController?
    private var cancellables = Set<AnyCancellable>()
    private var overlayInteraction = OverlayInteraction()

    private var statusButton: NSStatusBarButton? { statusItem?.button }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Status item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(named: "MenubarIcon")
            button.image?.isTemplate = true
            button.action = #selector(togglePopover(_:))
            button.target = self
            button.setAccessibilityLabel("SattoPad を開く")
            button.setAccessibilityHelp("メモ編集を開きます")
        }

        // Popover content
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 420, height: 520)
        popover.contentViewController = NSHostingController(rootView: ContentView(
            closeEditor: { [weak self] in self?.closePopover(nil) },
            openSettings: { [weak self] in self?.showSettings(nil) },
            aboutVisibilityChanged: { [weak self] open in self?.updateOverlay(open ? .aboutOpened : .aboutClosed) }
        ))
        popover.delegate = self

        // Preload the explicitly selected memo before the first preview.
        observeMemoPreview()
        MarkdownStore.shared.loadOnLaunch()
        observeSessionInterruptions()

        // Register the configured press-and-hold shortcut.
        KeyboardShortcuts.onKeyDown(for: .toggleSattoPad) { [weak self] in
            self?.updateOverlay(.keyDown)
        }
        KeyboardShortcuts.onKeyUp(for: .toggleSattoPad) { [weak self] in
            self?.updateOverlay(.keyUp)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let store = MarkdownStore.shared
        store.finishComposition()
        guard store.hasPendingChanges || store.isSaving else { return .terminateNow }
        DispatchQueue.main.async {
            store.flush { saved in
                sender.reply(toApplicationShouldTerminate: saved)
                if !saved {
                    let alert = NSAlert()
                    alert.messageText = "未保存のメモがあります"
                    if store.saveBlock == .conflict {
                        alert.informativeText = "下書きと外部ファイルの変更を残すため終了しませんでした。メニューからメモを開き、先に下書きをコピーしてからファイルを再読み込みしてください。"
                    } else {
                        alert.informativeText = "下書きを残すため終了しませんでした。メニューからメモを開き、保存を再試行するか下書きをコピーしてください。"
                    }
                    alert.runModal()
                }
            }
        }
        return .terminateLater
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        OverlayManager.shared.reconcileScreenPlacement()
    }

    @objc func togglePopover(_ sender: Any?) {
        if popover.isShown {
            closePopover(sender)
        } else {
            showPopover(sender)
        }
    }

    private func showPopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }

        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Bring app forward enough to receive key events inside the popover
        NSApp.activate()
    }

    private func closePopover(_ sender: Any?) {
        popover.performClose(sender)
    }

    private func showSettings(_ sender: Any?) {
        let controller = settingsWindowController ?? makeSettingsWindowController()
        settingsWindowController = controller

        // Settings takes ownership before the editor popover closes so the
        // editorClosed callback cannot hide the passive preview it now owns.
        updateOverlay(.settingsOpened)

        NSApp.activate()
        if let window = controller.window, window.isMiniaturized {
            window.deminiaturize(sender)
        }
        controller.showWindow(sender)
        controller.window?.makeKeyAndOrderFront(sender)

        if popover.isShown {
            popover.performClose(sender)
        }
    }

    private func makeSettingsWindowController() -> NSWindowController {
        let settingsView = SattoPadSettingsView { [weak self] in
            self?.updateOverlay(.interruptHold)
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: settingsView))
        window.title = "SattoPad の設定"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setContentSize(NSSize(width: 420, height: 360))
        return NSWindowController(window: window)
    }

    private func updateOverlay(_ event: OverlayInteraction.Event) {
        overlayInteraction.apply(event)
        let presentation = overlayInteraction.presentation
        let settingsWindow = presentation == .settingsPreview ? settingsWindowController?.window : nil
        OverlayManager.shared.apply(presentation, below: settingsWindow)
    }

    private func isSettingsWindow(_ object: Any?) -> Bool {
        guard let window = object as? NSWindow else { return false }
        return window === settingsWindowController?.window
    }

    // MARK: - NSWindowDelegate (settings window lifecycle)

    func windowWillClose(_ notification: Notification) {
        guard isSettingsWindow(notification.object) else { return }
        updateOverlay(.settingsClosed)
    }

    func windowDidMiniaturize(_ notification: Notification) {
        guard isSettingsWindow(notification.object) else { return }
        updateOverlay(.settingsMiniaturized)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        guard isSettingsWindow(notification.object) else { return }
        updateOverlay(.settingsDeminiaturized)
    }

    private func observeSessionInterruptions() {
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.willSleepNotification)
            .merge(with: center.publisher(for: NSWorkspace.sessionDidResignActiveNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateOverlay(.interruptHold) }
            .store(in: &cancellables)
    }

    private func observeMemoPreview() {
        let store = MarkdownStore.shared
        store.$text.combineLatest(store.$phase)
            .map { MarkdownStore.previewText($0, phase: $1) }
            .removeDuplicates()
            .sink { OverlayManager.shared.update(text: $0) }
            .store(in: &cancellables)
    }

    // MARK: - NSPopoverDelegate
    func popoverWillShow(_ notification: Notification) {
        updateOverlay(.editorOpened)
        NotificationCenter.default.post(name: .sattoPadEditorWillShow, object: nil)
    }

    func popoverWillClose(_ notification: Notification) {
        updateOverlay(.editorClosed)
        MarkdownStore.shared.saveNow()
    }
}
