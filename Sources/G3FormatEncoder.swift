import CoreGraphics
import Foundation
import zlib

public enum G3FormatError: LocalizedError {
    case invalidImageSize
    case invalidFrameCount(Int)
    case compressionFailed(Int32)
    case bitmapCreationFailed
    case invalidFileHeader
    case unsupportedFormat
    case decompressionFailed(Int32)
    case truncatedFile

    public var errorDescription: String? {
        switch self {
        case .invalidImageSize:
            return "Invalid image dimensions; expected 384×192."
        case .invalidFrameCount(let count):
            return "Invalid frame count (\(count)); G3B requires 2 to 30 frames."
        case .compressionFailed(let code):
            return "zlib compression failed (code \(code))."
        case .bitmapCreationFailed:
            return "Failed to create RGB565 bitmap context."
        case .invalidFileHeader:
            return "Invalid CASIO G3P/G3B file signature."
        case .unsupportedFormat:
            return "Unsupported CASIO file format."
        case .decompressionFailed(let code):
            return "zlib decompression failed (code \(code))."
        case .truncatedFile:
            return "The CASIO picture file is truncated or corrupted."
        }
    }
}

public struct G3ViewWindow: Equatable, Sendable {
    public var xMin: Double
    public var xMax: Double
    public var yMin: Double
    public var yMax: Double

    public static let `default` = G3ViewWindow(xMin: -6.3, xMax: 6.3, yMin: -3.1, yMax: 3.1)

    public init(xMin: Double, xMax: Double, yMin: Double, yMax: Double) {
        self.xMin = xMin
        self.xMax = xMax
        self.yMin = yMin
        self.yMax = yMax
    }

    public init(axisX: Int, axisY: Int, widthRange: Double, heightRange: Double) {
        let rawXMin = Double(axisX) * (widthRange / -384.0)
        let xMinVal = G3Math.marume(rawXMin)
        let xMaxVal = G3Math.marume(widthRange + xMinVal)
        let rawYMin = Double(axisY) * (heightRange / -192.0)
        let yMinVal = G3Math.marume(rawYMin)
        let yMaxVal = G3Math.marume(heightRange + yMinVal)
        self.xMin = xMinVal
        self.xMax = xMaxVal
        self.yMin = yMinVal
        self.yMax = yMaxVal
    }

    public var xScale: Double { G3Math.getScale(xMax - xMin) }
    public var yScale: Double { G3Math.getScale(yMax - yMin) }
    public var xDot: Double { G3Math.marume(xMax - xMin) / 378.0 }
    public var xDot2: Double { G3Math.marume(xMax - xMin) / 186.0 }
}

public struct G3DecodedFile: @unchecked Sendable {
    public let url: URL?
    public let isMultiFrame: Bool
    public let width: Int
    public let height: Int
    public let frames: [CGImage]
    public let viewWindow: G3ViewWindow?
    public let startTime: Double?
    public let stepTime: Double?
    public let rawFileSize: Int
}

public enum G3Math {
    /// Matches CASIO's `ConvertDtoC(unsigned char*, double)`:
    /// formats as `%f` with trailing decimal zeros and trailing `.` stripped.
    public static func convertDoubleToString(_ value: Double) -> String {
        var str = String(format: "%.6f", value)
        if str.contains(".") {
            while str.last == "0" { str.removeLast() }
            if str.last == "." { str.removeLast() }
        }
        if str == "-0" { return "0" }
        return str
    }

    /// Matches CASIO's `marume(double*)` rounding behavior on decimal strings
    /// ending in `999` or `000`.
    public static func marume(_ value: Double) -> Double {
        let s = convertDoubleToString(value)
        guard !s.isEmpty, s.contains(".") else {
            return Double(s) ?? value
        }
        var chars = Array(s)
        let n = chars.count
        guard n >= 4 else { return Double(s) ?? value }

        if chars[n - 1] == "9" && chars[n - 2] == "9" && chars[n - 3] == "9" {
            var idx = n - 4
            var carry = true
            chars.removeLast(3)
            while idx >= 0 && carry {
                if chars[idx] == "." {
                    idx -= 1
                    continue
                }
                if chars[idx] == "-" {
                    chars.insert("1", at: idx + 1)
                    carry = false
                    break
                }
                if let digit = chars[idx].wholeNumberValue {
                    if digit < 9 {
                        chars[idx] = Character(String(digit + 1))
                        carry = false
                    } else {
                        chars[idx] = "0"
                        idx -= 1
                    }
                } else {
                    carry = false
                }
            }
            if carry {
                chars.insert("1", at: 0)
            }
            return Double(String(chars)) ?? value
        } else if chars[n - 1] == "0" && chars[n - 2] == "0" && chars[n - 3] == "0" {
            return Double(String(chars)) ?? value
        }
        return Double(s) ?? value
    }

