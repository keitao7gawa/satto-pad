#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/sattopad-catalog.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
for suite in CatalogLaunchRegression CatalogRegression; do
  target="$scratch/$suite-$RANDOM"
  mkdir "$target.fixtures"
  xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos15.5" \
    -sdk "$(xcrun --sdk macosx --show-sdk-path)" SattoPad/{MemoCatalog,MarkdownStore}.swift \
    "tests/$suite.swift" -o "$target"
  "$target" "$target.fixtures"
done
