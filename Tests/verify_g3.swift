import CoreGraphics
import Foundation

func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
    if actual != expected {
        fputs("FAIL: \(message)\n  actual:   \(actual)\n  expected: \(expected)\n", stderr)
        exit(1)
    }
}

func assertNear(_ actual: Double, _ expected: Double, tol: Double = 1e-10, _ message: String) {
    if abs(actual - expected) > tol {
        fputs("FAIL: \(message)\n  actual:   \(actual)\n  expected: \(expected)\n", stderr)
        exit(1)
    }
}

func makeTestImage(width: Int = 384, height: Int = 192, topLeftColor: (UInt8, UInt8, UInt8), bottomRightColor: (UInt8, UInt8, UInt8)) -> CGImage {
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let p = (y * width + x) * 4
            let isTop = y < height / 2
            let isLeft = x < width / 2
            if isTop && isLeft {
                rgba[p] = topLeftColor.0; rgba[p + 1] = topLeftColor.1; rgba[p + 2] = topLeftColor.2; rgba[p + 3] = 255
            } else if !isTop && !isLeft {
                rgba[p] = bottomRightColor.0; rgba[p + 1] = bottomRightColor.1; rgba[p + 2] = bottomRightColor.2; rgba[p + 3] = 255
            } else if isTop {
                rgba[p] = 0; rgba[p + 1] = 255; rgba[p + 2] = 0; rgba[p + 3] = 255 // green
            } else {
                rgba[p] = 255; rgba[p + 1] = 255; rgba[p + 2] = 0; rgba[p + 3] = 255 // yellow
            }
        }
    }
    let cfData = Data(rgba) as CFData
    let provider = CGDataProvider(data: cfData)!
    return CGImage(
        width: width, height: height,
        bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
    )!
}