    /// Matches CASIO's `GetScale(double)` step thresholds exactly.
    public static func getScale(_ span: Double) -> Double {
        let v = abs(span)
        if v < 0.001 { return 0.0001 }
        if v < 0.01 { return 0.001 }
        if v < 0.1 { return 0.01 }
        if v < 1.0 { return 0.1 }
        if v < 10.0 { return 1.0 }
        if v < 100.0 { return 10.0 }
        if v < 1000.0 { return 100.0 }
        if v < 10000.0 { return 1000.0 }
        return 10000.0
    }

    /// Encodes a Double into CASIO's 12-byte `oneside_bcd` (SH4A/fx-CG packed BCD float),
    /// matching `ConvertDtoOBCD` -> `Cal_str_to_obcd1` -> `Cal_cp2t_OBCD` -> `UtlSwapOBCD`.
    public static func encodeOBCD(_ value: Double) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 12)
        if value == 0.0 || !value.isFinite {
            return out
        }

        let isNegative = value < 0.0
        let absVal = abs(value)

        // Format with 15 significant digits in scientific notation: e.g. "6.28318530717960e+00"
        let sci = String(format: "%.14e", absVal)
        let parts = sci.split(separator: "e")
        guard parts.count == 2, let exp = Int(parts[1]) else {
            return out
        }
        let digitChars = parts[0].filter { $0.isNumber }
        var digits = digitChars.compactMap { $0.wholeNumberValue }.map { UInt8($0) }
        while digits.count < 15 { digits.append(0) }
        if digits.count > 15 { digits = Array(digits.prefix(15)) }

        // Handle rounding edge case if mantissa is all zeros
        if digits.allSatisfy({ $0 == 0 }) {
            return out
        }

        let biasedExp = exp + 1000
        guard biasedExp > 0 && biasedExp <= 1999 else {
            return out
        }

        // Matches Cal_str_to_obcd1:
        // obcd[0] = d0
        // obcd[1] = (d1 << 4) | d2 ... obcd[7] = (d13 << 4) | d14
        var obcd = [UInt8](repeating: 0, count: 12)
        obcd[0] = digits[0]
        for i in 1...7 {
            let hi = digits[i * 2 - 1]
            let lo = digits[i * 2]
            obcd[i] = (hi << 4) | lo
        }

        let eThous = UInt8((biasedExp / 1000) % 10) // 0 or 1
        let eHund = UInt8((biasedExp / 100) % 10)   // 0 or 9
        let eTens = UInt8((biasedExp / 10) % 10)
        let eOnes = UInt8(biasedExp % 10)

        obcd[10] = (eTens << 4) | eOnes
        obcd[11] = (isNegative ? 0x50 : 0x00) &+ (eThous << 4) &+ eHund

        // Matches Cal_cp2t_OBCD:
        // out[1..8] = obcd[0..7]
        // out[0] = (obcd[11] & 0xF0) | (obcd[10] >> 4)
        // out[1] |= (obcd[10] << 4)
        for i in 0..<8 {
            out[1 + i] = obcd[i]
        }
        out[0] = (obcd[11] & 0xF0) | (obcd[10] >> 4)
        out[1] |= (obcd[10] << 4) & 0xF0

        // UtlSwapOBCD only swaps bytes when (out[0] & 0x70) is 0x20 or 0x30 (complex/matrix tags).
        // Real numbers have 0x00/0x10/0x50/0x60 so out is already in calculator byte order.
        return out
    }

    /// Decodes a 12-byte CASIO `oneside_bcd` float back into a Swift `Double`.
    public static func decodeOBCD(_ bytes: ArraySlice<UInt8>) -> Double {
        guard bytes.count == 12 else { return 0.0 }
        let b = Array(bytes)
        if b.allSatisfy({ $0 == 0 }) { return 0.0 }

        let highTag = b[0] & 0xF0
        let isNegative = (highTag == 0x50 || highTag == 0x60)
        let expGeZero = (highTag == 0x10 || highTag == 0x60)

        let eTens = Int(b[0] & 0x0F)
        let eOnes = Int((b[1] >> 4) & 0x0F)
        let exp = expGeZero ? (eTens * 10 + eOnes) : ((eTens * 10 + eOnes) - 100)

        var mantissaStr = "\(b[1] & 0x0F)."
        for i in 2...8 {
            mantissaStr.append("\(b[i] >> 4)")
            mantissaStr.append("\(b[i] & 0x0F)")
        }
        guard let mantissa = Double(mantissaStr) else { return 0.0 }
        let result = mantissa * pow(10.0, Double(exp))
        return isNegative ? -result : result
    }
}

