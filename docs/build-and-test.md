# Build and Test Workflow

## Local Setup
1. Install full Xcode with a macOS SDK that supports the app's deployment target of macOS 15.5. Xcode 27.2 (27B52), macOS SDK 27.2, and Swift 6.4.2 in Swift 5 language mode are the verified local baseline. The standalone Command Line Tools are not a substitute for Xcode.
2. Clone the repository and open it in Xcode with `xed SattoPad.xcodeproj` or by double-clicking the project file.
3. Use the tracked `Package.resolved` from the project workspace. It pins KeyboardShortcuts 2.3.0, MarkdownUI 2.4.1, NetworkImage 6.0.1, and swift-cmark 0.7.0. Update the lock deliberately rather than as part of an unrelated change.

## Isolated Release Baseline

Run this from a disposable clone or worktree. The build does not launch, install, notarize, or publish the app.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -checkFirstLaunchStatus
scratch=$(mktemp -d)
xcodebuild -resolvePackageDependencies -project SattoPad.xcodeproj -scheme SattoPad \
  -clonedSourcePackagesDirPath "$scratch/packages" -onlyUsePackageVersionsFromResolvedFile
xcodebuild -project SattoPad.xcodeproj -scheme SattoPad -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$scratch/DerivedData" \
  -clonedSourcePackagesDirPath "$scratch/packages" -disableAutomaticPackageResolution \
  -skipPackageUpdates CODE_SIGNING_ALLOWED=NO build
```

For an offline repeat, skip the resolution command and use an isolated copy of the matching package checkout/cache. A Release build of `5728930` with these pins succeeded on macOS 26.6.2 on 2026-12-10. The bundle's executable contained both `arm64` and `x86_64`; the minimum system version was `15.5`. This does not verify Intel execution or distribution signing.

If Xcode fails before loading the project with a required `IDESimulatorFoundation` / `DVTDownloads` symbol, check first-launch status before debugging the app. On the baseline machine, Xcode 27.2 was installed over stale 16.4 system components. With approval to install Apple's components, `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer /usr/bin/xcodebuild -runFirstLaunch` updated them and resolved the error. It did not change the system-wide selected Xcode.

## Common Commands
- `xcodebuild -scheme SattoPad -configuration Debug build`: Compiles the app for local development. Use the `Release` configuration before distributing binaries.
- The baseline project declares XCTest targets but has no tracked test source. Do not launch hosted tests using the normal app identity against existing preferences or notes. A `build-for-testing` build checks target wiring without launching the app; behavior tests need an isolated fixture or an unhosted target.
- `xcrun xctrace record --template 'Time Profiler' --launch SattoPad.app`: Profiles CPU usage during overlay activation.

## IDE Tips
- Use the SattoPad scheme’s Run configuration to target `My Mac (Designed for)` and ensure the menu bar app launches correctly.
- Toggle the Environment Overrides panel in Xcode to simulate different Accessibility permission states during debugging.

## Continuous Integration
- Reproduce the GitHub Actions workflow locally with `xcodebuild` to avoid CI regressions.
- When adding new schemes or targets, mark them as shared so automation can discover them.

## Packaging & Distribution
- Update signing identities in `SattoPad.xcodeproj` when preparing TestFlight or direct distribution builds.
- Export notarized builds using `xcodebuild -scheme SattoPad -configuration Release archive` followed by `xcodebuild -exportArchive`. Document any required entitlements in the release notes.
- See [release.md](release.md) for the GitHub Actions DMG workflow, including the `[release]` commit-message trigger and local packaging commands.
