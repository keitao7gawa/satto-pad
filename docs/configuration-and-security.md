# Configuration and security

- Keep existing preference keys and encodings readable after an upgrade. If they change, verify migration with values from a previous version.
- See [autosave and migration](autosave-system.md) for bookmark access, external changes and recovery.
- The [entitlement file](../SattoPad/SattoPad.entitlements) currently leaves App Sandbox disabled. Review file access and distribution implications with any entitlement change.
- The shortcut uses KeyboardShortcuts. Shortcut verification needs no new Accessibility or Input Monitoring grants.
- MarkdownUI uses its default block and inline image loaders. Rendering an external image may contact the image host; do not promise that previewing arbitrary Markdown is network-free.
- Do not attach note text, real bookmark data, private paths, or credential-bearing image URLs to diagnostics. Test exclusively with dummy notes.
