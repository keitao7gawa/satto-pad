# Overlay Architecture

## Presentation ownership

The macOS app delegate sends events to `OverlayInteraction`. Only the output of that reducer drives the reusable AppKit preview panel.

| Mode | Entry | Exit |
| --- | --- | --- |
| Hidden | Launch, release outside the editor, close the editor, or open its About sheet | Hold the shortcut or open the editor |
| Peek | Key down outside the editor | Key up, shortcut change, session interruption, or editor opening |
| Adjusting | Editor popover opens; About dismisses back to the editor | Editor closes or presents About |

The peek is read-only and click-through. Adjusting allows header dragging, scrolling, and resizing. Opening the editor takes ownership from an earlier hold; key events while editing never hide its preview or create a pending peek. After closing the editor, a fresh hold starts a new peek. The AppKit popover delegate handles both explicit and click-away closes and flushes the current memo through the storage layer. Escape in About closes only About; the enclosing editor stays open. There is no global escape monitor or scan of application windows.

Moving between Spaces, apps, or displays does not select a different memo. The renderer follows the editor store's loaded, loading, or unavailable state. The panel joins Spaces; that property is not an identifier for a Space and is not involved in memo selection.

## Position and rendering

- Position uses the saved display preference and normalized frame coordinates. Clamp to the screen's current usable `visibleFrame`; when the preferred display is unavailable, use an available one and retain the stored preference. Automatic repositioning does not persist position or size.
- On a display configuration change, an already-visible panel stays on the screen with the largest visible intersection, when possible. If it is stranded outside all screens, it is placed on a surviving screen. A hidden preview stays hidden.
- MarkdownUI renders the note with the app theme. Preview-only `<!--@hide-->` and `<!--@show-->` markers do not change the editable note.

## Verification

Run `bash scripts/test-overlay.sh` from the checkout. It walks the state and geometry with no macOS window, real settings, or note access. Physical long-press behavior, actual monitor unplugging, and focus should also be checked in a disposable app identity with dummy data before distribution.
