import AppKit
import CoreGraphics
import Foundation
import ImageIO

// Generates 100% original vector icons for G3 Studio and .g3p / .g3b documents.
let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let fm = FileManager.default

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

func drawAppIcon(ctx: CGContext, s: CGFloat) {
    let pad = s * 0.08
    let body = CGRect(x: pad, y: pad, width: s - 2 * pad, height: s - 2 * pad)
    let radius = s * 0.22

    // Drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.025), blur: s * 0.05, color: makeColor(0, 0, 0, 0.38))
    drawRoundedRect(ctx, rect: body, radius: radius)
    ctx.setFillColor(makeColor(0.09, 0.12, 0.19))
    ctx.fillPath()
    ctx.restoreGState()

    // Background gradient (deep midnight slate to ocean indigo)
    ctx.saveGState()
    drawRoundedRect(ctx, rect: body, radius: radius)
    ctx.clip()
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let grad = CGGradient(
        colorsSpace: cs,
        colors: [
            makeColor(0.11, 0.16, 0.27),
            makeColor(0.05, 0.08, 0.14)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])

    // Subtle glowing accent halo behind LCD
    let halo = CGGradient(
        colorsSpace: cs,
        colors: [makeColor(0.15, 0.62, 1.0, 0.32), makeColor(0.15, 0.62, 1.0, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(halo, startCenter: CGPoint(x: s * 0.5, y: s * 0.54), startRadius: 0,
                           endCenter: CGPoint(x: s * 0.5, y: s * 0.54), endRadius: s * 0.44, options: [])
    ctx.restoreGState()

    // Inner subtle rim
    drawRoundedRect(ctx, rect: body.insetBy(dx: s * 0.008, dy: s * 0.008), radius: radius)
    ctx.setStrokeColor(makeColor(0.45, 0.72, 1.0, 0.35))
    ctx.setLineWidth(max(1.0, s * 0.015))
    ctx.strokePath()

    // 2:1 Calculator LCD Screen (exact 384×192 proportion!)
    let lcdW = s * 0.68
    let lcdH = lcdW * 0.5
    let lcdRect = CGRect(x: (s - lcdW) / 2, y: s * 0.39, width: lcdW, height: lcdH)

    // LCD outer frame
    drawRoundedRect(ctx, rect: lcdRect.insetBy(dx: -s * 0.025, dy: -s * 0.025), radius: s * 0.05)
    ctx.setFillColor(makeColor(0.03, 0.04, 0.07))
    ctx.fillPath()
    drawRoundedRect(ctx, rect: lcdRect.insetBy(dx: -s * 0.025, dy: -s * 0.025), radius: s * 0.05)
    ctx.setStrokeColor(makeColor(0.32, 0.62, 0.96, 0.65))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()

    // LCD screen gradient (bright vibrant sky/teal graph canvas)
    ctx.saveGState()
    drawRoundedRect(ctx, rect: lcdRect, radius: s * 0.025)
    ctx.clip()
    let lcdGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            makeColor(0.88, 0.96, 1.0),
            makeColor(0.68, 0.87, 0.99)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(lcdGrad, start: CGPoint(x: lcdRect.minX, y: lcdRect.maxY),
                           end: CGPoint(x: lcdRect.maxX, y: lcdRect.minY), options: [])

    // Subtle LCD pixel grid
    ctx.setStrokeColor(makeColor(0.08, 0.25, 0.45, 0.14))
    ctx.setLineWidth(max(0.5, s * 0.004))
    for i in 1..<8 {
        let gx = lcdRect.minX + lcdRect.width * CGFloat(i) / 8.0
        ctx.move(to: CGPoint(x: gx, y: lcdRect.minY))
        ctx.addLine(to: CGPoint(x: gx, y: lcdRect.maxY))
    }
    for j in 1..<4 {
        let gy = lcdRect.minY + lcdRect.height * CGFloat(j) / 4.0
        ctx.move(to: CGPoint(x: lcdRect.minX, y: gy))
        ctx.addLine(to: CGPoint(x: lcdRect.maxX, y: gy))
    }
    ctx.strokePath()

    // Mountain / picture silhouette + sun (representing Picture Plot!)
    ctx.setFillColor(makeColor(0.10, 0.42, 0.78, 0.85))
    ctx.move(to: CGPoint(x: lcdRect.minX, y: lcdRect.minY))
    ctx.addLine(to: CGPoint(x: lcdRect.minX + lcdRect.width * 0.26, y: lcdRect.minY + lcdRect.height * 0.56))
    ctx.addLine(to: CGPoint(x: lcdRect.minX + lcdRect.width * 0.48, y: lcdRect.minY + lcdRect.height * 0.25))
    ctx.addLine(to: CGPoint(x: lcdRect.minX + lcdRect.width * 0.74, y: lcdRect.minY + lcdRect.height * 0.68))
    ctx.addLine(to: CGPoint(x: lcdRect.maxX, y: lcdRect.minY + lcdRect.height * 0.22))
    ctx.addLine(to: CGPoint(x: lcdRect.maxX, y: lcdRect.minY))
    ctx.closePath()
    ctx.fillPath()

    // Orange parabola curve overlaid on top (Picture Plot vibe!)
    ctx.setStrokeColor(makeColor(0.98, 0.43, 0.14, 1.0))
    ctx.setLineWidth(max(1.5, s * 0.024))
    ctx.setLineCap(.round)
    let steps = 40
    for k in 0...steps {
        let t = CGFloat(k) / CGFloat(steps) // 0..1
        let xNorm = (t - 0.5) * 2.0 // -1..1
        let yNorm = 0.82 - 0.72 * xNorm * xNorm
        let px = lcdRect.minX + t * lcdRect.width
        let py = lcdRect.minY + yNorm * lcdRect.height
        if k == 0 { ctx.move(to: CGPoint(x: px, y: py)) }
        else { ctx.addLine(to: CGPoint(x: px, y: py)) }
    }
    ctx.strokePath()
    ctx.restoreGState()

    // Three sleek pill keys beneath the screen (suggesting graphing calculator)
    let keyW = s * 0.16
    let keyH = s * 0.065
    let keyY = s * 0.22
    let gap = s * 0.05
    let startX = (s - (3 * keyW + 2 * gap)) / 2
    let keyColors = [
        makeColor(0.20, 0.55, 0.95),
        makeColor(0.96, 0.48, 0.18),
        makeColor(0.24, 0.72, 0.62)
    ]
    for i in 0..<3 {
        let kr = CGRect(x: startX + CGFloat(i) * (keyW + gap), y: keyY, width: keyW, height: keyH)
        drawRoundedRect(ctx, rect: kr, radius: keyH / 2)
        ctx.setFillColor(keyColors[i])
        ctx.fillPath()
    }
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

    // Mini 2:1 picture card(s)
    let cardW = docW * 0.72
    let cardH = cardW * 0.5
    let cx = docX + (docW - cardW) / 2
    let cy = docY + docH * 0.48
    if multi {
        drawRoundedRect(ctx, rect: CGRect(x: cx + s * 0.03, y: cy + s * 0.04, width: cardW, height: cardH), radius: s * 0.025)
        ctx.setFillColor(makeColor(0.78, 0.84, 0.94))
        ctx.fillPath()
    }
    let mainCard = CGRect(x: cx, y: cy, width: cardW, height: cardH)
    drawRoundedRect(ctx, rect: mainCard, radius: s * 0.025)
    ctx.setFillColor(accent)
    ctx.fillPath()

    // Tiny curve inside card
    ctx.setStrokeColor(makeColor(1, 1, 1, 0.92))
    ctx.setLineWidth(max(1.0, s * 0.02))
    ctx.move(to: CGPoint(x: mainCard.minX + cardW * 0.14, y: mainCard.minY + cardH * 0.25))
    ctx.addQuadCurve(
        to: CGPoint(x: mainCard.maxX - cardW * 0.14, y: mainCard.minY + cardH * 0.25),
        control: CGPoint(x: mainCard.midX, y: mainCard.maxY + cardH * 0.12)
    )
    ctx.strokePath()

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

func writeICNS(name: String, savePreviewPNG: Bool = false, drawBlock: (CGContext, CGFloat) -> Void) throws {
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
        if savePreviewPNG && tag == "ic09" {
            try png.write(to: outDir.appendingPathComponent("\(name)_preview.png"))
        }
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

try writeICNS(name: "G3Studio", savePreviewPNG: true) { ctx, s in drawAppIcon(ctx: ctx, s: s) }
try writeICNS(name: "g3p_doc") { ctx, s in
    drawDocumentIcon(ctx: ctx, s: s, label: "G3P", accent: makeColor(0.14, 0.50, 0.90), multi: false)
}
try writeICNS(name: "g3b_doc") { ctx, s in
    drawDocumentIcon(ctx: ctx, s: s, label: "G3B", accent: makeColor(0.92, 0.42, 0.14), multi: true)
}
