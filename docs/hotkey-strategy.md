# Hotkey Strategy

Use KeyboardShortcuts for registration, recording, and persistence so the recorder and runtime share one binding. Keep the persisted shortcut name `toggleSattoPad` so existing bindings survive upgrades.

- Fresh settings initialize the default. A custom binding stays in the same settings key.
- Clear the recorder or choose **ショートカットを無効にする** to turn the shortcut off. The library persists this as explicitly disabled, separate from an unset first launch. The editor remains available from the menu bar.
- A shortcut disabled before this change was represented by an absent value. If the old app removed its key, it is indistinguishable from first launch and receives the default once; disable it again to keep it off.

See [overlay ownership](overlay-architecture.md) for the handoff from the shortcut to the editor.

The [shortcut regression](../scripts/test-shortcut-settings.sh) checks persisted settings across processes. See [native checks](build-and-test.md#native-checks) for physical key delivery.
