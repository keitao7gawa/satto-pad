# Build and Test Workflow

## Local Setup
1. Install full Xcode with a macOS SDK that supports the app's deployment target of macOS 15.5. Xcode 27.2 (27B52), macOS SDK 27.2, and Swift 6.4.2 in Swift 5 language mode are the verified local baseline. The standalone Command Line Tools are not a substitute for Xcode.
2. Clone the repository and open it in Xcode with `xed SattoPad.xcodeproj` or by double-clicking the project file.
3. Use the tracked `Package.resolved` from the project workspace. Make dependency updates a deliberate, separately reviewed change.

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

For an offline repeat, skip the resolution command and use an isolated copy of the matching package checkout/cache. See the [candidate verification record](verification-2026-12-10.md) for the toolchain and architecture evidence.

If Xcode fails before loading the project with a required `IDESimulatorFoundation` / `DVTDownloads` symbol, check first-launch status before debugging the app. On the baseline machine, Xcode 27.2 was installed over stale 16.4 system components. With approval to install Apple's components, `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer /usr/bin/xcodebuild -runFirstLaunch` updated them and resolved the error. It did not change the system-wide selected Xcode.

## Regression checks

Run without launching the installed app or touching user notes:

```sh
ruby tests/WorkflowSafety.rb
bash scripts/test-storage.sh
bash scripts/test-editor.sh
bash scripts/test-catalog.sh
bash scripts/test-overlay.sh
bash scripts/test-shortcut-settings.sh "$scratch/packages/checkouts/KeyboardShortcuts"
```

Run the shortcut fixture against the clean, locked KeyboardShortcuts checkout resolved above.

[Verify Satto Pad](../.github/workflows/verify.yml) is the CI entry point.

## Native checks

Use a disposable app identity, test chord and dummy notes. Before distribution, check physical hold and release, click-away and Escape focus, position and size after relaunch, actual display disconnect, Markdown rendering in light and dark appearances, file selection and access loss, and edit-to-Quit save behavior. Run on the minimum supported macOS and Intel when claiming coverage there.

Keep changes reviewable. Use the existing commit prefixes, record checks and gaps in the PR, include captures for visual changes, and call out settings migrations or entitlement changes.
