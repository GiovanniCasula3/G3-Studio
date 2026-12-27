import AppKit
import CoreGraphics
import Foundation
import PDFKit

@main
struct G3ConvCLI {
    static func usage() {
        print("""
        g3conv — G3 Studio companion CLI (384×192 RGB565 .g3p / .g3b)

        Usage:
          g3conv info <file.g3p|file.g3b>
          g3conv decode <file.g3p|file.g3b> -o <output-dir>
          g3conv convert <image...> -o <out.g3p|out.g3b> [options]
          g3conv pdf <file.pdf> -o <output-dir> [options]

        Options:
          --preset original|crisp|bw     Readability preset (default: original)
          --dither none|floyd|atkinson|bayer   RGB565 dithering (default: none)
          --invert                       Invert colors
          --contrast <0.5..2.5>          Manual contrast multiplier (default: 1.0)
          --brightness <-0.5..0.5>       Manual brightness offset (default: 0.0)
          --sharpness <0.0..2.0>         Manual sharpness (default: 0.0)
          --threshold <0.15..0.90>       B&W threshold (default: 0.55)
          --mode auto|page|grid          PDF split mode (default: auto)
          --overlap <0..25>              PDF slice overlap % (default: 8)
          --pages "1-3, 5"               PDF page range (default: all)
          --format g3p|g3b               PDF output format (default: g3b)
        """)
    }

    static func parsePreset(_ s: String) -> ImageEnhancementMode {
        switch s.lowercased() {
        case "crisp", "doc": return .crispDocument
        case "bw", "text": return .highContrastBW
        default: return .original
        }
    }

    static func parseDither(_ s: String) -> RGB565DitherMode {
        switch s.lowercased() {
        case "floyd", "floyd-steinberg": return .floydSteinberg
        case "atkinson": return .atkinson
        case "bayer", "bayer4x4": return .bayer4x4
        default: return .none
        }
    }

    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let cmd = args.first else {
            usage()
            exit(1)
        }

