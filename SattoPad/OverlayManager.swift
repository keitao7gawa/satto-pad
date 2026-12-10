//
//  OverlayManager.swift
//  SattoPad
//
//  Manages a lightweight floating overlay window to preview memo content.
//  Refactored for improved readability and maintainability with separated concerns.
//

import Foundation
import AppKit
import SwiftUI

private final class OverlayPanel: NSPanel {
    // A borderless panel normally cannot become key. The adjustable preview
    // needs to receive the first click so its header can start a native drag.
    override var canBecomeKey: Bool { true }
}

@MainActor
final class OverlayManager: NSObject, ObservableObject {
    static let shared = OverlayManager()

    private var panel: NSPanel?
    private var hostingView: NSHostingView<OverlayPreviewView>?

    // Normalized position within the target screen (0..1 from top-left)
    private let defaults = UserDefaults.standard
    private let positionXKey = "sattoPad.overlay.positionX"
    private let positionYKey = "sattoPad.overlay.positionY"
    private let screenIdKey = "sattoPad.overlay.screenId"

    private var presentation = OverlayPresentation.hidden
    private var isAdjustable: Bool { presentation == .adjusting }
    private var memoText = ""

    // A move or resize can finish after the transient editor has already
    // closed. Track the adjustment that started while the editor owned the
    // panel, and bind it to that editor session so a delayed callback cannot
    // write stale geometry over a later session.
    private struct PendingAdjustment {
        let session: Int
        let screen: NSScreen?
    }
    private var pendingMove: PendingAdjustment?
    private var pendingResize: PendingAdjustment?
    private var editorSession = 0
    private var isApplyingProgrammaticFrame = false

    private override init() {}

    func update(text: String) {
        memoText = text
        hostingView?.rootView = OverlayPreviewView(text: text, adjustable: isAdjustable)
    }

    func apply(_ next: OverlayPresentation, below settingsWindow: NSWindow? = nil) {
        guard next != presentation else {
            if next == .settingsPreview { placeBehindSettings(settingsWindow) }
            return
        }
        if presentation == .adjusting, next != .adjusting {
            capturePendingAdjustments()
        } else if presentation != .adjusting, next != .adjusting {
            // Once the editor has relinquished ownership, a tracked adjustment
            // has been captured. A later peek/settings placement must not be
            // mistaken for its completion.
            pendingMove = nil
            pendingResize = nil
        }
        if next == .adjusting {
            editorSession &+= 1
            // A new editor session starts fresh. Any adjustment from the
            // previous ownership was captured when it changed, so discard a
            // completion that has not arrived yet rather than let it settle
            // this session.
            pendingMove = nil
            pendingResize = nil
        }
        presentation = next
        if next == .hidden {
            panel?.orderOut(nil)
            return
        }

        if let panel = panel {
            if let hosting = panel.contentView as? DraggableHostingView<OverlayPreviewView> {
                configureAdjustableBehavior(panel, hosting: hosting)
                hosting.rootView = OverlayPreviewView(text: memoText, adjustable: isAdjustable)
            }
            updateLevel(for: next, panel: panel)
            if !panel.isVisible {
                positionPanelInitial(panel)
                panel.orderFrontRegardless()
            } else if next != .settingsPreview {
                panel.orderFrontRegardless()
            }
            if next == .settingsPreview { placeBehindSettings(settingsWindow) }
        } else {
            let panel = createOverlayPanel()
            let hosting = createHostingView()
            configurePanel(panel, with: hosting)
            updateLevel(for: next, panel: panel)
            positionPanelInitial(panel)
            self.panel = panel
            self.hostingView = hosting
            panel.orderFrontRegardless()
            if next == .settingsPreview { placeBehindSettings(settingsWindow) }
        }
    }

    private func updateLevel(for presentation: OverlayPresentation, panel: NSPanel) {
        let isSettingsPreview = presentation == .settingsPreview
        panel.isFloatingPanel = !isSettingsPreview
        panel.level = isSettingsPreview ? .normal : .statusBar
    }

    /// The passive settings preview must not cover the controls that own it.
    private func placeBehindSettings(_ settingsWindow: NSWindow?) {
        guard let panel = panel,
              let settingsWindow = settingsWindow,
              settingsWindow.windowNumber > 0 else { return }
        panel.order(.below, relativeTo: settingsWindow.windowNumber)
    }

    // MARK: - Window Creation and Configuration
    
