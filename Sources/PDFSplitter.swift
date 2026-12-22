import CoreGraphics
import Foundation
import PDFKit

public enum PDFSplitMode: String, CaseIterable, Identifiable, Sendable {
    case autoSlice2to1
    case onePerPage
    case manualGrid

    public var id: String { rawValue }
}

public enum PDFExportTarget: String, CaseIterable, Identifiable, Sendable {
    case loadIntoEditor
    case exportSeparateG3P
    case exportChunkedG3B

    public var id: String { rawValue }
}

public struct PDFSplitOptions: Equatable, Sendable {
    public var splitMode: PDFSplitMode = .autoSlice2to1
    public var overlapPercent: Double = 8.0      // 0...25% overlap between consecutive slices
    public var trimMargins: Bool = true
    public var skipBlankSlices: Bool = true
    public var gridRows: Int = 2
    public var gridCols: Int = 1
    public var pageRangeText: String = ""        // empty = all pages
    public var exportTarget: PDFExportTarget = .loadIntoEditor
    public var enhancement: ImageEnhancementMode = .crispDocument
    public var dither: RGB565DitherMode = .none
    public var renderScale: Double = 2.0         // 2x of 384px base width = 768px crisp sampling

    public init() {}
}

public struct PDFRenderedSlice: @unchecked Sendable {
    public let pageIndex: Int   // 0-based
    public let sliceIndex: Int  // 0-based within page
    public let totalSlicesOnPage: Int
    public let image: CGImage
}

public enum PDFSplitterError: LocalizedError {
    case cannotOpenPDF
    case emptyPDF
    case invalidPageRange
    case noSlicesGenerated

    public var errorDescription: String? {
        switch self {
        case .cannotOpenPDF:
            return L10n.t("Cannot open the PDF file.", "Impossibile aprire il file PDF.")
        case .emptyPDF:
            return L10n.t("The PDF contains no pages.", "Il PDF non contiene pagine.")
        case .invalidPageRange:
            return L10n.t("Invalid page range (e.g. 1-3, 5).", "Intervallo pagine non valido (es. 1-3, 5).")
        case .noSlicesGenerated:
            return L10n.t("No non-blank images were generated from the PDF.", "Nessuna immagine valida generata dal PDF.")
        }
    }
}

public enum PDFSplitter {
    /// Parses a 1-based page range expression such as `"1-3, 5, 8-10"`.
    /// An empty or whitespace-only string returns all pages `0..<pageCount`.
    public static func parsePageRange(_ text: String, pageCount: Int) -> [Int]? {
        guard pageCount > 0 else { return [] }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return Array(0..<pageCount)
        }

