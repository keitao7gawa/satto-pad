#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

package=$(cd "${1:?usage: bash scripts/test-shortcut-settings.sh PATH_TO_KEYBOARDSHORTCUTS_CHECKOUT}" && pwd -P)
expected=$(plutil -extract pins.0.state.revision raw -o - SattoPad.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved)
[[ "$(git -C "$package" rev-parse HEAD)" == "$expected" && -z "$(git -C "$package" status --porcelain)" ]] || {
  echo "KeyboardShortcuts checkout must be clean and match Package.resolved" >&2
  exit 1
}

scratch=$(mktemp -d "${TMPDIR:-/tmp}/sattopad-shortcuts.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/Sources/ShortcutCheck" "$scratch/home"
ln -s "$package" "$scratch/KeyboardShortcuts"
cp SattoPad/KeyboardShortcutsSupport.swift tests/ShortcutSettingsRegression.swift "$scratch/Sources/ShortcutCheck/"
cat > "$scratch/Package.swift" <<'SWIFT'
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SattoShortcutFixture",
    platforms: [.macOS("15.5")],
    dependencies: [.package(path: "KeyboardShortcuts")],
    targets: [
        .executableTarget(name: "ShortcutCheck", dependencies: [
            .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts")
        ])
    ]
)
SWIFT

xcrun swift build --package-path "$scratch"
product=$(xcrun swift build --package-path "$scratch" --show-bin-path)
app="$scratch/ShortcutCheck.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp "$product/ShortcutCheck" "$app/MacOS/"
for resources in "$product"/*.bundle; do
  [[ ! -e "$resources" ]] || cp -R "$resources" "$app/Resources/"
done
id="test.sattopad.shortcuts.$(uuidgen | tr '[:upper:]' '[:lower:]')"
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleExecutable</key><string>ShortcutCheck</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST

for state in fresh cleared rebound restored; do
  env HOME="$scratch/home" CFFIXED_USER_HOME="$scratch/home" SATTO_SHORTCUT_TEST_HOME="$scratch/home" \
    "$app/MacOS/ShortcutCheck" "$state"
done