    private func createOverlayPanel() -> NSPanel {
        let panel = OverlayPanel(
            contentRect: NSRect(x: 0, y: 0, width: OverlaySettingsStore.width, height: OverlaySettingsStore.height),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        return panel
    }
    
    private func createHostingView() -> DraggableHostingView<OverlayPreviewView> {
        let view = OverlayPreviewView(text: memoText, adjustable: isAdjustable)
        return DraggableHostingView(rootView: view)
    }
    
    private func configurePanel(_ panel: NSPanel, with hosting: DraggableHostingView<OverlayPreviewView>) {
        // Basic panel properties
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        panel.minSize = NSSize(width: 200, height: 120)
        
        // Set content view and delegate
        panel.contentView = hosting
        panel.delegate = self
        
        // Configure adjustable behavior
        configureAdjustableBehavior(panel, hosting: hosting)
    }
    
    private func configureAdjustableBehavior(_ panel: NSPanel, hosting: DraggableHostingView<OverlayPreviewView>) {
        // 調整モード時でもウィンドウ背景での移動は無効化（スクロールバー操作を優先）
        panel.isMovableByWindowBackground = false
        panel.ignoresMouseEvents = !isAdjustable
        hosting.isDraggable = isAdjustable
        
        // Configure resizable behavior
        var mask = panel.styleMask
        if isAdjustable {
            mask.insert(.resizable)
        } else {
            mask.remove(.resizable)
        }
        panel.styleMask = mask
    }

    // MARK: - Positioning

    private func positionPanelInitial(_ panel: NSPanel) {
        let (screen, normX, normY) = loadPosition()
        guard let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let size = CGSize(width: OverlaySettingsStore.width, height: OverlaySettingsStore.height)
        let origin = convertNormalizedToScreenOrigin(normX: normX, normY: normY, size: size, screen: targetScreen)
        let frame = OverlayPlacement.clamp(CGRect(origin: origin, size: size), to: targetScreen.visibleFrame)
        setFrameProgrammatically(frame, for: panel)
    }

    /// App-internal placement is never a user adjustment. Suppress tracking
    /// while the frame changes so window notifications cannot persist it.
    private func setFrameProgrammatically(_ frame: CGRect, for panel: NSPanel) {
        isApplyingProgrammaticFrame = true
        defer { isApplyingProgrammaticFrame = false }
        panel.setFrame(frame, display: false)
    }

    func reconcileScreenPlacement() {
        guard let panel, panel.isVisible, presentation != .hidden else { return }
        // An unplugged display may leave the panel outside any available screen. Don't
        // persist that automatic move, so the user's preferred screen is still remembered.
        let frame = panel.frame
        let screens = NSScreen.screens
        if let screen = screens.max(by: { intersectionArea(frame, $0.visibleFrame) < intersectionArea(frame, $1.visibleFrame) }),
           intersectionArea(frame, screen.visibleFrame) > 0 {
            setFrameProgrammatically(OverlayPlacement.clamp(frame, to: screen.visibleFrame), for: panel)
        } else {
            positionPanelInitial(panel)
        }
    }

    private func intersectionArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }

    /// Explicit start for a header drag. AppKit's `windowWillMove` also signals
    /// this, but recording the user's intent here keeps ownership correct if a
    /// transient click-away closes the editor first.
    func beginUserMove(for panel: NSPanel) {
        beginUserAdjustment(for: panel, resize: false, explicit: true)
    }

    func savePosition(for panel: NSPanel) {
        guard panel === self.panel else { return }

        // This is the definitive end of the header drag (after performDrag).
        // Validate the tracked move before consuming it; an unmatched pending
        // belongs to another session and must be left alone.
        if let pending = pendingMove {
            guard pending.session == editorSession else { return }
            pendingMove = nil
            persistPosition(for: panel, fallbackScreen: pending.screen)
            return
        }
        // A live drag whose start was not tracked still persists its frame.
        guard isAdjustable else { return }
        persistPosition(for: panel, fallbackScreen: nil)
    }

    private func persistPosition(for panel: NSPanel, fallbackScreen: NSScreen?) {
        guard let screen = persistenceScreen(for: panel, fallback: fallbackScreen) else { return }
        let origin = panel.frame.origin
        let normalized = convertScreenOriginToNormalized(origin: origin, size: panel.frame.size, screen: screen)
        defaults.set(normalized.x, forKey: positionXKey)
        defaults.set(normalized.y, forKey: positionYKey)
        defaults.set(screen.displayID, forKey: screenIdKey)
    }

    /// The editor can lose ownership before the native completion arrives.
    /// Snapshot a genuine in-flight adjustment now; its completion can still
    /// refine the values while it belongs to the same editor session.
    private func capturePendingAdjustments() {
        guard let panel else { return }
        if let pending = pendingMove, pending.session == editorSession {
            persistPosition(for: panel, fallbackScreen: pending.screen)
        }
        if let pending = pendingResize, pending.session == editorSession {
            // A left/top-edge resize also changes the frame origin, so the
            // complete adjusted frame is part of the user's geometry.
            persistPosition(for: panel, fallbackScreen: pending.screen)
            persistOverlaySize(from: panel)
        }
    }

