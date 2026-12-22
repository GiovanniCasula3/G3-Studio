import AppKit
import CoreGraphics
import Foundation
import ImageIO

// Generates Finder icons for .g3p and .g3b using the bundled app icon.
let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let appIconURL = outDir.appendingPathComponent("G3Studio.icns")
guard let iconSource = CGImageSourceCreateWithURL(appIconURL as CFURL, nil),
      let appIcon = (0..<CGImageSourceGetCount(iconSource))
          .compactMap({ CGImageSourceCreateImageAtIndex(iconSource, $0, nil) })
          .max(by: { $0.width < $1.width })
else {
    throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: appIconURL])
}

func makeColor(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, a])!
}

func renderIcon(size: Int, dpi: Int, drawBlock: (CGContext, CGFloat) -> Void) -> Data {
    let s = CGFloat(size)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    drawBlock(ctx, s)
    let cg = ctx.makeImage()!
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil)!
    let props: [CFString: Any] = [
        kCGImagePropertyDPIWidth: dpi,
        kCGImagePropertyDPIHeight: dpi
    ]
    CGImageDestinationAddImage(dest, cg, props as CFDictionary)
    CGImageDestinationFinalize(dest)
    return data as Data
}

func drawRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(path)
}

func drawDocumentIcon(ctx: CGContext, s: CGFloat, label: String, accent: CGColor, multi: Bool) {
    let docX = s * 0.17
    let docY = s * 0.08
    let docW = s * 0.66
    let docH = s * 0.84
    let r = s * 0.07

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.04, color: makeColor(0, 0, 0, 0.30))
    drawRoundedRect(ctx, rect: CGRect(x: docX, y: docY, width: docW, height: docH), radius: r)
    ctx.setFillColor(makeColor(0.97, 0.98, 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    drawRoundedRect(ctx, rect: CGRect(x: docX, y: docY, width: docW, height: docH), radius: r)
    ctx.setStrokeColor(makeColor(0.75, 0.80, 0.88))
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.strokePath()

    let iconSize = docW * 0.72
    let iconRect = CGRect(x: docX + (docW - iconSize) / 2, y: docY + docH * 0.42,
                          width: iconSize, height: iconSize)
    if multi {
        drawRoundedRect(ctx, rect: iconRect.offsetBy(dx: s * 0.05, dy: s * 0.04)
            .insetBy(dx: s * 0.025, dy: s * 0.025), radius: s * 0.075)
        ctx.setFillColor(makeColor(0.78, 0.84, 0.94))
        ctx.fillPath()
    }
    ctx.interpolationQuality = .high
    ctx.draw(appIcon, in: iconRect)

    // Extension badge
    let badge = CGRect(x: docX + docW * 0.14, y: docY + docH * 0.13, width: docW * 0.72, height: docH * 0.21)
    drawRoundedRect(ctx, rect: badge, radius: s * 0.03)
    ctx.setFillColor(accent)
    ctx.fillPath()

    if s >= 32 {
        let fontSize = s * 0.13
        let font = NSFont.systemFont(ofSize: fontSize, weight: .heavy)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let nsStr = NSString(string: label)
        let textSize = nsStr.size(withAttributes: attrs)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        nsStr.draw(
            at: CGPoint(x: badge.midX - textSize.width / 2, y: badge.midY - textSize.height / 2),
            withAttributes: attrs
        )
        NSGraphicsContext.restoreGraphicsState()
    }
}

func appendBE32(_ value: UInt32, to data: inout Data) {
    data.append(UInt8((value >> 24) & 0xFF))
    data.append(UInt8((value >> 16) & 0xFF))
    data.append(UInt8((value >> 8) & 0xFF))
    data.append(UInt8(value & 0xFF))
}

func writeICNS(name: String, drawBlock: (CGContext, CGFloat) -> Void) throws {
    // Modern PNG-based Apple .icns OSType table (supported on macOS 10.7+)
    let entries: [(String, Int, Int)] = [
        ("icp4", 16, 72),
        ("ic11", 32, 144),
        ("icp5", 32, 72),
        ("ic12", 64, 144),
        ("icp6", 64, 72),
        ("ic07", 128, 72),
        ("ic13", 256, 144),
        ("ic08", 256, 72),
        ("ic14", 512, 144),
        ("ic09", 512, 72),
        ("ic10", 1024, 144)
    ]

    var body = Data()
    for (tag, px, dpi) in entries {
        let png = renderIcon(size: px, dpi: dpi, drawBlock: drawBlock)
        body.append(contentsOf: tag.utf8)
        appendBE32(UInt32(8 + png.count), to: &body)
        body.append(png)
    }

    var icns = Data()
    icns.append(contentsOf: "icns".utf8)
    appendBE32(UInt32(8 + body.count), to: &icns)
    icns.append(body)

    let icnsURL = outDir.appendingPathComponent("\(name).icns")
    try icns.write(to: icnsURL)
    print("Generated \(icnsURL.path) (\(icns.count) bytes)")
}

try writeICNS(name: "g3p_doc") { ctx, s in
    drawDocumentIcon(ctx: ctx, s: s, label: "G3P", accent: makeColor(0.14, 0.50, 0.90), multi: false)
}
try writeICNS(name: "g3b_doc") { ctx, s in
    drawDocumentIcon(ctx: ctx, s: s, label: "G3B", accent: makeColor(0.92, 0.42, 0.14), multi: true)
}