public enum RGB565DitherMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case none
    case floydSteinberg
    case atkinson
    case bayer4x4

    public var id: String { rawValue }
}

public enum G3FormatEncoder {
    public static let width = 384
    public static let height = 192
    public static let rawRGB565Size = width * height * 2 // 147,456 bytes (0x24000)

    /// Encodes a single 384×192 image as a G3P file.
    public static func encodeG3P(
        image: CGImage,
        viewWindow: G3ViewWindow = .default,
        ditherMode: RGB565DitherMode = .none
    ) throws -> Data {
        let rgb565 = try makeRGB565BottomUp(from: image, ditherMode: ditherMode)
        let compressed = try compressZlib(rgb565)
        let header = makeG3PHeader(compressedLength: compressed.count)
        let vwin = makeVWindowTrailer(viewWindow: viewWindow)

        var data = Data()
        data.reserveCapacity(header.count + 4 + compressed.count + vwin.count)
        data.append(contentsOf: header)
        appendBE32(UInt32(compressed.count), to: &data)
        data.append(compressed)
        data.append(contentsOf: vwin)
        return data
    }

    /// Encodes 2..30 images as a G3B multi-picture / animation file.
    public static func encodeG3B(
        images: [CGImage],
        viewWindow: G3ViewWindow = .default,
        startTime: Double = 0.0,
        stepTime: Double = 1.0,
        ditherMode: RGB565DitherMode = .none
    ) throws -> Data {
        guard images.count >= 2 && images.count <= 30 else {
            throw G3FormatError.invalidFrameCount(images.count)
        }

        var compressedFrames: [Data] = []
        compressedFrames.reserveCapacity(images.count)
        var totalCompressedBytes = 0

        for image in images {
            let rgb565 = try makeRGB565BottomUp(from: image, ditherMode: ditherMode)
            let compressed = try compressZlib(rgb565)
            compressedFrames.append(compressed)
            totalCompressedBytes += compressed.count
        }

        let header = makeG3BHeader(totalCompressedLength: totalCompressedBytes, frameCount: images.count)
        let vwinTime = makeVWinTimeTrailer(viewWindow: viewWindow, startTime: startTime, stepTime: stepTime)

        var data = Data()
        data.reserveCapacity(header.count + images.count * 4 + totalCompressedBytes + vwinTime.count)
        data.append(contentsOf: header)
        for frame in compressedFrames {
            appendBE32(UInt32(frame.count), to: &data)
            data.append(frame)
        }
        data.append(contentsOf: vwinTime)
        return data
    }

    /// Converts a CGImage to a 384×192 16-bit big-endian RGB565 bottom-up pixel stream
    /// with optional error-diffusion dithering (Floyd-Steinberg or Atkinson).
    public static func makeRGB565BottomUp(
        from image: CGImage,
        ditherMode: RGB565DitherMode = .none
    ) throws -> Data {
        let bytesPerRow = width * 4
        var rgba = [UInt8](repeating: 255, count: bytesPerRow * height)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &rgba,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            throw G3FormatError.bitmapCreationFailed
        }

        // Fill with white background (matches Picture Plot display for transparent sources)
        ctx.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Standard bottom-up scanlines: row 0 = bottom of image (y = height - 1 in top-down buffer).
        var out = [UInt8](repeating: 0, count: rawRGB565Size)

