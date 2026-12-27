# G3 Studio

A native macOS (`arm64`) SwiftUI/AppKit tool for converting images, videos, and PDF documents into **`384×192` RGB565 `.g3p` and `.g3b`** files compatible with CASIO fx-CG10 / fx-CG20 / fx-CG50 graphing calculators.

> **Disclaimer:** G3 Studio is an **independent, unofficial open-source project** created for file-format interoperability. It is not affiliated with, endorsed by, or sponsored by Casio Computer Co., Ltd. All source code and icons in this repository are original.

## Features

- **Native Apple Silicon (`arm64`)** — Built with Swift, SwiftUI, AppKit, AVFoundation, CoreGraphics, CoreImage, PDFKit, and zlib (no Rosetta, no legacy QTKit).
- **`.g3p` & `.g3b` Encoder / Decoder** — Outputs `384×192` 16-bit big-endian RGB565 (bottom-up scanlines, zlib-compressed) with `View Window` and `PGTime` BCD metadata trailers. Also opens existing `.g3p`/`.g3b` files in read-only preview mode.
- **RGB565 Dithering & Color Invert** — Choose between **None** (exact truncation), **Floyd-Steinberg** (smooth photo gradients), and **Atkinson** (crisp diagrams and text), plus a one-click **Invert colors** toggle for dark-mode formulas and slides.
- **Document & Formula Readability Presets** — Built-in **Original**, **Crisp Doc** (high-contrast grayscale + sharpening), and **High-Contrast B&W** (adaptive threshold) presets tuned for `384×192` LCD readability.
- **Direct USB Calculator Export (`⇧⌘E`)** — Automatically detects mounted `fx-CG` / removable USB volumes, saves `.g3p`/`.g3b` directly to the calculator (root or subfolder), and offers optional safe eject.
- **Clipboard & PNG Export** — Paste screenshots directly with **`⌘V`**, copy the quantized `384×192` RGB565 preview with **`⌘C`**, or export single/multi-frame PNG sequences (`⇧⌘P`).
- **Multi-Frame Deck Studio** — Per-frame framing (zoom/pan/rotation/flip/undo-redo) across images, video frames, and PDF slices, with **Move ←/→**, **Duplicate**, **Delete**, **Add images…**, and **Apply framing to all** controls (plus thumbnail context menus).
- **Calculator LCD Preview (`⌘P`)** — Opens at 1× with one screen pixel per exported pixel, with an HD comparison for PDFs. Simulates `fx-CG50` / `fx-CG20` bezels with exact 16-bit RGB565 quantization, live preset/dithering switching, optional Picture Plot UI, coordinate axes, 384×192 LCD pixel grid, slideshow playback, and real-time compressed file size estimate. Includes an inline `RGB565 LIVE` toggle directly on the canvas.
- **PDF Auto-Splitter (`⇧⌘I`)** — Powered by `PDFKit`. Automatically slices tall PDF pages into readable `2:1` strips (configurable overlap `0–25%`, automatic white margin trimming, blank slice skipping, page ranges), manual `rows × cols` grid mode, freehand rectangular crops, or one image per page. Draw crops on each page in **Manual crops**, then **Load Slices** to review them in the calculator preview. Each PDF frame keeps its own framing, adjustable in the editor or in the calculator preview. Load into the editor (≤30 slices) or batch-export as separate `.g3p` files or chunked `.g3b` packs (≤30 frames each).
- **Video Conversion (`AVFoundation`)** — Load MP4/MOV/M4V videos, scrub with START/END extraction markers, and extract 2–30 frames into a `.g3b` file.
- **Image Editing & Interactive Axes** — Fit width/height, pan, scroll-wheel zoom (around axes origin when visible), 90° and custom angle rotation (`-90°…+90°`), flip H/V, undo/redo, draggable coordinate axes, and View Window inspector.
- **G3 Studio v3 Icons** — `G3Studio.icns` is the app icon. `Scripts/generate_icons.swift` uses it to generate the `.g3p` and `.g3b` Finder icons.
- **Localization** — Automatically adapts to Italian and English based on macOS system language.

## Requirements

- macOS 14.0 or newer (Apple Silicon `arm64`)
- Xcode Command Line Tools (`swiftc`) or Xcode

## Build

```bash
chmod +x build.sh
./build.sh
```

The native app bundle is generated at `build/G3 Studio.app`.

You can also open `Package.swift` directly in Xcode.

## Verification Scripts

```bash
# Verify OBCD, G3P, G3B binary format, and dithering round-trip
swiftc -target arm64-apple-macosx14.0 -O -parse-as-library -lz \
  -framework CoreGraphics -framework Foundation \
  Sources/G3FormatEncoder.swift Tests/verify_g3.swift -o /tmp/verify_g3 && /tmp/verify_g3 && rm -f /tmp/verify_g3

# Verify PDF auto-splitter, readability presets, and RGB565 preview round-trip
swiftc -target arm64-apple-macosx14.0 -O -parse-as-library -lz \
  -framework AppKit -framework CoreGraphics -framework CoreImage -framework ImageIO -framework PDFKit -framework Foundation \
  Sources/G3FormatEncoder.swift Sources/ImageEditorModels.swift Sources/PDFSplitter.swift Tests/verify_pdf_and_preview.swift -o /tmp/verify_pdf && /tmp/verify_pdf && rm -f /tmp/verify_pdf
```

## Roadmap

- Batch conversion queue for folders and multiple PDFs
- Companion CLI (`g3conv`)
- Migrate verification scripts to `swift test`

## License

Licensed under the [MIT License](LICENSE).
