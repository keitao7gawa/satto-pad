//
//  DraggableHostingView.swift
//  SattoPad
//
//  An NSHostingView that starts a native window drag from the visible header
//  when `isDraggable` is true. Content scrolling and window resizing are left
//  to AppKit and SwiftUI.
//

import AppKit
import SwiftUI

final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    var isDraggable: Bool = false

    private var draggableHeaderHeight: CGFloat { OverlayPreviewLayout.dragHeaderHeight }

    // Dragging is started explicitly from mouseDown so it also works on the
    // first press in an inactive panel.
    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        guard isDraggable, let event = event else {
            return super.acceptsFirstMouse(for: event)
        }
        return isPointInDraggableRegion(pointInView(for: event))
    }

    // hitTest(_:) receives a point in the superview's coordinate system.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isDraggable else { return super.hitTest(point) }
        let localPoint: NSPoint
        if let superview = superview {
            localPoint = convert(point, from: superview)
        } else {
            localPoint = point
        }
        return isPointInDraggableRegion(localPoint) ? self : super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        guard isDraggable else { return super.mouseDown(with: event) }
        guard isPointInDraggableRegion(pointInView(for: event)) else {
            return super.mouseDown(with: event)
        }

        if let panel = window as? NSPanel {
            // Record the adjustment before AppKit starts the drag: a transient
            // click-away can close the editor while the drag is still running.
            OverlayManager.shared.beginUserMove(for: panel)
            panel.performDrag(with: event)
            OverlayManager.shared.savePosition(for: panel)
        } else {
            window?.performDrag(with: event)
        }
    }

    private func pointInView(for event: NSEvent) -> NSPoint {
        convert(event.locationInWindow, from: nil)
    }

    private func isPointInDraggableRegion(_ point: NSPoint) -> Bool {
        draggableHeaderRect.contains(point)
    }

    // NSHostingView can be flipped, so derive the top edge rather than
    // assuming that the header lives at maxY.
    private var draggableHeaderRect: NSRect {
        let height = min(draggableHeaderHeight, bounds.height)
        if isFlipped {
            return NSRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: height)
        }
        return NSRect(x: bounds.minX, y: bounds.maxY - height, width: bounds.width, height: height)
    }
}