    private func persistenceScreen(for panel: NSPanel, fallback: NSScreen?) -> NSScreen? {
        if let screen = panel.screen { return screen }
        let frame = panel.frame
        let screens = NSScreen.screens
        if let screen = screens.max(by: { intersectionArea(frame, $0.visibleFrame) < intersectionArea(frame, $1.visibleFrame) }),
           intersectionArea(frame, screen.visibleFrame) > 0 {
            return screen
        }
        return fallback ?? loadPosition().screen ?? NSScreen.main ?? screens.first
    }

    private func loadPosition() -> (screen: NSScreen?, normX: CGFloat, normY: CGFloat) {
        let normX = normalized(defaults.object(forKey: positionXKey) as? CGFloat)
        let normY = normalized(defaults.object(forKey: positionYKey) as? CGFloat)
        let desiredId = defaults.object(forKey: screenIdKey) as? UInt32
        let screen = NSScreen.screens.first { $0.displayID == desiredId } ?? NSScreen.main
        return (screen, normX, normY)
    }

    private func normalized(_ value: CGFloat?) -> CGFloat {
        guard let value, value.isFinite else { return 0.02 }
        return min(max(value, 0), 1)
    }

    private func convertNormalizedToScreenOrigin(normX: CGFloat, normY: CGFloat, size: CGSize, screen: NSScreen) -> CGPoint {
        let frame = screen.frame
        let x = frame.minX + (frame.width * normX)
        let yFromTop = frame.height * normY
        let y = frame.maxY - yFromTop - size.height
        return CGPoint(x: x, y: y)
    }

    private func convertScreenOriginToNormalized(origin: CGPoint, size: CGSize, screen: NSScreen) -> CGPoint {
        let frame = screen.frame
        let normX = (origin.x - frame.minX) / frame.width
        let yFromTop = frame.maxY - origin.y - size.height
        let normY = yFromTop / frame.height
        return CGPoint(x: max(0, min(1, normX)), y: max(0, min(1, normY)))
    }
}

// MARK: - NSWindowDelegate (persist a genuine user move or resize)
extension OverlayManager: NSWindowDelegate {
    func windowWillMove(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === self.panel else { return }
        beginUserAdjustment(for: panel, resize: false)
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === self.panel,
              !isApplyingProgrammaticFrame, !panel.inLiveResize else { return }
        guard let pending = pendingMove, pending.session == editorSession else { return }
        // AppKit posts this repeatedly for one continuous drag. Keep the move
        // tracked so the close capture and the explicit `savePosition`
        // completion after performDrag can settle the latest frame. Only a
        // post-close notification is a completion that may arrive alone.
        if !isAdjustable {
            persistPosition(for: panel, fallbackScreen: pending.screen)
        }
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === self.panel else { return }
        beginUserAdjustment(for: panel, resize: true)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === self.panel,
              !isApplyingProgrammaticFrame else { return }
        if let pending = pendingResize {
            guard pending.session == editorSession else { return }
            pendingResize = nil
            // A left/top-edge resize also changes the frame origin, so persist
            // the complete adjusted frame.
            persistPosition(for: panel, fallbackScreen: pending.screen)
            persistOverlaySize(from: panel)
        } else {
            // A resize that started while the editor still owned the panel.
            guard isAdjustable else { return }
            persistPosition(for: panel, fallbackScreen: nil)
            persistOverlaySize(from: panel)
        }
    }

    fileprivate func beginUserAdjustment(for panel: NSPanel, resize: Bool, explicit: Bool = false) {
        guard !isApplyingProgrammaticFrame else { return }
        if resize {
            // A live resize is inherently a user gesture and may start just
            // after the transient close ordered the panel out.
            guard isAdjustable || presentation == .hidden else { return }
        } else {
            // A move starts under editor ownership, or is the continuation of
            // the header drag already recorded by `beginUserMove` before the
            // close. Peeks and the passive settings preview own neither, and a
            // live resize is not a move.
            guard !panel.inLiveResize, explicit || isAdjustable || pendingMove != nil else { return }
        }
        let pending = PendingAdjustment(session: editorSession, screen: panel.screen)
        if resize {
            pendingResize = pending
        } else {
            pendingMove = pending
        }
    }

    fileprivate func persistOverlaySize(from panel: NSPanel) {
        let newSize = panel.contentLayoutRect.size
        OverlaySettingsStore.width = newSize.width
        OverlaySettingsStore.height = newSize.height
        // Re-render rootView to ensure SwiftUI frame reflects latest store values
        hostingView?.rootView = OverlayPreviewView(text: memoText, adjustable: isAdjustable)
    }
}

private extension NSScreen {
    var displayID: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