        switch cmd {
        case "info":
            guard args.count >= 2 else { usage(); exit(1) }
            let url = URL(fileURLWithPath: args[1])
            let data = try Data(contentsOf: url)
            let decoded = try G3FormatDecoder.decode(data: data, sourceURL: url)
            print("File:       \(url.lastPathComponent)")
            print("Format:     \(decoded.isMultiFrame ? "G3B" : "G3P")")
            print("Size:       \(decoded.rawFileSize) bytes")
            print("Dimensions: \(decoded.width)×\(decoded.height)")
            print("Frames:     \(decoded.frames.count)")
            if let vw = decoded.viewWindow {
                print("ViewWindow: X[\(vw.xMin), \(vw.xMax)] Y[\(vw.yMin), \(vw.yMax)]")
            }
            if let st = decoded.startTime, let step = decoded.stepTime {
                print("PGTime:     start=\(st) step=\(step)")
            }

        case "decode":
            guard args.count >= 2 else { usage(); exit(1) }
            let url = URL(fileURLWithPath: args[1])
            var outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            if let idx = args.firstIndex(of: "-o"), idx + 1 < args.count {
                outDir = URL(fileURLWithPath: args[idx + 1])
            }
            try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
            let data = try Data(contentsOf: url)
            let decoded = try G3FormatDecoder.decode(data: data, sourceURL: url)
            let base = url.deletingPathExtension().lastPathComponent
            let digits = max(2, String(decoded.frames.count).count)
            for (i, frame) in decoded.frames.enumerated() {
                guard let png = NSBitmapImageRep(cgImage: frame).representation(using: .png, properties: [:]) else { continue }
                let name = decoded.frames.count == 1 ? "\(base).png" : String(format: "%@_%0*d.png", base, digits, i + 1)
                try png.write(to: outDir.appendingPathComponent(name), options: .atomic)
            }
            print("Decoded \(decoded.frames.count) frame(s) to \(outDir.path)")

        case "convert":
            var inputs: [String] = []
            var outPath: String?
            var xform = ImageTransformState.identity
            var i = 1
            while i < args.count {
                switch args[i] {
                case "-o":
                    i += 1; if i < args.count { outPath = args[i] }
                case "--preset":
                    i += 1; if i < args.count { xform.enhancement = parsePreset(args[i]) }
                case "--dither":
                    i += 1; if i < args.count { xform.dither = parseDither(args[i]) }
                case "--invert":
                    xform.invertColors = true
                case "--contrast":
                    i += 1; if i < args.count, let v = Double(args[i]) { xform.contrast = max(0.5, min(2.5, v)) }
                case "--brightness":
                    i += 1; if i < args.count, let v = Double(args[i]) { xform.brightness = max(-0.5, min(0.5, v)) }
                case "--sharpness":
                    i += 1; if i < args.count, let v = Double(args[i]) { xform.sharpness = max(0.0, min(2.0, v)) }
                case "--threshold":
                    i += 1; if i < args.count, let v = Double(args[i]) { xform.bwThreshold = max(0.15, min(0.90, v)) }
                default:
                    inputs.append(args[i])
                }
                i += 1
            }
            guard !inputs.isEmpty, let outPath else { usage(); exit(1) }
            var rendered: [CGImage] = []
            for path in inputs {
                let u = URL(fileURLWithPath: path)
                guard let img = CasioImageRenderer.loadCGImage(from: u),
                      let r = CasioImageRenderer.render(image: img, transform: xform, pixelScale: 1) else {
                    fputs("Error: could not load \(path)\n", stderr)
                    exit(1)
                }
                rendered.append(r)
            }
            let outURL = URL(fileURLWithPath: outPath)
            let data: Data
            if rendered.count == 1 {
                data = try G3FormatEncoder.encodeG3P(image: rendered[0], ditherMode: xform.dither)
            } else {
                data = try G3FormatEncoder.encodeG3B(images: rendered, ditherMode: xform.dither)
            }
            try data.write(to: outURL, options: .atomic)
            print("Wrote \(outURL.path) (\(data.count) bytes, \(rendered.count) frame(s))")

        case "pdf":
            guard args.count >= 2 else { usage(); exit(1) }
            let pdfURL = URL(fileURLWithPath: args[1])
            var outDir = pdfURL.deletingLastPathComponent()
            var opts = PDFSplitOptions()
            opts.enhancement = .original
            var format = "g3b"
            var xform = ImageTransformState.identity
            var i = 2
            while i < args.count {
                switch args[i] {
                case "-o":
                    i += 1; if i < args.count { outDir = URL(fileURLWithPath: args[i]) }
                case "--mode":
                    i += 1
                    if i < args.count {
                        switch args[i].lowercased() {
                        case "page": opts.splitMode = .onePerPage
                        case "grid": opts.splitMode = .manualGrid
                        default: opts.splitMode = .autoSlice2to1
                        }
                    }
                case "--overlap":
                    i += 1; if i < args.count, let v = Double(args[i]) { opts.overlapPercent = max(0, min(25, v)) }
                case "--pages":
                    i += 1; if i < args.count { opts.pageRangeText = args[i] }
                case "--format":
                    i += 1; if i < args.count { format = args[i].lowercased() }
                case "--preset":
                    i += 1; if i < args.count { xform.enhancement = parsePreset(args[i]) }
                case "--dither":
                    i += 1; if i < args.count { xform.dither = parseDither(args[i]) }
                case "--invert":
                    xform.invertColors = true
                default:
                    break
                }
                i += 1
            }
            guard let doc = PDFDocument(url: pdfURL) else {
                fputs("Error: cannot open PDF \(pdfURL.path)\n", stderr)
                exit(1)
            }
            try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
            let slices = try PDFSplitter.split(document: doc, options: opts)
            let base = pdfURL.deletingPathExtension().lastPathComponent
            var written = 0
            if format == "g3p" {
                let digits = max(2, String(slices.count).count)
                for (idx, s) in slices.enumerated() {
                    guard let r = CasioImageRenderer.render(image: s.image, transform: xform, pixelScale: 1) else { continue }
                    let data = try G3FormatEncoder.encodeG3P(image: r, ditherMode: xform.dither)
                    let dst = outDir.appendingPathComponent(String(format: "%@_%0*d.g3p", base, digits, idx + 1))
                    try data.write(to: dst, options: .atomic)
                    written += 1
                }
            } else {
                var part = 1
                var offset = 0
                while offset < slices.count {
                    let end = min(slices.count, offset + 30)
                    let chunk = slices[offset..<end].compactMap {
                        CasioImageRenderer.render(image: $0.image, transform: xform, pixelScale: 1)
                    }
                    let ext = chunk.count == 1 ? "g3p" : "g3b"
                    let data = chunk.count == 1
                        ? try G3FormatEncoder.encodeG3P(image: chunk[0], ditherMode: xform.dither)
                        : try G3FormatEncoder.encodeG3B(images: chunk, ditherMode: xform.dither)
                    let name = slices.count <= 30 ? "\(base).\(ext)" : String(format: "%@_part%d.%@", base, part, ext)
                    try data.write(to: outDir.appendingPathComponent(name), options: .atomic)
                    written += 1
                    part += 1
                    offset = end
                }
            }
            print("Exported \(slices.count) slice(s) into \(written) file(s) in \(outDir.path)")

        default:
            usage()
            exit(1)
        }
    }
}
