#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$ROOT/build/G3 Studio.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR" "$ROOT/build/CASIO Picture Conversion Engine.app" "$ROOT/build/g3conv"
mkdir -p "$MACOS" "$RESOURCES"

cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"

# Bundle the versioned app and Finder icons.
cp "$ROOT/Resources/"{G3Studio,g3p_doc,g3b_doc}.icns "$RESOURCES/"

printf 'APPL????' > "$CONTENTS/PkgInfo"

echo "Compiling native arm64 G3 Studio.app..."
swiftc \
    -target arm64-apple-macosx14.0 \
    -O \
    -parse-as-library \
    -lz \
    -framework AppKit \
    -framework SwiftUI \
    -framework AVFoundation \
    -framework AVKit \
    -framework CoreGraphics \
    -framework CoreImage \
    -framework ImageIO \
    -framework PDFKit \
    -framework UniformTypeIdentifiers \
    "$ROOT/Sources/G3FormatEncoder.swift" \
    "$ROOT/Sources/ImageEditorModels.swift" \
    "$ROOT/Sources/PDFSplitter.swift" \
    "$ROOT/Sources/G3ProjectStore.swift" \
    "$ROOT/Sources/TextNoteGenerator.swift" \
    "$ROOT/Sources/TextNoteGeneratorSheet.swift" \
    "$ROOT/Sources/CalculatorUSBManager.swift" \
    "$ROOT/Sources/BatchConverterSheet.swift" \
    "$ROOT/Sources/EditorViewModel.swift" \
    "$ROOT/Sources/CalculatorPreviewView.swift" \
    "$ROOT/Sources/PDFImportSheet.swift" \
    "$ROOT/Sources/MainContentView.swift" \
    "$ROOT/Sources/G3StudioApp.swift" \
    -o "$MACOS/G3 Studio"

echo "Compiling native arm64 g3conv CLI..."
swiftc \
    -target arm64-apple-macosx14.0 \
    -O \
    -parse-as-library \
    -lz \
    -framework AppKit \
    -framework SwiftUI \
    -framework CoreGraphics \
    -framework CoreImage \
    -framework ImageIO \
    -framework PDFKit \
    -framework Foundation \
    "$ROOT/Sources/G3FormatEncoder.swift" \
    "$ROOT/Sources/ImageEditorModels.swift" \
    "$ROOT/Sources/PDFSplitter.swift" \
    "$ROOT/CLI/g3conv.swift" \
    -o "$ROOT/build/g3conv"

codesign --force --deep --sign - "$APP_DIR"
codesign --force --sign - "$ROOT/build/g3conv"

echo "Built: $APP_DIR"
echo "Built: $ROOT/build/g3conv"
file "$MACOS/G3 Studio" "$ROOT/build/g3conv"
