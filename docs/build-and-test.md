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

## Regression checks

Run without launching the installed app or touching user notes:

```sh
ruby tests/WorkflowSafety.rb
bash scripts/test-storage.sh
bash scripts/test-catalog.sh
bash scripts/test-overlay.sh
bash scripts/test-shortcut-settings.sh "$scratch/packages/checkouts/KeyboardShortcuts"
```

Use the clean checkout of the locked KeyboardShortcuts revision. These fixtures cover data and state transitions but are not evidence of physical keyboard delivery or Intel runtime behavior.

The read-only [verification workflow](../.github/workflows/verify.yml) performs these checks and verifies the unsigned Universal Release binary. [Publishing](release.md) is separate and always manual.
