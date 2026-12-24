#!/bin/sh
# Runs the pure tile-layout tests (no XCTest needed: works with Command Line Tools only).
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
swiftc -O \
  Sources/TilePad/Models.swift \
  Sources/TilePad/AppScanner.swift \
  Sources/TilePad/BoardMetrics.swift \
  Sources/TilePad/BoardLayout.swift \
  Tests/LayoutTests/main.swift \
  -o "$out/layout-tests"
"$out/layout-tests"