        if ditherMode == .none {
            var dstIdx = 0
            for y in stride(from: height - 1, through: 0, by: -1) {
                let rowStart = y * bytesPerRow
                for x in 0..<width {
                    let p = rowStart + x * 4
                    let r = UInt16(rgba[p] >> 3)
                    let g = UInt16(rgba[p + 1] >> 2)
                    let b = UInt16(rgba[p + 2] >> 3)
                    let rgb565 = (r << 11) | (g << 5) | b
                    out[dstIdx] = UInt8((rgb565 >> 8) & 0xFF)
                    out[dstIdx + 1] = UInt8(rgb565 & 0xFF)
                    dstIdx += 2
                }
            }
            return Data(out)
        }

        if ditherMode == .bayer4x4 {
            // Standard 4×4 ordered Bayer threshold matrix (0..15 / 16 - 0.5)
            // Flicker-free for .g3b animations and compresses well with zlib.
            let bayer: [[Float]] = [
                [ 0,  8,  2, 10],
                [12,  4, 14,  6],
                [ 3, 11,  1,  9],
                [15,  7, 13,  5]
            ]
            var dstIdx = 0
            for y in stride(from: height - 1, through: 0, by: -1) {
                let rowStart = y * bytesPerRow
                let matRow = bayer[(height - 1 - y) & 3]
                for x in 0..<width {
                    let p = rowStart + x * 4
                    let bias = (matRow[x & 3] / 16.0) - 0.5
                    let r = max(0, min(255, Float(rgba[p]) + bias * 8.0))
                    let g = max(0, min(255, Float(rgba[p + 1]) + bias * 4.0))
                    let b = max(0, min(255, Float(rgba[p + 2]) + bias * 8.0))
                    let r5 = UInt16(max(0, min(31, Int((r * 31.0 / 255.0).rounded()))))
                    let g6 = UInt16(max(0, min(63, Int((g * 63.0 / 255.0).rounded()))))
                    let b5 = UInt16(max(0, min(31, Int((b * 31.0 / 255.0).rounded()))))
                    let rgb565 = (r5 << 11) | (g6 << 5) | b5
                    out[dstIdx] = UInt8((rgb565 >> 8) & 0xFF)
                    out[dstIdx + 1] = UInt8(rgb565 & 0xFF)
                    dstIdx += 2
                }
            }
            return Data(out)
        }

        // Error-diffusion dithering in top-down visual order, written into bottom-up RGB565 buffer.
        var work = [Float](repeating: 0, count: width * height * 3)
        for y in 0..<height {
            let row = y * bytesPerRow
            let wRow = y * width * 3
            for x in 0..<width {
                let p = row + x * 4
                let wp = wRow + x * 3
                work[wp] = Float(rgba[p])
                work[wp + 1] = Float(rgba[p + 1])
                work[wp + 2] = Float(rgba[p + 2])
            }
        }

        func distribute(_ x: Int, _ y: Int, _ er: Float, _ eg: Float, _ eb: Float, _ weight: Float) {
            guard x >= 0 && x < width && y >= 0 && y < height else { return }
            let idx = (y * width + x) * 3
            work[idx] += er * weight
            work[idx + 1] += eg * weight
            work[idx + 2] += eb * weight
        }

