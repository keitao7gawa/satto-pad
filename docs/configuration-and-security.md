# Configuration and security

- Notes are UTF-8 Markdown; the built-in path is `~/Documents/SattoPad/SattoPad.md`. File references and explicit selection are local preferences. See [autosave and migration](autosave-system.md) for security-scoped access, external changes and recovery.
- The current entitlement file does not enable App Sandbox. A successful unsigned Universal build is not proof of signing, sandboxing, or notarization.
- The configured shortcut uses the required KeyboardShortcuts package, not an app-owned global event monitor. Do not request Accessibility or Input Monitoring simply to test the shortcut. Use a disposable app identity and test chord for native validation.
- MarkdownUI uses its default block and inline image loaders. Rendering an external image may contact the image host; do not promise that previewing arbitrary Markdown is network-free.
- Do not attach note text, real bookmark data, private paths, or credential-bearing image URLs to diagnostics. Test exclusively with dummy notes.
