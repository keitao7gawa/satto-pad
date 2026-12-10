# Verification and public release

For an unsigned build and checks, use [build and test](build-and-test.md) or **Verify Satto Pad** in GitHub Actions.

After explicit release approval, dispatch **Release DMG** on `main` with the confirmation `PUBLISH`. The [workflow](../.github/workflows/release.yml) creates a public GitHub Release and tag and attaches the unsigned DMG. Homebrew publication is a separate action.

Plan signing and notarization before distribution. Check Gatekeeper on a separate machine.
