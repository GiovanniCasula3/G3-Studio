import AppKit
import CoreGraphics
import Foundation
import SwiftUI

public struct TextNoteOptions: Equatable, Sendable {
    public var title: String = ""
    public var body: String = ""
    public var fontSize: Double = 22.0       // in 768×384 coordinates (11px logical on 384×192)
    public var isBold: Bool = false
    public var isDarkTheme: Bool = false
    public var isMonospaced: Bool = false
    public var maxPages: Int = 30

    public init() {}
}

public enum TextNoteGenerator {
    public static let renderWidth = 768
    public static let renderHeight = 384
    public static let mathSymbols: [String] = [
        "∫", "∑", "∏", "√", "π", "∞", "≤", "≥", "≠", "≈",
        "±", "×", "÷", "Δ", "θ", "λ", "μ", "σ", "α", "β",
        "γ", "∂", "→", "⇒", "∈", "∀", "∃", "²", "³", "°"
    ]

    /// Wraps and paginates arbitrary notes/formulas into crisp 768×384 CGImages (scaled cleanly to 384×192).
    public static func renderSlides(options: TextNoteOptions) -> [CGImage] {
        let paddingX: CGFloat = 24
        let paddingY: CGFloat = 20
        let contentW = CGFloat(renderWidth) - paddingX * 2
        let contentH = CGFloat(renderHeight) - paddingY * 2

        let fgColor: NSColor = options.isDarkTheme ? .white : .black
        let bgColor: CGColor = options.isDarkTheme
            ? CGColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1)
            : CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        let accentColor: NSColor = options.isDarkTheme
            ? NSColor(red: 0.45, green: 0.78, blue: 1.0, alpha: 1)
            : NSColor(red: 0.08, green: 0.36, blue: 0.76, alpha: 1)

        let bodyFontSize = CGFloat(max(14, min(48, options.fontSize)))
        let bodyFont: NSFont
        if options.isMonospaced {
            bodyFont = NSFont.monospacedSystemFont(ofSize: bodyFontSize, weight: options.isBold ? .bold : .regular)
        } else {
            bodyFont = NSFont.systemFont(ofSize: bodyFontSize, weight: options.isBold ? .bold : .regular)
        }
        let titleFont = NSFont.systemFont(ofSize: bodyFontSize + 4, weight: .heavy)

        let lineHeight = ceil(bodyFontSize * 1.28)
        let headerReserved: CGFloat = options.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : (ceil((bodyFontSize + 4) * 1.45) + 6)
        let maxLinesFirst = max(1, Int(floor((contentH - headerReserved) / lineHeight)))
        let maxLinesNext = max(1, Int(floor(contentH / lineHeight)))

        let wrappedLines = wrapText(options.body, font: bodyFont, maxWidth: contentW)
        var pages: [[String]] = []
        var cursor = 0
        while cursor < wrappedLines.count && pages.count < options.maxPages {
            let limit = pages.isEmpty ? maxLinesFirst : maxLinesNext
            let end = min(wrappedLines.count, cursor + limit)
            pages.append(Array(wrappedLines[cursor..<end]))
            cursor = end
        }
        if pages.isEmpty {
            pages = [[""]]
        }

        var slides: [CGImage] = []
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont,
            .foregroundColor: fgColor
        ]
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: accentColor
        ]
        let pageNumAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 16, weight: .bold),
            .foregroundColor: accentColor.withAlphaComponent(0.75)
        ]

        for (pageIdx, lines) in pages.enumerated() {
            guard let ctx = CGContext(
                data: nil,
                width: renderWidth,
                height: renderHeight,
                bitsPerComponent: 8,
                bytesPerRow: renderWidth * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }

            ctx.setFillColor(bgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: renderWidth, height: renderHeight))

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

            var y: CGFloat = paddingY
            if pageIdx == 0 && !options.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let tStr = NSString(string: options.title)
                tStr.draw(at: CGPoint(x: paddingX, y: y), withAttributes: titleAttrs)
                y += ceil((bodyFontSize + 4) * 1.25)

                ctx.setStrokeColor(accentColor.cgColor.copy(alpha: 0.55)!)
                ctx.setLineWidth(2.0)
                ctx.move(to: CGPoint(x: paddingX, y: y))
                ctx.addLine(to: CGPoint(x: CGFloat(renderWidth) - paddingX, y: y))
                ctx.strokePath()
                y += 10
            }

            for line in lines {
                NSString(string: line).draw(at: CGPoint(x: paddingX, y: y), withAttributes: bodyAttrs)
                y += lineHeight
            }

            if pages.count > 1 {
                let badge = NSString(string: "\(pageIdx + 1)/\(pages.count)")
                let sz = badge.size(withAttributes: pageNumAttrs)
                badge.draw(
                    at: CGPoint(x: CGFloat(renderWidth) - paddingX - sz.width,
                                y: CGFloat(renderHeight) - sz.height - 8),
                    withAttributes: pageNumAttrs
                )
            }

            NSGraphicsContext.restoreGraphicsState()

            if let img = ctx.makeImage() {
                slides.append(img)
            }
        }
        return slides
    }

    private static func wrapText(_ text: String, font: NSFont, maxWidth: CGFloat) -> [String] {
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        var output: [String] = []
        let paragraphs = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")

        for para in paragraphs {
            if para.isEmpty {
                output.append("")
                continue
            }
            let words = para.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            var current = ""
            for word in words {
                let candidate = current.isEmpty ? word : "\(current) \(word)"
                let width = NSString(string: candidate).size(withAttributes: attrs).width
                if width <= maxWidth || current.isEmpty {
                    current = candidate
                } else {
                    output.append(current)
                    current = word
                }
            }
            if !current.isEmpty {
                output.append(current)
            }
        }
        return output
    }
}