@main
struct VerifyG3 {
    static func main() throws {
        print("1. Checking OBCD encoding/decoding against CASIO's Cal_setn_OBC / Cal_cp2t_OBCD...")
        // Exact byte verification for 0.0
        assertEqual(G3Math.encodeOBCD(0.0), [UInt8](repeating: 0, count: 12), "OBCD(0.0)")
        // Exact byte verification for 1.0 (from disassembly: obcd[0]=1, obcd[10]=0, obcd[11]=0x10 -> out=[0x10, 0x01, 0...])
        assertEqual(G3Math.encodeOBCD(1.0), [0x10, 0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], "OBCD(1.0)")
        // Exact byte verification for 10.0 (from Cal_setn_OBC(10): obcd[0]=1, obcd[10]=1, obcd[11]=0x10 -> out=[0x10, 0x11, 0...])
        assertEqual(G3Math.encodeOBCD(10.0), [0x10, 0x11, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], "OBCD(10.0)")
        // Exact byte verification for 0.1 (e=999 -> obcd[11]=0x09, obcd[10]=0x99 -> out=[0x09, 0x91, 0...])
        assertEqual(G3Math.encodeOBCD(0.1), [0x09, 0x91, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], "OBCD(0.1)")
        // Exact byte verification for -6.3 (neg, exp=0 -> out=[0x60, 0x06, 0x30, 0...])
        assertEqual(G3Math.encodeOBCD(-6.3), [0x60, 0x06, 0x30, 0, 0, 0, 0, 0, 0, 0, 0, 0], "OBCD(-6.3)")

        let testDoubles: [Double] = [0.0, 1.0, -1.0, 10.0, -6.3, 6.3, -3.1, 3.1, 0.1, 0.01, 0.001, 100.0, 1000.0, 6.2831853071796, 0.062831853071796, 12.6 / 378.0]
        for v in testDoubles {
            let enc = G3Math.encodeOBCD(v)
            let dec = G3Math.decodeOBCD(enc[...])
            assertNear(dec, v, tol: max(1e-12, abs(v) * 1e-12), "OBCD round-trip for \(v)")
        }
        print("   PASS: OBCD exact bytes and round-trip verified.")

        print("2. Checking GetScale & marume...")
        assertEqual(G3Math.getScale(0.0005), 0.0001, "getScale 0.0005")
        assertEqual(G3Math.getScale(0.005), 0.001, "getScale 0.005")
        assertEqual(G3Math.getScale(0.05), 0.01, "getScale 0.05")
        assertEqual(G3Math.getScale(0.5), 0.1, "getScale 0.5")
        assertEqual(G3Math.getScale(6.2), 1.0, "getScale 6.2")
        assertEqual(G3Math.getScale(12.6), 10.0, "getScale 12.6")
        assertEqual(G3Math.getScale(120.0), 100.0, "getScale 120")
        assertNear(G3Math.marume(1.999999), 2.0, "marume 1.999999")
        assertNear(G3Math.marume(-6.299999), -6.3, "marume -6.299999")
        print("   PASS: GetScale and marume verified.")

        print("3. Encoding & decoding single-frame G3P...")
        let img1 = makeTestImage(topLeftColor: (255, 0, 0), bottomRightColor: (0, 0, 255))
        let vw = G3ViewWindow(xMin: -6.3, xMax: 6.3, yMin: -3.1, yMax: 3.1)
        let g3pData = try G3FormatEncoder.encodeG3P(image: img1, viewWindow: vw)
        let g3pBytes = [UInt8](g3pData)

        // Verify inverted USBPower magic and file type byte 0x82
        let unmasked = g3pBytes[0..<32].map { ~$0 }
        assertEqual(String(bytes: unmasked[0..<8], encoding: .ascii), "USBPower", "G3P USBPower magic")
        assertEqual(g3pBytes[0x08], 0x82, "G3P inverted type byte 0x82")
        let storedSize = (UInt32(unmasked[0x10]) << 24) | (UInt32(unmasked[0x11]) << 16) | (UInt32(unmasked[0x12]) << 8) | UInt32(unmasked[0x13])
        assertEqual(Int(storedSize), g3pData.count, "G3P header total size matches actual file size")
        assertEqual(String(bytes: g3pBytes[0x20..<0x22], encoding: .ascii), "CP", "G3P body magic CP")
        assertEqual(String(bytes: g3pBytes[0x26..<0x2B], encoding: .ascii), "Ly755", "G3P product ID Ly755")
        assertEqual(g3pBytes[0x36], 0x00, "G3P type flag hi")
        assertEqual(g3pBytes[0x37], 0x09, "G3P type flag lo")
        assertEqual(g3pBytes[0xC2], 0x01, "G3P width hi (384)")
        assertEqual(g3pBytes[0xC3], 0x80, "G3P width lo (384)")
        assertEqual(g3pBytes[0xC4], 0x00, "G3P height hi (192)")
        assertEqual(g3pBytes[0xC5], 0xC0, "G3P height lo (192)")
        assertEqual(g3pBytes[0xC6], 0x00, "G3P bpp hi (16)")
        assertEqual(g3pBytes[0xC7], 0x10, "G3P bpp lo (16)")

        let decodedG3P = try G3FormatDecoder.decode(data: g3pData)
        assertEqual(decodedG3P.isMultiFrame, false, "Decoded G3P isMultiFrame")
        assertEqual(decodedG3P.width, 384, "Decoded G3P width")
        assertEqual(decodedG3P.height, 192, "Decoded G3P height")
        assertEqual(decodedG3P.frames.count, 1, "Decoded G3P frame count")
        assertNear(decodedG3P.viewWindow?.xMin ?? 0, -6.3, "Decoded G3P xMin")
        assertNear(decodedG3P.viewWindow?.xMax ?? 0, 6.3, "Decoded G3P xMax")
        assertNear(decodedG3P.viewWindow?.yMin ?? 0, -3.1, "Decoded G3P yMin")
        assertNear(decodedG3P.viewWindow?.yMax ?? 0, 3.1, "Decoded G3P yMax")

        // Verify top-left pixel is red and bottom-right pixel is blue (proving bottom-up orientation round-trip!)
        let dImg = decodedG3P.frames[0]
        var buf = [UInt8](repeating: 0, count: 384 * 192 * 4)
        let ctx = CGContext(
            data: &buf, width: 384, height: 192, bitsPerComponent: 8, bytesPerRow: 384 * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.draw(dImg, in: CGRect(x: 0, y: 0, width: 384, height: 192))
        // Row 0 = top (red)
        assertEqual(buf[0] > 240 && buf[1] < 10 && buf[2] < 10, true, "G3P top-left pixel is red")
        // Row 191, Col 383 = bottom-right (blue)
        let br = (191 * 384 + 383) * 4
        assertEqual(buf[br] < 10 && buf[br + 1] < 10 && buf[br + 2] > 240, true, "G3P bottom-right pixel is blue")
        // Verify raw bottom-up RGB565 stream itself starts with blue/yellow (row 0 = bottom)
        let rawRGB565 = try G3FormatEncoder.makeRGB565BottomUp(from: img1)
        let rawBytes = [UInt8](rawRGB565)
        // bottom-right pixel in bottom-up stream is at row 0, col 383 -> offset 383*2
        let brWord = (UInt16(rawBytes[383 * 2]) << 8) | UInt16(rawBytes[383 * 2 + 1])
        assertEqual(brWord, 0x001F, "Raw bottom-up row 0 col 383 is pure blue RGB565 (0x001F)")
        // top-left pixel in bottom-up stream is at row 191, col 0 -> offset 191*384*2
        let tlOff = 191 * 384 * 2
        let tlWord = (UInt16(rawBytes[tlOff]) << 8) | UInt16(rawBytes[tlOff + 1])
        assertEqual(tlWord, 0xF800, "Raw bottom-up row 191 col 0 is pure red RGB565 (0xF800)")
        print("   PASS: G3P header, size, RGB565, bottom-up order, and View Window verified.")

        print("4. Encoding & decoding multi-frame G3B (3 frames)...")
        let img2 = makeTestImage(topLeftColor: (0, 0, 255), bottomRightColor: (255, 0, 0))
        let img3 = makeTestImage(topLeftColor: (0, 255, 0), bottomRightColor: (255, 0, 255))
        let g3bData = try G3FormatEncoder.encodeG3B(
            images: [img1, img2, img3],
            viewWindow: vw,
            startTime: 0.5,
            stepTime: 1.25
        )
        let g3bBytes = [UInt8](g3bData)
        let unmaskedB = g3bBytes[0..<32].map { ~$0 }
        let storedSizeB = (UInt32(unmaskedB[0x10]) << 24) | (UInt32(unmaskedB[0x11]) << 16) | (UInt32(unmaskedB[0x12]) << 8) | UInt32(unmaskedB[0x13])
        assertEqual(Int(storedSizeB), g3bData.count, "G3B header total size matches actual file size")
        assertEqual(g3bBytes[0x36], 0x00, "G3B type flag hi")
        assertEqual(g3bBytes[0x37], 0x92, "G3B type flag lo")
        assertEqual(g3bBytes[0xC0], 0x01, "G3B width hi (384)")
        assertEqual(g3bBytes[0xC1], 0x80, "G3B width lo (384)")
        assertEqual(g3bBytes[0xC2], 0x00, "G3B height hi (192)")
        assertEqual(g3bBytes[0xC3], 0xC0, "G3B height lo (192)")
        assertEqual(g3bBytes[0xC4], 0x00, "G3B frame count hi (3)")
        assertEqual(g3bBytes[0xC5], 0x03, "G3B frame count lo (3)")

        let decodedG3B = try G3FormatDecoder.decode(data: g3bData)
        assertEqual(decodedG3B.isMultiFrame, true, "Decoded G3B isMultiFrame")
        assertEqual(decodedG3B.frames.count, 3, "Decoded G3B frame count")
        assertNear(decodedG3B.startTime ?? -1, 0.5, "Decoded G3B startTime")
        assertNear(decodedG3B.stepTime ?? -1, 1.25, "Decoded G3B stepTime")
        print("   PASS: G3B header, size, 3-frame payload, and PGTime trailer verified.")

        print("ALL VERIFICATION CHECKS PASSED (G3P: \(g3pData.count) B, G3B: \(g3bData.count) B).")
    }
}
