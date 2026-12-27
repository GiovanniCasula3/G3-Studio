# G3 Studio

A native macOS (`arm64`) SwiftUI/AppKit tool and companion CLI (`g3conv`) for converting images, videos, PDF documents, and formula cards into **`384×192` RGB565 `.g3p` and `.g3b`** files compatible with CASIO fx-CG10 / fx-CG20 / fx-CG50 graphing calculators.

> **Disclaimer:** G3 Studio is an **independent, unofficial open-source project** created for file-format interoperability. It is not affiliated with, endorsed by, or sponsored by Casio Computer Co., Ltd. All source code and icons in this repository are original.

## Features

- **Native Apple Silicon (`arm64`)** — Built with Swift, SwiftUI, AppKit, AVFoundation, CoreGraphics, CoreImage, PDFKit, and zlib (no Rosetta, no legacy QTKit).
- **`.g3p` & `.g3b` Encoder, Decoder & Editing** — Outputs `384×192` 16-bit big-endian RGB565 (bottom-up scanlines, zlib-compressed) with `View Window` and `PGTime` BCD metadata trailers. Open existing `.g3p`/`.g3b` files in read-only preview mode or click **Edit in Deck** to modify, reorder, filter, and re-export them.
- **RGB565 Dithering** — **None** (exact truncation), **Floyd-Steinberg** (smooth gradients), **Atkinson** (crisp diagrams/text), and **Bayer 4×4** (ordered, flicker-free for `.g3b` animations and better compression).
- **Readability Presets & Manual Tone Controls** — **Original**, **Crisp Doc**, and **High-Contrast B&W**, plus **Invert colors** and fine sliders for **Contrast**, **Brightness**, **Sharpness**, and **B&W Threshold**.
- **Calculator LCD Preview (`⌘P`) with Before/After Split** — Simulates `fx-CG50` / `fx-CG20` bezels at 1×/2×/3× (plus HD comparison for PDFs), draggable **Before / After** split slider, Picture Plot UI, coordinate axes, 384×192 LCD grid, slideshow playback, and live compressed file size estimate.
- **PDF Auto-Splitter (`⇧⌘I`)** — Powered by `PDFKit`. Auto-slices tall PDF pages into readable `2:1` strips (overlap `0–25%`, auto-trim margins, skip blank slices, page ranges), manual `rows × cols` grid mode, freehand rectangular crops, or one image per page. Load into the editor (≤30 slices) or batch-export as `.g3p` files or chunked `.g3b` packs (≤30 frames each).
- **Quick Text / Formula Card Generator (`⇧⌘T`)** — Type notes or formulas with a built-in Unicode math symbol strip (`∫ ∑ √ π ∞ ≤ ≥ ≠ ≈ Δ θ λ ∂ → α β γ`), light/dark theme, font size/bold/mono controls, automatic pagination up to 30 slides, and live RGB565 preview.
- **Batch Converter (`⇧⌘B`)** — Queue entire folders of images and multiple PDFs and convert them all in one pass into `.g3p` files or chunked `.g3b` packs.
- **Portable Projects (`.g3proj`)** — Save and reopen complete editing sessions (`⌥⌘S`) with embedded PNG frames, per-frame transforms, tone sliders, axes, and View Window settings.
- **Direct USB Calculator Export (`⇧⌘E`)** — Auto-detects mounted `fx-CG` / removable USB volumes, shows an estimated size vs free-space meter, saves to root or subfolder, and optionally ejects safely.
- **Clipboard & PNG Export** — Paste screenshots directly with **`⌘V`**, copy the quantized `384×192` RGB565 preview with **`⌘C`**, or export PNG frames (`⇧⌘P`).
- **Multi-Frame Deck Studio** — Per-frame framing (zoom/pan/rotation/flip/undo-redo) across images, video frames, and PDF slices, with **Move ←/→**, **Duplicate**, **Delete**, **Add images…**, and **Apply framing to all** controls.
- **Video Conversion (`AVFoundation`)** — Load MP4/MOV/M4V videos, scrub with START/END extraction markers, and extract 2–30 frames into a `.g3b` file.
- **Companion CLI (`g3conv`)** — Scriptable command-line tool built alongside the app.
- **Localization** — Automatically adapts to Italian and English based on macOS system language.

## Requirements

- macOS 14.0 or newer (Apple Silicon `arm64`)
- Xcode Command Line Tools (`swiftc`) or Xcode

## Build

```bash
chmod +x build.sh
./build.sh
```

Outputs:
- `build/G3 Studio.app`
- `build/g3conv`

## `g3conv` CLI Usage

```bash
./build/g3conv info picture.g3p
./build/g3conv decode animation.g3b -o ./frames
./build/g3conv convert photo.jpg -o photo.g3p --dither floyd --contrast 1.15
./build/g3conv convert notes.png -o notes.g3p --preset bw --threshold 0.62 --invert
./build/g3conv pdf lecture.pdf -o ./out --mode auto --overlap 10 --pages "1-3" --format g3b --preset crisp
```

## Verification Tests

```bash
chmod +x Tests/run_tests.sh
./Tests/run_tests.sh
```

## CI & Automated Releases

- `.github/workflows/ci.yml` runs the full verification suite, builds `G3 Studio.app` + `g3conv`, and checks signatures on every push/PR to `main`.
- `.github/workflows/release.yml` builds and attaches `G3-Studio-<tag>-arm64.dmg`, `G3-Studio-<tag>-arm64.zip`, and `g3conv-<tag>-arm64` whenever you push a `v*` tag.

## License

Licensed under the [MIT License](LICENSE).
