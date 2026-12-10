#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/sattopad-storage.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos15.5" \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  SattoPad/MemoAssignmentStore.swift SattoPad/MarkdownStore.swift \
  tests/StorageRegression.swift -o "$scratch/storage-regression"
"$scratch/storage-regression" "$scratch"
