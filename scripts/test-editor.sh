#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/sattopad-editor.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos15.5" \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  SattoPad/MemoCatalog.swift SattoPad/MarkdownStore.swift SattoPad/MemoEditor.swift \
  SattoPad/OverlayHeaderView.swift SattoPad/AboutView.swift \
  tests/HeaderRegression.swift tests/EditorRegression.swift -o "$scratch/editor-regression"
"$scratch/editor-regression" "$scratch"