        for y in 0..<height {
            let dstRow = (height - 1 - y) * width * 2
            for x in 0..<width {
                let wp = (y * width + x) * 3
                let oldR = max(0, min(255, work[wp]))
                let oldG = max(0, min(255, work[wp + 1]))
                let oldB = max(0, min(255, work[wp + 2]))

                let r5 = UInt16(max(0, min(31, Int((oldR * 31.0 / 255.0).rounded()))))
                let g6 = UInt16(max(0, min(63, Int((oldG * 63.0 / 255.0).rounded()))))
                let b5 = UInt16(max(0, min(31, Int((oldB * 31.0 / 255.0).rounded()))))

                let newR = Float((r5 << 3) | (r5 >> 2))
                let newG = Float((g6 << 2) | (g6 >> 4))
                let newB = Float((b5 << 3) | (b5 >> 2))

                let er = oldR - newR
                let eg = oldG - newG
                let eb = oldB - newB

                switch ditherMode {
                case .floydSteinberg:
                    distribute(x + 1, y, er, eg, eb, 7.0 / 16.0)
                    distribute(x - 1, y + 1, er, eg, eb, 3.0 / 16.0)
                    distribute(x, y + 1, er, eg, eb, 5.0 / 16.0)
                    distribute(x + 1, y + 1, er, eg, eb, 1.0 / 16.0)
                case .atkinson:
                    let w: Float = 1.0 / 8.0
                    distribute(x + 1, y, er, eg, eb, w)
                    distribute(x + 2, y, er, eg, eb, w)
                    distribute(x - 1, y + 1, er, eg, eb, w)
                    distribute(x, y + 1, er, eg, eb, w)
                    distribute(x + 1, y + 1, er, eg, eb, w)
                    distribute(x, y + 2, er, eg, eb, w)
                case .none, .bayer4x4:
                    break
                }

                let rgb565 = (r5 << 11) | (g6 << 5) | b5
                let dstIdx = dstRow + x * 2
                out[dstIdx] = UInt8((rgb565 >> 8) & 0xFF)
                out[dstIdx + 1] = UInt8(rgb565 & 0xFF)
            }
        }
        return Data(out)
    }

    /// Returns a 384×192 CGImage showing the exact 16-bit RGB565 quantized pixels
    /// as they will appear on the fx-CG10/20/50 LCD.
    public static func makeRGB565PreviewImage(
        from image: CGImage,
        ditherMode: RGB565DitherMode = .none
    ) -> CGImage? {
        guard let raw = try? makeRGB565BottomUp(from: image, ditherMode: ditherMode) else { return nil }
        return try? G3FormatDecoder.makeCGImageFromRGB565BottomUp(raw, width: width, height: height)
    }

    public static func compressZlib(_ source: Data) throws -> Data {
        var stream = z_stream()
        let initRes = deflateInit_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initRes == Z_OK else {
            throw G3FormatError.compressionFailed(initRes)
        }
        defer { deflateEnd(&stream) }

        let bound = Int(deflateBound(&stream, uLong(source.count)))
        var dest = Data(count: bound)

        let deflateRes: Int32 = source.withUnsafeBytes { srcBuf in
            dest.withUnsafeMutableBytes { dstBuf in
                stream.next_in = UnsafeMutablePointer<Bytef>(mutating: srcBuf.bindMemory(to: Bytef.self).baseAddress!)
                stream.avail_in = uInt(source.count)
                stream.next_out = dstBuf.bindMemory(to: Bytef.self).baseAddress!
                stream.avail_out = uInt(bound)
                return deflate(&stream, Z_FINISH)
            }
        }
        guard deflateRes == Z_STREAM_END else {
            throw G3FormatError.compressionFailed(deflateRes)
        }
        dest.count = Int(stream.total_out)
        return dest
    }

    // MARK: - Header Construction (exact match to CASIO Picture Conversion Engine binary)

    private static func makeCommonHeader(totalFileSize: UInt32) -> [UInt8] {
        var h = [UInt8](repeating: 0xFF, count: 32)
        let magic: [UInt8] = Array("USBPower".utf8)
        for i in 0..<8 { h[i] = magic[i] }
        h[0x08] = 0x7D
        h[0x09] = 0x00
        h[0x0A] = 0x10
        h[0x0B] = 0x00
        h[0x0C] = 0x10
        h[0x0D] = 0x00
        h[0x0E] = 0x00
        h[0x0F] = 0x01
        h[0x10] = UInt8((totalFileSize >> 24) & 0xFF)
        h[0x11] = UInt8((totalFileSize >> 16) & 0xFF)
        h[0x12] = UInt8((totalFileSize >> 8) & 0xFF)
        h[0x13] = UInt8(totalFileSize & 0xFF)
        h[0x14] = 0x00
        // 0x15..0x1B = 0xFF
        h[0x1C] = 0x00
        h[0x1D] = 0x00
        // 0x1E..0x1F = 0xFF

        // AngoukaHederProtect
        let lsb = h[0x13]
        h[0x0E] = (h[0x0E] == 0 ? 0x41 : 0x53) &+ lsb
        h[0x14] = (h[0x14] == 0 ? 0xB8 : 0x2E) &+ lsb
        let c = h[0x08] &+ h[0x12] &+ lsb
        if h[0x1C] == 0 {
            h[0x1C] = c &+ 0x7B
            h[0x1D] = lsb &+ 0xE9
        } else {
            h[0x1C] = c &+ 0xE9
            h[0x1D] = lsb &+ 0x7B
        }

        // AngouSyori: bitwise NOT over all 32 bytes
        for i in 0..<32 {
            h[i] = ~h[i]
        }
        return h
    }

    private static func makeBodyHeaderBase() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 0x98) // 152 bytes
        b[0x00] = 0x43 // 'C'
        b[0x01] = 0x50 // 'P'
        let ver = Array("0100".utf8)
        for i in 0..<4 { b[0x02 + i] = ver[i] }
        let prod = Array("Ly755".utf8)
        for i in 0..<prod.count { b[0x06 + i] = prod[i] }
        // 0x10..0x13 = body size (set by caller)
        // 0x14..0x15 = 0
        // 0x16..0x17 = type flags (set by caller)
        return b
    }

    private static func makeG3PHeader(compressedLength: Int) -> [UInt8] {
        let payloadSize = UInt32(compressedLength + 4)
        let totalSize = payloadSize + 0x158
        var header = makeCommonHeader(totalFileSize: totalSize)

        var body = makeBodyHeaderBase()
        writeBE32(payloadSize + 0x138, into: &body, at: 0x10) // header offset 0x30
        writeBE16(0x0009, into: &body, at: 0x16)              // header offset 0x36
        writeBE32(payloadSize + 0x14, into: &body, at: 0x18)  // header offset 0x38
        writeBE32(0x0000008C, into: &body, at: 0x24)          // header offset 0x44
        header.append(contentsOf: body)

        var pic = [UInt8](repeating: 0, count: 0x14) // 20 bytes
        let ver = Array("0100".utf8)
        for i in 0..<4 { pic[i] = ver[i] }
        writeBE32(payloadSize, into: &pic, at: 0x04)         // header offset 0xBC
        writeBE16(0, into: &pic, at: 0x08)                   // header offset 0xC0
        writeBE16(UInt16(width), into: &pic, at: 0x0A)       // header offset 0xC2 (384)
        writeBE16(UInt16(height), into: &pic, at: 0x0C)      // header offset 0xC4 (192)
        writeBE16(16, into: &pic, at: 0x0E)                  // header offset 0xC6 (16 bpp)
        // Compression flag at offset 0x10 (header offset 0xC8) matches original LE uint32 = 1
        pic[0x10] = 0x01
        header.append(contentsOf: pic)

        return header // 0xCC = 204 bytes
    }

    private static func makeG3BHeader(totalCompressedLength: Int, frameCount: Int) -> [UInt8] {
        let payloadSize = UInt32(totalCompressedLength + frameCount * 4)
        let totalSize = payloadSize + 0x184
        var header = makeCommonHeader(totalFileSize: totalSize)

        var body = makeBodyHeaderBase()
        writeBE32(payloadSize + 0x164, into: &body, at: 0x10) // header offset 0x30
        writeBE16(0x0092, into: &body, at: 0x16)              // header offset 0x36
        writeBE32(payloadSize + 0x14, into: &body, at: 0x1C)  // header offset 0x3C
        writeBE32(0x0000008C, into: &body, at: 0x28)          // header offset 0x48
        writeBE32(0x0000002C, into: &body, at: 0x34)          // header offset 0x54
        header.append(contentsOf: body)

        var pic = [UInt8](repeating: 0, count: 0x14) // 20 bytes
        let ver = Array("0100".utf8)
        for i in 0..<4 { pic[i] = ver[i] }
        writeBE32(payloadSize, into: &pic, at: 0x04)         // header offset 0xBC
        writeBE16(UInt16(width), into: &pic, at: 0x08)       // header offset 0xC0 (384)
        writeBE16(UInt16(height), into: &pic, at: 0x0A)      // header offset 0xC2 (192)
        writeBE16(UInt16(frameCount), into: &pic, at: 0x0C)  // header offset 0xC4 (count)
        writeBE16(16, into: &pic, at: 0x0E)                  // header offset 0xC6 (16 bpp)
        pic[0x10] = 0x01
        header.append(contentsOf: pic)

        return header // 0xCC = 204 bytes
    }

    private static func makeVWindowTrailer(viewWindow: G3ViewWindow) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: 0x8C) // 140 bytes
        let ver = Array("0100".utf8)
        for i in 0..<4 { buf[i] = ver[i] }
        writeBE32(0x84, into: &buf, at: 0x04)

        let values: [Double] = [
            viewWindow.xMin,
            viewWindow.xMax,
            viewWindow.xScale,
            viewWindow.xDot,
            viewWindow.yMin,
            viewWindow.yMax,
            viewWindow.yScale,
            0.0,
            6.2831853071796,
            0.062831853071796,
            viewWindow.xDot2
        ]
        for (i, val) in values.enumerated() {
            let bcd = G3Math.encodeOBCD(val)
            let start = 0x08 + i * 12
            for j in 0..<12 { buf[start + j] = bcd[j] }
        }
        return buf
    }

    private static func makeVWinTimeTrailer(
        viewWindow: G3ViewWindow,
        startTime: Double,
        stepTime: Double
    ) -> [UInt8] {
        var buf = makeVWindowTrailer(viewWindow: viewWindow) // 0x8C bytes
        var time = [UInt8](repeating: 0, count: 0x2C)        // 44 bytes
        let ver = Array("0100".utf8)
        for i in 0..<4 { time[i] = ver[i] }
        writeBE32(0x18, into: &time, at: 0x04)
        writeBE16(0, into: &time, at: 0x08)
        let pgTime = Array("PGTime".utf8)
        for i in 0..<pgTime.count { time[0x0A + i] = pgTime[i] }
        writeBE16(2, into: &time, at: 0x12)
        let startBCD = G3Math.encodeOBCD(startTime)
        let stepBCD = G3Math.encodeOBCD(stepTime)
        for j in 0..<12 {
            time[0x14 + j] = startBCD[j]
            time[0x20 + j] = stepBCD[j]
        }
        buf.append(contentsOf: time)
        return buf // 0xB8 = 184 bytes
    }

    // MARK: - Big-Endian Helpers

    private static func appendBE32(_ value: UInt32, to data: inout Data) {
        data.append(UInt8((value >> 24) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }

    private static func writeBE32(_ value: UInt32, into buf: inout [UInt8], at offset: Int) {
        buf[offset] = UInt8((value >> 24) & 0xFF)
        buf[offset + 1] = UInt8((value >> 16) & 0xFF)
        buf[offset + 2] = UInt8((value >> 8) & 0xFF)
        buf[offset + 3] = UInt8(value & 0xFF)
    }

    private static func writeBE16(_ value: UInt16, into buf: inout [UInt8], at offset: Int) {
        buf[offset] = UInt8((value >> 8) & 0xFF)
        buf[offset + 1] = UInt8(value & 0xFF)
    }
}

public enum G3FormatDecoder {
    public static func decode(data: Data, sourceURL: URL? = nil) throws -> G3DecodedFile {
        guard data.count >= 0xCC + 4 else {
            throw G3FormatError.truncatedFile
        }
        let bytes = [UInt8](data)
        let common = bytes[0..<32].map { ~$0 }
        let magic = String(bytes: common[0..<8], encoding: .ascii)
        guard magic == "USBPower", common[0x08] == 0x7D else {
            throw G3FormatError.invalidFileHeader
        }
        guard bytes[0x20] == 0x43 && bytes[0x21] == 0x50 else {
            throw G3FormatError.unsupportedFormat
        }

        let typeFlag = readBE16(bytes, at: 0x36)
        let isMultiFrame = (typeFlag & 0x0080) != 0

        let w: Int
        let h: Int
        let frameCount: Int
        if isMultiFrame {
            w = Int(readBE16(bytes, at: 0xC0))
            h = Int(readBE16(bytes, at: 0xC2))
            frameCount = Int(readBE16(bytes, at: 0xC4))
        } else {
            w = Int(readBE16(bytes, at: 0xC2))
            h = Int(readBE16(bytes, at: 0xC4))
            frameCount = 1
        }
        guard w > 0, h > 0, frameCount >= 1, frameCount <= 60 else {
            throw G3FormatError.unsupportedFormat
        }

        var cursor = 0xCC
        var frames: [CGImage] = []
        frames.reserveCapacity(frameCount)

        for _ in 0..<frameCount {
            guard cursor + 4 <= bytes.count else { throw G3FormatError.truncatedFile }
            let compLen = Int(readBE32(bytes, at: cursor))
            cursor += 4
            guard compLen > 0, cursor + compLen <= bytes.count else { throw G3FormatError.truncatedFile }
            let compressed = Data(bytes[cursor..<(cursor + compLen)])
            cursor += compLen

            let raw = try decompressZlib(compressed, expectedSize: w * h * 2)
            let image = try makeCGImageFromRGB565BottomUp(raw, width: w, height: h)
            frames.append(image)
        }

        var viewWindow: G3ViewWindow?
        var startTime: Double?
        var stepTime: Double?

        if cursor + 0x8C <= bytes.count {
            let ver = String(bytes: bytes[cursor..<(cursor + 4)], encoding: .ascii)
            if ver == "0100" {
                let xMin = G3Math.decodeOBCD(bytes[(cursor + 0x08)..<(cursor + 0x08 + 12)])
                let xMax = G3Math.decodeOBCD(bytes[(cursor + 0x08 + 12)..<(cursor + 0x08 + 24)])
                let yMin = G3Math.decodeOBCD(bytes[(cursor + 0x08 + 48)..<(cursor + 0x08 + 60)])
                let yMax = G3Math.decodeOBCD(bytes[(cursor + 0x08 + 60)..<(cursor + 0x08 + 72)])
                viewWindow = G3ViewWindow(xMin: xMin, xMax: xMax, yMin: yMin, yMax: yMax)
                cursor += 0x8C
            }
        }

        if isMultiFrame && cursor + 0x2C <= bytes.count {
            let ver = String(bytes: bytes[cursor..<(cursor + 4)], encoding: .ascii)
            if ver == "0100" {
                startTime = G3Math.decodeOBCD(bytes[(cursor + 0x14)..<(cursor + 0x14 + 12)])
                stepTime = G3Math.decodeOBCD(bytes[(cursor + 0x20)..<(cursor + 0x20 + 12)])
            }
        }

        return G3DecodedFile(
            url: sourceURL,
            isMultiFrame: isMultiFrame,
            width: w,
            height: h,
            frames: frames,
            viewWindow: viewWindow,
            startTime: startTime,
            stepTime: stepTime,
            rawFileSize: data.count
        )
    }

    public static func decompressZlib(_ source: Data, expectedSize: Int) throws -> Data {
        var stream = z_stream()
        let initRes = inflateInit_(&stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initRes == Z_OK else {
            throw G3FormatError.decompressionFailed(initRes)
        }
        defer { inflateEnd(&stream) }

        var dest = Data(count: expectedSize)
        let inflateRes: Int32 = source.withUnsafeBytes { srcBuf in
            dest.withUnsafeMutableBytes { dstBuf in
                stream.next_in = UnsafeMutablePointer<Bytef>(mutating: srcBuf.bindMemory(to: Bytef.self).baseAddress!)
                stream.avail_in = uInt(source.count)
                stream.next_out = dstBuf.bindMemory(to: Bytef.self).baseAddress!
                stream.avail_out = uInt(expectedSize)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard inflateRes == Z_STREAM_END || (inflateRes == Z_OK && Int(stream.total_out) == expectedSize) else {
            throw G3FormatError.decompressionFailed(inflateRes)
        }
        dest.count = Int(stream.total_out)
        return dest
    }

    public static func makeCGImageFromRGB565BottomUp(_ raw: Data, width: Int, height: Int) throws -> CGImage {
        let srcBytes = [UInt8](raw)
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        var srcIdx = 0

        for y in stride(from: height - 1, through: 0, by: -1) {
            let rowStart = y * width * 4
            for x in 0..<width {
                let hi = UInt16(srcBytes[srcIdx])
                let lo = UInt16(srcBytes[srcIdx + 1])
                let rgb = (hi << 8) | lo
                srcIdx += 2
                let r5 = UInt8((rgb >> 11) & 0x1F)
                let g6 = UInt8((rgb >> 5) & 0x3F)
                let b5 = UInt8(rgb & 0x1F)
                let p = rowStart + x * 4
                rgba[p] = (r5 << 3) | (r5 >> 2)
                rgba[p + 1] = (g6 << 2) | (g6 >> 4)
                rgba[p + 2] = (b5 << 3) | (b5 >> 2)
                rgba[p + 3] = 255
            }
        }

        let cfData = Data(rgba) as CFData
        guard let provider = CGDataProvider(data: cfData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: width * 4,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              )
        else {
            throw G3FormatError.bitmapCreationFailed
        }
        return cg
    }

    private static func readBE32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    private static func readBE16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }
}
