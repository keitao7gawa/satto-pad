# Overlay Architecture

## Presentation ownership

The macOS app delegate sends events to `OverlayInteraction`. Only the output of that reducer drives the reusable AppKit preview panel.

The peek is read-only and click-through. Adjusting allows header dragging, scrolling, and resizing. Opening the editor takes ownership from an earlier hold; key events while editing never hide its preview or create a pending peek. After closing the editor, a fresh hold starts a new peek. The AppKit popover delegate handles both explicit and click-away closes and flushes the current memo through the storage layer. Keep Escape scoped to the active window so dismissing About preserves the editor.

Moving between Spaces, apps, or displays does not select a different memo. The renderer follows the editor store's loaded, loading, or unavailable state. The panel joins Spaces; that property is not an identifier for a Space and is not involved in memo selection.

## Position and rendering

- Position uses the saved display preference and normalized frame coordinates. Clamp to the screen's current usable `visibleFrame`; when the preferred display is unavailable, use an available one and retain the stored preference. Automatic repositioning does not persist position or size.
- On a display configuration change, an already-visible panel stays on the screen with the largest visible intersection, when possible. If it is stranded outside all screens, it is placed on a surviving screen. A hidden preview stays hidden.
- `OverlayPreviewView` preprocesses preview text so single-line breaks render, mixed bullet and task lists stay distinct, and hidden sections stay out of the preview. Keep that transformation out of storage. `OverlayTypography` sets the MarkdownUI theme.

See [verification](build-and-test.md) for state, geometry and native checks.
