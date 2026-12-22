#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$ROOT/build/G3 Studio.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR" "$ROOT/build/CASIO Picture Conversion Engine.app"
mkdir -p "$MACOS" "$RESOURCES"

cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"

# Regenerate original icons if missing
if [[ ! -f "$RESOURCES/G3Studio.icns" ]]; then
    if [[ ! -f "$ROOT/Resources/G3Studio.icns" || ! -f "$ROOT/Resources/g3p_doc.icns" || ! -f "$ROOT/Resources/g3b_doc.icns" ]]; then
        echo "Generating original G3 Studio icons..."
        swiftc -target arm64-apple-macosx14.0 -O \
            -framework AppKit -framework CoreGraphics -framework ImageIO -framework Foundation \
            "$ROOT/Scripts/generate_icons.swift" -o "$ROOT/build/gen_icons"
        "$ROOT/build/gen_icons" "$ROOT/Resources"
        rm -f "$ROOT/build/gen_icons" "$ROOT/Resources/G3Studio_preview.png"
    fi
    cp "$ROOT/Resources/G3Studio.icns" "$RESOURCES/G3Studio.icns"
    cp "$ROOT/Resources/g3p_doc.icns" "$RESOURCES/g3p_doc.icns"
    cp "$ROOT/Resources/g3b_doc.icns" "$RESOURCES/g3b_doc.icns"
fi

printf 'APPL????' > "$CONTENTS/PkgInfo"

echo "Compiling native arm64 binary..."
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
    "$ROOT/Sources/EditorViewModel.swift" \
    "$ROOT/Sources/CalculatorPreviewView.swift" \
    "$ROOT/Sources/PDFImportSheet.swift" \
    "$ROOT/Sources/MainContentView.swift" \
    "$ROOT/Sources/G3StudioApp.swift" \
    -o "$MACOS/G3 Studio"

codesign --force --deep --sign - "$APP_DIR"

echo "Built: $APP_DIR"
file "$MACOS/G3 Studio"
