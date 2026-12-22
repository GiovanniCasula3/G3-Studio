#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$ROOT/build/CASIO Picture Conversion Engine.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"

ORIG_RES="/Applications/CASIO/CASIO Picture Conversion Engine.app/Contents/Resources"
for icns in pg_convert.icns pg_file_single.icns pg_file_multi.icns; do
    if [[ -f "$ORIG_RES/$icns" ]]; then
        cp "$ORIG_RES/$icns" "$RESOURCES/$icns"
    fi
done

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
    "$ROOT/Sources/CasioPCEApp.swift" \
    -o "$MACOS/CASIO Picture Conversion Engine"

# Ad-hoc sign so macOS Silicon runs cleanly without Gatekeeper complaint
codesign --force --deep --sign - "$APP_DIR"

echo "Built: $APP_DIR"
file "$MACOS/CASIO Picture Conversion Engine"
