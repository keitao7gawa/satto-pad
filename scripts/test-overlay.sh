#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/sattopad-overlay.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos15.5" \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  SattoPad/OverlayInteraction.swift tests/OverlayRegression.swift -o "$scratch/overlay-regression"
"$scratch/overlay-regression"
