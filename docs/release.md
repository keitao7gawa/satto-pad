# Verification and public release

Pushing a commit (even with `[release]` in its message) and opening a pull request trigger **verification only**. The verification workflow has read-only repository permissions, runs isolated fixtures and performs an unsigned Universal build. Manual **Verify Satto Pad** runs also do not publish anything.

**Release DMG** is a separate, public action, not a validation button. Only after explicit release approval, dispatch it on `main` with the exact confirmation `PUBLISH`. It re-runs verification on the same revision before the job with write permission can build and publish. This creates a GitHub Release and tag pointing to that revision and attaches the unsigned DMG. The next version uses the latest semantic tag plus one patch (or the project version when no tag exists). This workflow does not update Homebrew.

For a local unsigned build without publication, follow [build-and-test.md](build-and-test.md). Signing, notarization and testing Gatekeeper on another machine are separate distribution work; a successful build does not prove those have been performed.
