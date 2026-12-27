import CoreGraphics
import Foundation
import PDFKit

func assertTrue(_ cond: Bool, _ msg: String) {
    if !cond {
        fputs("FAIL: \(msg)\n", stderr)
        exit(1)
    }
}

func makeSolidImage(r: UInt8, g: UInt8, b: UInt8, width: Int = 32, height: Int = 16) -> CGImage {
    var rgba = [UInt8](repeating: 255, count: width * height * 4)
    for i in stride(from: 0, to: rgba.count, by: 4) {
        rgba[i] = r; rgba[i + 1] = g; rgba[i + 2] = b; rgba[i + 3] = 255
    }
    let provider = CGDataProvider(data: Data(rgba) as CFData)!
    return CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
    )!
}

func makeSyntheticPDF(pageCount: Int, width: CGFloat = 595, height: CGFloat = 842) -> PDFDocument {
    let data = NSMutableData()
    var mediaBox = CGRect(x: 0, y: 0, width: width, height: height)
    guard let consumer = CGDataConsumer(data: data as CFMutableData),
          let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
        fatalError("Cannot create PDF context")
    }
    for p in 0..<pageCount {
        ctx.beginPDFPage(nil)
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(mediaBox)
        // Draw dark horizontal bands simulating lines of formulas with outer margins
        let bandColor: CGColor = (p % 2 == 0)
            ? CGColor(red: 0.1, green: 0.2, blue: 0.6, alpha: 1)
            : CGColor(red: 0.6, green: 0.1, blue: 0.1, alpha: 1)
        ctx.setFillColor(bandColor)
        var y: CGFloat = 60
        while y < height - 60 {
            ctx.fill(CGRect(x: 50, y: y, width: width - 100, height: 18))
            y += 70
        }
        ctx.endPDFPage()
    }
    ctx.closePDF()
    return PDFDocument(data: data as Data)!
}

