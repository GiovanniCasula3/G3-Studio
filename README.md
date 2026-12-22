# G3 Picture Converter (macOS Apple Silicon)

A native macOS (`arm64`) SwiftUI/AppKit tool for converting images, videos, and PDF documents into **`384×192` RGB565 `.g3p` and `.g3b`** files compatible with CASIO fx-CG10 / fx-CG20 / fx-CG50 graphing calculators.

> **Disclaimer:** This is an **unofficial, independent open-source project** created for file-format interoperability. It is not affiliated with, endorsed by, or sponsored by Casio Computer Co., Ltd. No copyrighted assets, icons, or binaries from Casio software are included in this repository. Before publishing a fork or release publicly, make sure to rename the bundle identifier (`Resources/Info.plist`), replace any externally referenced icons, and avoid branding the app with third-party trademarks.

## Features

- **Native Apple Silicon (`arm64`)** — Built with Swift, SwiftUI, AppKit, AVFoundation, CoreGraphics, PDFKit, and zlib (no Rosetta, no legacy QTKit).
- **`.g3p` & `.g3b` Encoder / Decoder** — Outputs `384×192` 16-bit big-endian RGB565 (bottom-up scanlines, zlib-compressed) with `View Window` and `PGTime` BCD metadata trailers. Also opens existing `.g3p`/`.g3b` files in read-only preview mode.
- **Image Editing** — Drag & drop images (JPEG, PNG, GIF, BMP, TIFF, HEIC, WebP), fit width/height, pan, scroll-wheel zoom (around axes origin when axes are shown), 90° and arbitrary rotation (`-90°…+90°`), horizontal/vertical flip, undo/redo.
- **Video Conversion (`AVFoundation`)** — Load MP4/MOV/M4V videos, scrub with START/END extraction markers, extract 2–30 frames into a `.g3b` animation.
- **Real Calculator LCD Preview (`⌘P`)** — Simulates `fx-CG50` / `fx-CG20` bezels with exact 16-bit RGB565 quantization, optional Picture Plot UI, coordinate axes, 384×192 LCD pixel grid, slideshow playback, and live compressed file size estimate. Also includes a quick inline `RGB565 LIVE` toggle on the canvas.
- **PDF Auto-Splitter (`⇧⌘I`)** — Powered by `PDFKit`. Automatically slices tall PDF pages into readable `2:1` strips (with configurable overlap `0–25%`, automatic white margin trimming, blank slice skipping, and page ranges), manual `rows × cols` grid mode, or one image per page. Export into the editor (≤30 slices), as separate `.g3p` files, or as chunked `.g3b` packs (≤30 frames each).
- **Interactive Coordinate Axes & View Window** — Draggable origin, square aspect lock, scale presets, and exact `Xmin`/`Xmax`/`Ymin`/`Ymax`/`Xscale`/`Yscale`/`Xdot` readout.
- **Localization** — Automatically adapts to Italian and English based on macOS system language.

## Requirements

- macOS 14.0 or newer (Apple Silicon `arm64`)
- Xcode Command Line Tools (`swiftc`) or Xcode

## Build

```bash
chmod +x build.sh
./build.sh
```

The app bundle is generated inside `build/`.

> Note: `build.sh` optionally copies `.icns` assets if an existing app is found locally on your machine — those icons are **not** part of this repository and are ignored by `.gitignore`. Replace the app name, bundle identifier in `Resources/Info.plist`, and add your own original `.icns` icon before distributing binaries publicly.

You can also open `Package.swift` directly in Xcode.

## Verification Scripts

```bash
# Verify OBCD, G3P, and G3B binary format round-trip
swiftc -target arm64-apple-macosx14.0 -O -parse-as-library -lz \
  -framework CoreGraphics -framework Foundation \
  Sources/G3FormatEncoder.swift Tests/verify_g3.swift -o /tmp/verify_g3 && /tmp/verify_g3 && rm -f /tmp/verify_g3

# Verify PDF auto-splitter and RGB565 preview round-trip
swiftc -target arm64-apple-macosx14.0 -O -parse-as-library -lz \
  -framework AppKit -framework CoreGraphics -framework CoreImage -framework ImageIO -framework PDFKit -framework Foundation \
  Sources/G3FormatEncoder.swift Sources/ImageEditorModels.swift Sources/PDFSplitter.swift Tests/verify_pdf_and_preview.swift -o /tmp/verify_pdf && /tmp/verify_pdf && rm -f /tmp/verify_pdf
```

## Roadmap / Potential Improvements

- **Original App Icon & Rebrand** — Create an original vector icon and rename bundle ID/app name (`G3 Studio` / `PrizmPic`) before making the repository public.
- **Dithering Options** — Optional Floyd-Steinberg / Atkinson / ordered dithering before RGB565 quantization for smoother photo gradients on the 16-bit LCD.
- **Document Readability Presets (PDF/Notes)** — High-contrast grayscale/thresholding, sharpening, and adaptive contrast specifically tuned for formulas and small text on `384×192`.
- **Direct Calculator Export** — Auto-detect a mounted Casio USB Storage volume (e.g. `fx-CG50`) and offer one-click copy into the right folder.
- **Batch Conversion Queue** — Convert entire folders of images or multiple PDFs in one pass.
- **Per-Frame Editing** — Allow individual crop/offset/rotation adjustments per frame instead of global transforms when building a `.g3b`.
- **Universal Binary (`arm64` + `x86_64`)** — Optional build flag and GitHub Actions workflow to build, test, and publish tagged releases automatically.
- **CLI Tool Target** — Companion command-line tool (`g3conv`) for scripting image/PDF → `.g3p`/`.g3b` conversions.
- **Proper XCTest / Swift Testing Suite** — Convert standalone verification scripts into `swift test` targets.

## License

Licensed under the [MIT License](LICENSE).
