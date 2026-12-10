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
    private var dragStartOrigin: CGPoint?
    private override init() {}

    func update(text: String) {
        memoText = text
        hostingView?.rootView = OverlayPreviewView(text: text, adjustable: isAdjustable)
    }

    func apply(_ next: OverlayPresentation) {
        guard next != presentation else { return }
        presentation = next
        if next == .hidden {
            dragStartOrigin = nil
            panel?.orderOut(nil)
            return
        }

        if let panel {
            if let hosting = panel.contentView as? DraggableHostingView<OverlayPreviewView> {
                configureAdjustableBehavior(panel, hosting: hosting)
                hosting.rootView = OverlayPreviewView(text: memoText, adjustable: isAdjustable)
            }
            if !panel.isVisible {
                positionPanelInitial(panel)
                panel.orderFrontRegardless()
            }
        } else {
            let panel = createOverlayPanel()
            let hosting = createHostingView()
            configurePanel(panel, with: hosting)
            positionPanelInitial(panel)
            self.panel = panel
            self.hostingView = hosting
            panel.orderFrontRegardless()
        }
    }

    // MARK: - Dragging
    func beginDrag() {
        dragStartOrigin = panel?.frame.origin
    }

    func drag(to translation: CGSize) {
        guard let start = dragStartOrigin, let panel else { return }
        let newOrigin = CGPoint(x: start.x + translation.width, y: start.y - translation.height)
        // Use non-animating immediate frame set to avoid jitter
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.allowsImplicitAnimation = false
        panel.setFrameOrigin(newOrigin)
        NSAnimationContext.endGrouping()
    }

    func endDrag(translation: CGSize) {
        guard let start = dragStartOrigin, let panel else { dragStartOrigin = nil; return }
        let finalOrigin = CGPoint(x: start.x + translation.width, y: start.y - translation.height)
        panel.setFrameOrigin(finalOrigin)
        savePosition(for: panel)
        dragStartOrigin = nil
    }

    // MARK: - Window Creation and Configuration
    
    private func createOverlayPanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: OverlaySettingsStore.width, height: OverlaySettingsStore.height),
            styleMask: [.titled, .fullSizeContentView, .resizable],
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
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        panel.minSize = NSSize(width: 200, height: 120)
        
        // Hide standard window buttons
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        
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
            panel.setFrame(OverlayPlacement.clamp(frame, to: screen.visibleFrame), display: false)
        } else {
            positionPanelInitial(panel)
        }
    }

    private func intersectionArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }

    func savePosition(for panel: NSPanel) {
        guard panel === self.panel, isAdjustable, let screen = panel.screen else { return }
        let origin = panel.frame.origin
        let normalized = convertScreenOriginToNormalized(origin: origin, size: panel.frame.size, screen: screen)
        defaults.set(normalized.x, forKey: positionXKey)
        defaults.set(normalized.y, forKey: positionYKey)
        defaults.set(screen.displayID, forKey: screenIdKey)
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

// MARK: - NSWindowDelegate (persist overlay size when user resizes the panel)
extension OverlayManager: NSWindowDelegate {
    func windowDidEndLiveResize(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === self.panel, isAdjustable else { return }
        persistOverlaySize(from: panel)
    }

    private func persistOverlaySize(from panel: NSPanel) {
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
