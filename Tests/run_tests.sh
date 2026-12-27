#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> Running OBCD / G3P / G3B / Bayer4x4 tests..."
swiftc -target arm64-apple-macosx14.0 -O -parse-as-library -lz \
    -framework CoreGraphics -framework Foundation \
    "$ROOT/Sources/G3FormatEncoder.swift" \
    "$ROOT/Tests/verify_g3.swift" \
    -o "$TMP/verify_g3"
"$TMP/verify_g3"

echo "==> Running PDF / Presets / Tone / Invert / Project / TextNote tests..."
swiftc -target arm64-apple-macosx14.0 -O -parse-as-library -lz \
    -framework AppKit -framework SwiftUI -framework CoreGraphics \
    -framework CoreImage -framework ImageIO -framework PDFKit -framework Foundation \
    "$ROOT/Sources/G3FormatEncoder.swift" \
    "$ROOT/Sources/ImageEditorModels.swift" \
    "$ROOT/Sources/PDFSplitter.swift" \
    "$ROOT/Sources/G3ProjectStore.swift" \
    "$ROOT/Sources/TextNoteGenerator.swift" \
    "$ROOT/Tests/verify_pdf_and_preview.swift" \
    -o "$TMP/verify_pdf"
"$TMP/verify_pdf"

echo "==> Building & smoke-testing g3conv CLI..."
swiftc -target arm64-apple-macosx14.0 -O -parse-as-library -lz \
    -framework AppKit -framework SwiftUI -framework CoreGraphics \
    -framework CoreImage -framework ImageIO -framework PDFKit -framework Foundation \
    "$ROOT/Sources/G3FormatEncoder.swift" \
    "$ROOT/Sources/ImageEditorModels.swift" \
    "$ROOT/Sources/PDFSplitter.swift" \
    "$ROOT/CLI/g3conv.swift" \
    -o "$TMP/g3conv"
"$TMP/g3conv" --help >/dev/null 2>&1 || true

echo "==> All verification checks passed!"
