# Hotkey Strategy

Satto Pad uses the locked KeyboardShortcuts package. The existing shortcut name remains `toggleSattoPad`; its default is **⌘⇧T**.

- Fresh settings initialize the default. A custom binding stays in the same settings key.
- Clear the recorder or choose **ショートカットを無効にする** to turn the shortcut off. The library persists this as explicitly disabled, separate from an unset first launch. The editor remains available from the menu bar.
- **既定のショートカットに戻す** restores the default. To change it, use the recorder.
- A shortcut disabled before this change was represented by an absent value. If the old app removed its key, it is indistinguishable from first launch and receives the default once; disable it again to keep it off.

KeyboardShortcuts sends key-down and key-up to the app's preview reducer rather than touching windows. A binding change or a sleep/session interruption clears a prior peek without closing the editor. Entering the editor also releases the preview claim so the shortcut recorder cannot leave a stuck peek. No new Accessibility or Input Monitoring permission is requested by this change.

The unhosted overlay test uses no registered keys. The persistence test runs four separate processes in a disposable bundle and home with rarely used test-only chords, not **⌘⇧T**:

```sh
bash scripts/test-overlay.sh
bash scripts/test-shortcut-settings.sh /path/to/KeyboardShortcuts-checkout
```

The checkout must match `Package.resolved`. These test setting transitions, not OS-wide physical key delivery. Before distributing, verify a real hold/release and click-away with dummy notes; the installed app or user shortcut should not be used as the test fixture.