func grayscalePixels(_ image: CGImage, width: Int, height: Int) -> [UInt8] {
    var pixels = [UInt8](repeating: 255, count: width * height)
    pixels.withUnsafeMutableBytes { bytes in
        let ctx = CGContext(data: bytes.baseAddress, width: width, height: height,
                            bitsPerComponent: 8, bytesPerRow: width,
                            space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    return pixels
}

@main
struct VerifyPDFAndPreview {
    static func main() throws {
        print("1. Testing parsePageRange...")
        assertTrue(PDFSplitter.parsePageRange("", pageCount: 5) == [0, 1, 2, 3, 4], "empty range")
        assertTrue(PDFSplitter.parsePageRange("1-3, 5", pageCount: 6) == [0, 1, 2, 4], "1-3, 5")
        assertTrue(PDFSplitter.parsePageRange("2, 4-10", pageCount: 5) == [1, 3, 4], "clamped range")
        assertTrue(PDFSplitter.parsePageRange("abc", pageCount: 5) == nil, "invalid range")
        print("   PASS: parsePageRange.")

        print("2. Testing synthetic A4 PDF auto-slice (2:1 readable)...")
        let pdf = makeSyntheticPDF(pageCount: 2)
        var opts = PDFSplitOptions()
        opts.splitMode = .autoSlice2to1
        opts.overlapPercent = 10
        opts.trimMargins = true
        opts.skipBlankSlices = true

        let slices = try PDFSplitter.split(document: pdf, options: opts)
        print("   Generated \(slices.count) slices from 2 A4 pages (trimmed margins + 10% overlap).")
        assertTrue(slices.count >= 4, "2 A4 pages should auto-slice into at least 4 readable 2:1 strips")
        assertTrue(slices[0].image.width == 768 && slices[0].image.height == 384, "Normalized slice is 768×384")

        print("3. Testing manual grid split (2×2 per page)...")
        opts.splitMode = .manualGrid
        opts.gridRows = 2
        opts.gridCols = 2
        opts.pageRangeText = "1"
        let gridSlices = try PDFSplitter.split(document: pdf, options: opts)
        assertTrue(gridSlices.count == 4, "1 page × (2×2) grid should produce 4 slices")

        print("   Checking explicit crops on multiple pages...")
        opts.splitMode = .manualCrop
        opts.manualCrops = [
            1: [CGRect(x: 0.2, y: 0.07, width: 0.52, height: 0.19)],
            0: [
                CGRect(x: 0.12, y: 0.4, width: 0.63, height: 0.14),
                CGRect(x: 0, y: 0, width: 0.04, height: 0.03)
            ]
        ]
        let manualSlices = try PDFSplitter.split(document: pdf, options: opts)
        assertTrue(PDFSplitter.estimateSlices(document: pdf, options: opts) == 3, "All drawn crops count")
        assertTrue(manualSlices.map(\.pageIndex) == [0, 0, 1], "Crops span the pages selected by drawing")
        assertTrue(manualSlices.map(\.sliceIndex) == [0, 1, 0], "Crops retain drawing order within each page")
        let manualImages = manualSlices.map { grayscalePixels($0.image, width: 96, height: 48) }
        assertTrue(manualImages[0].contains { $0 < 200 } && manualImages[1].allSatisfy { $0 == 255 },
                   "Manual crops preserve both the chosen content and an explicitly selected blank area")

        print("   Checking that the HD preview matches each export crop...")
        for slice in slices + gridSlices + manualSlices {
            let hd = PDFSplitter.renderPreview(of: slice, in: pdf, pixelScale: PDFSlicePreviewRenderer.pixelScale)!
            assertTrue(hd.width == 2304 && hd.height == 1152, "PDF preview is 2304×1152")
            let reference = grayscalePixels(slice.image, width: 96, height: 48)
            let preview = grayscalePixels(hd, width: 96, height: 48)
            let error = zip(reference, preview).map { abs(Int($0) - Int($1)) }.reduce(0, +)
            assertTrue(Double(error) / Double(reference.count) < 5, "PDF preview preserves crop and orientation")
        }
        assertTrue(CasioImageRenderer.previewPixelScale(width: 1470, displayScale: 2) == 8,
                   "Canvas rendering follows the backing resolution")
        assertTrue(CasioImageRenderer.previewPixelScale(width: 384, displayScale: 1) == 1,
                   "Standard-resolution canvas avoids rendering extra pixels")

        print("4. Testing RGB565 preview round-trip quantization & dithering...")
        let rendered = CasioImageRenderer.render(image: slices[0].image, transform: .identity, pixelScale: 1)!
        for dither in RGB565DitherMode.allCases {
            let preview = G3FormatEncoder.makeRGB565PreviewImage(from: rendered, ditherMode: dither)!
            assertTrue(preview.width == 384 && preview.height == 192, "Preview image 384×192 for \(dither)")
            let g3p = try G3FormatEncoder.encodeG3P(image: rendered, ditherMode: dither)
            let decoded = try G3FormatDecoder.decode(data: g3p).frames[0]
            assertTrue(preview.dataProvider?.data == decoded.dataProvider?.data,
                       "G3P decoded pixels match the LCD preview for \(dither)")
        }

        print("5. Testing readability presets (Crisp Doc, High-Contrast B&W & Invert)...")
        for preset in ImageEnhancementMode.allCases {
            var xf = ImageTransformState.identity
            xf.enhancement = preset
            let enhanced = CasioImageRenderer.render(image: slices[0].image, transform: xf, pixelScale: 1)!
            assertTrue(enhanced.width == 384 && enhanced.height == 192, "Enhanced render 384×192 for \(preset)")
            let encoded = try G3FormatEncoder.encodeG3P(image: enhanced, ditherMode: .atkinson)
            let dec = try G3FormatDecoder.decode(data: encoded)
            assertTrue(dec.frames.count == 1 && dec.width == 384 && dec.height == 192,
                       "Round-trip preset \(preset) + Atkinson stays at calculator resolution")
        }
        var invXf = ImageTransformState.identity
        invXf.invertColors = true
        let whiteBox = makeSolidImage(r: 255, g: 255, b: 255)
        let inverted = CasioImageRenderer.render(image: whiteBox, transform: invXf, pixelScale: 1)!
        var invPx = [UInt8](repeating: 0, count: 4)
        let invCtx = CGContext(
            data: &invPx, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        invCtx.draw(inverted, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        assertTrue(invPx[0] < 10 && invPx[1] < 10 && invPx[2] < 10, "Inverted white should become black")
        print("   PASS: Readability presets & invertColors verified.")

        // Verify encoding those slices into a real .g3b file works seamlessly
        var renderedFrames: [CGImage] = []
        for s in slices {
            if let r = CasioImageRenderer.render(image: s.image, transform: .identity, pixelScale: 1) {
                renderedFrames.append(r)
            }
        }
        let g3b = try G3FormatEncoder.encodeG3B(images: renderedFrames, startTime: 0, stepTime: 1)
        let decoded = try G3FormatDecoder.decode(data: g3b)
        assertTrue(decoded.frames.count == renderedFrames.count, "Decoded PDF G3B frame count matches")
        print("   PASS: PDF slices -> G3B (\(g3b.count) bytes, \(decoded.frames.count) frames) verified.")
        print("ALL PDF & CALCULATOR PREVIEW TESTS PASSED.")
    }
}
