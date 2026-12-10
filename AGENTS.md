# Satto Pad

- Verify in isolation with dummy notes and disposable preferences. Use a separate app identity for native checks. Keep real notes, bookmarks, private paths and the installed app out of development and diagnostics.
- Preserve legacy settings and on-disk notes when changing storage or migration. Read [storage invariants](docs/autosave-system.md) before touching that code.
- For shortcut, preview or AppKit changes, read [overlay architecture](docs/overlay-architecture.md) and [shortcut compatibility](docs/hotkey-strategy.md).
- Use [build and tests](docs/build-and-test.md) to verify changes. Review [privacy and entitlements](docs/configuration-and-security.md) when changing access. Public release requires explicit approval through the [release procedure](docs/release.md).