        var result = Set<Int>()
        let parts = trimmed.split(separator: ",")
        for rawPart in parts {
            let part = rawPart.trimmingCharacters(in: .whitespaces)
            guard !part.isEmpty else { continue }
            if part.contains("-") {
                let bounds = part.split(separator: "-", omittingEmptySubsequences: false)
                guard bounds.count == 2,
                      let start = Int(bounds[0].trimmingCharacters(in: .whitespaces)),
                      let end = Int(bounds[1].trimmingCharacters(in: .whitespaces)),
                      start >= 1, end >= start else {
                    return nil
                }
                let clampedEnd = min(end, pageCount)
                if start <= pageCount {
                    for p in start...clampedEnd {
                        result.insert(p - 1)
                    }
                }
            } else {
                guard let single = Int(part), single >= 1 else {
                    return nil
                }
                if single <= pageCount {
                    result.insert(single - 1)
                }
            }
        }
        return result.isEmpty ? nil : result.sorted()
    }

    /// Renders a single PDF page upright onto a crisp white RGBA bitmap.
    public static func renderPage(_ page: PDFPage, targetWidth: Int = 768) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return nil }

        let scale = CGFloat(targetWidth) / bounds.width
        let w = max(1, Int((bounds.width * scale).rounded()))
        let h = max(1, Int((bounds.height * scale).rounded()))

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: w,
                  height: h,
                  bitsPerComponent: 8,
                  bytesPerRow: w * 4,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }

        ctx.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        ctx.saveGState()
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
        page.draw(with: .mediaBox, to: ctx)
        ctx.restoreGState()
        return ctx.makeImage()
    }

    /// Detects the bounding box of non-white content inside a rendered page image (top-down coordinates).
    /// Returns the original rect if the page is completely blank.
    public static func contentBoundingRect(in image: CGImage, whiteThreshold: UInt8 = 248, padding: Int = 8) -> CGRect {
        let w = image.width
        let h = image.height
        let full = CGRect(x: 0, y: 0, width: w, height: h)
        guard w > 0, h > 0 else { return full }

        let bpr = w * 4
        var rgba = [UInt8](repeating: 255, count: bpr * h)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &rgba,
                  width: w,
                  height: h,
                  bitsPerComponent: 8,
                  bytesPerRow: bpr,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return full }
        ctx.draw(image, in: full)

        var minX = w
        var maxX = -1
        var minY = h
        var maxY = -1

        for y in 0..<h {
            let row = y * bpr
            for x in 0..<w {
                let p = row + x * 4
                if rgba[p] < whiteThreshold || rgba[p + 1] < whiteThreshold || rgba[p + 2] < whiteThreshold {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }

        guard maxX >= minX && maxY >= minY else { return full }
        let x0 = max(0, minX - padding)
        let y0 = max(0, minY - padding)
        let x1 = min(w, maxX + 1 + padding)
        let y1 = min(h, maxY + 1 + padding)
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// Computes slice rectangles (in top-down pixel coordinates of `image`) for a given PDF page image.
    public static func computeSliceRects(for image: CGImage, options: PDFSplitOptions) -> [CGRect] {
        let baseRect: CGRect
        if options.trimMargins {
            baseRect = contentBoundingRect(in: image)
        } else {
            baseRect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        }

        guard baseRect.width > 0, baseRect.height > 0 else {
            return [CGRect(x: 0, y: 0, width: image.width, height: image.height)]
        }

        switch options.splitMode {
        case .onePerPage:
            return [baseRect]

        case .manualGrid:
            let rows = max(1, min(20, options.gridRows))
            let cols = max(1, min(20, options.gridCols))
            let overlapFrac = CGFloat(max(0, min(25, options.overlapPercent)) / 100.0)
            let tileW = baseRect.width / CGFloat(cols)
            let tileH = baseRect.height / CGFloat(rows)
            let ovX = tileW * overlapFrac
            let ovY = tileH * overlapFrac

            var rects: [CGRect] = []
            for r in 0..<rows {
                for c in 0..<cols {
                    let x0 = max(baseRect.minX, baseRect.minX + CGFloat(c) * tileW - ovX * 0.5)
                    let y0 = max(baseRect.minY, baseRect.minY + CGFloat(r) * tileH - ovY * 0.5)
                    let x1 = min(baseRect.maxX, baseRect.minX + CGFloat(c + 1) * tileW + ovX * 0.5)
                    let y1 = min(baseRect.maxY, baseRect.minY + CGFloat(r + 1) * tileH + ovY * 0.5)
                    if x1 > x0 && y1 > y0 {
                        rects.append(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).integral)
                    }
                }
            }
            return rects

        case .autoSlice2to1:
            // Target slice height is width / 2 (matches 384×192 aspect ratio 2:1!)
            let sliceW = baseRect.width
            let sliceH = max(1.0, sliceW / 2.0)

            // If content already fits within ~1.08× of 2:1 height, keep as a single image.
            if baseRect.height <= sliceH * 1.08 {
                return [baseRect]
            }

            let overlapFrac = CGFloat(max(0, min(25, options.overlapPercent)) / 100.0)
            let strideY = max(16.0, sliceH * (1.0 - overlapFrac))

            var rects: [CGRect] = []
            var y = baseRect.minY
            while y < baseRect.maxY {
                let remaining = baseRect.maxY - y
                let h = min(sliceH, remaining)
                // If this final strip is very short, shift upward slightly so it gets full readable 2:1 context
                if remaining < sliceH && rects.count >= 1 {
                    let adjustedY = max(baseRect.minY, baseRect.maxY - sliceH)
                    let finalRect = CGRect(x: baseRect.minX, y: adjustedY, width: sliceW, height: min(sliceH, baseRect.height)).integral
                    if finalRect.minY > rects.last!.minY + 4 {
                        rects.append(finalRect)
                    }
                    break
                } else {
                    rects.append(CGRect(x: baseRect.minX, y: y, width: sliceW, height: h).integral)
                }
                y += strideY
            }
            return rects
        }
    }

    /// Checks whether a cropped image is essentially blank white.
    public static func isMostlyBlank(_ image: CGImage, whiteThreshold: UInt8 = 248, minInkRatio: Double = 0.0015) -> Bool {
        let w = min(192, image.width)
        let h = min(96, image.height)
        guard w > 0, h > 0 else { return true }
        let bpr = w * 4
        var rgba = [UInt8](repeating: 255, count: bpr * h)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr,
                  space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return false }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        var inkPixels = 0
        let total = w * h
        for i in stride(from: 0, to: rgba.count, by: 4) {
            if rgba[i] < whiteThreshold || rgba[i + 1] < whiteThreshold || rgba[i + 2] < whiteThreshold {
                inkPixels += 1
            }
        }
        return (Double(inkPixels) / Double(total)) < minInkRatio
    }

    /// Normalizes a slice image onto a crisp white 2:1 frame (preserving aspect ratio, aligned to top-left or centered).
    public static func normalizeSliceToCasioFrame(_ slice: CGImage) -> CGImage? {
        let outW = G3FormatEncoder.width * 2  // 768×384 crisp source for editor
        let outH = G3FormatEncoder.height * 2
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: outW * 4,
                  space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }

        ctx.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
        ctx.interpolationQuality = .high

        let scale = min(CGFloat(outW) / CGFloat(slice.width), CGFloat(outH) / CGFloat(slice.height))
        let drawW = CGFloat(slice.width) * scale
        let drawH = CGFloat(slice.height) * scale
        let drawX = (CGFloat(outW) - drawW) / 2.0
        let drawY = (CGFloat(outH) - drawH) / 2.0
        ctx.draw(slice, in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH))
        return ctx.makeImage()
    }

    /// Extracts all requested slices from a PDF document.
    public static func split(document: PDFDocument, options: PDFSplitOptions) throws -> [PDFRenderedSlice] {
        let pageCount = document.pageCount
        guard pageCount > 0 else { throw PDFSplitterError.emptyPDF }
        guard let pageIndices = parsePageRange(options.pageRangeText, pageCount: pageCount) else {
            throw PDFSplitterError.invalidPageRange
        }

        let targetW = Int((Double(G3FormatEncoder.width) * max(1.0, min(4.0, options.renderScale))).rounded())
        var results: [PDFRenderedSlice] = []

        for pageIdx in pageIndices {
            guard let page = document.page(at: pageIdx),
                  let rendered = renderPage(page, targetWidth: targetW) else { continue }
            let rects = computeSliceRects(for: rendered, options: options)
            var pageSlices: [CGImage] = []
            for rect in rects {
                let clamped = rect.intersection(CGRect(x: 0, y: 0, width: rendered.width, height: rendered.height)).integral
                guard clamped.width >= 4, clamped.height >= 4,
                      let cropped = rendered.cropping(to: clamped) else { continue }
                if options.skipBlankSlices && isMostlyBlank(cropped) { continue }
                if let normalized = normalizeSliceToCasioFrame(cropped) {
                    pageSlices.append(normalized)
                }
            }
            for (i, img) in pageSlices.enumerated() {
                results.append(PDFRenderedSlice(
                    pageIndex: pageIdx,
                    sliceIndex: i,
                    totalSlicesOnPage: pageSlices.count,
                    image: img
                ))
            }
        }

        guard !results.isEmpty else {
            throw PDFSplitterError.noSlicesGenerated
        }
        return results
    }

    /// Counts total estimated slices across selected pages without allocating full final frames.
    public static func estimateSlices(document: PDFDocument, options: PDFSplitOptions) -> Int? {
        guard document.pageCount > 0,
              let pageIndices = parsePageRange(options.pageRangeText, pageCount: document.pageCount) else {
            return nil
        }
        var total = 0
        for pageIdx in pageIndices {
            guard let page = document.page(at: pageIdx),
                  let rendered = renderPage(page, targetWidth: 384) else { continue }
            let rects = computeSliceRects(for: rendered, options: options)
            if options.skipBlankSlices {
                for r in rects {
                    let clamped = r.intersection(CGRect(x: 0, y: 0, width: rendered.width, height: rendered.height)).integral
                    if let cropped = rendered.cropping(to: clamped), !isMostlyBlank(cropped) {
                        total += 1
                    }
                }
            } else {
                total += rects.count
            }
        }
        return total
    }
}
