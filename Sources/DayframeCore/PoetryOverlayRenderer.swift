import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum PoetryRenderError: LocalizedError, Sendable {
    case failedToLoadSourceImage
    case failedToCreateContext
    case failedToEncodeImage

    public var errorDescription: String? {
        switch self {
        case .failedToLoadSourceImage:
            return "无法读取原始壁纸图像。"
        case .failedToCreateContext:
            return "无法创建诗词排版画布。"
        case .failedToEncodeImage:
            return "无法导出叠加诗词后的壁纸图像。"
        }
    }
}

public enum PoetryOverlayRenderer {
    public static func render(sourceImageURL: URL, quote: PoetryQuote) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(sourceImageURL as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            throw PoetryRenderError.failedToLoadSourceImage
        }

        let width = cgImage.width
        let height = cgImage.height
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw PoetryRenderError.failedToCreateContext
        }

        let w = CGFloat(width)
        let h = CGFloat(height)
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Subtle bottom-up scrim so light landscapes remain legible while upper 62% stays untouched.
        let gradColors = [
            CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.56),
            CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.18),
            CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.0),
        ] as CFArray
        let locations: [CGFloat] = [0.0, 0.58, 1.0]
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: locations) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: h * 0.38),
                options: []
            )
        }

        let leftMargin = w * 0.06
        let bottomMargin = h * 0.115
        let maxTextWidth = w * 0.72

        var quoteFontSize = max(24.0, h * 0.038)
        let sourceFontSize = max(14.0, h * 0.0185)

        let quoteFontForSize: (CGFloat) -> NSFont = { size in
            NSFont(name: "STKaiti", size: size)
                ?? NSFont(name: "STSong", size: size)
                ?? NSFont(name: "PingFangSC-Regular", size: size)
                ?? NSFont.systemFont(ofSize: size, weight: .medium)
        }

        let sourceFont = NSFont(name: "STSong", size: sourceFontSize)
            ?? NSFont(name: "PingFangSC-Light", size: sourceFontSize)
            ?? NSFont.systemFont(ofSize: sourceFontSize)

        var quoteFont = quoteFontForSize(quoteFontSize)
        var quoteAttrs = makeTextAttributes(
            font: quoteFont,
            color: NSColor(srgbRed: 0.973, green: 0.961, blue: 0.933, alpha: 0.96),
            kern: quoteFontSize * 0.10,
            shadowBlur: quoteFontSize * 0.18,
            shadowOffsetY: -max(2.0, h * 0.0015),
            shadowAlpha: 0.50
        )

        let widestLineWidth = quote.lines
            .map { NSAttributedString(string: $0, attributes: quoteAttrs).size().width }
            .max() ?? 0
        if widestLineWidth > maxTextWidth && widestLineWidth > 0 {
            quoteFontSize = max(18.0, quoteFontSize * (maxTextWidth / widestLineWidth))
            quoteFont = quoteFontForSize(quoteFontSize)
            quoteAttrs = makeTextAttributes(
                font: quoteFont,
                color: NSColor(srgbRed: 0.973, green: 0.961, blue: 0.933, alpha: 0.96),
                kern: quoteFontSize * 0.10,
                shadowBlur: quoteFontSize * 0.18,
                shadowOffsetY: -max(2.0, h * 0.0015),
                shadowAlpha: 0.50
            )
        }

        let sourceText = "《\(quote.source)》"
        let sourceAttrs = makeTextAttributes(
            font: sourceFont,
            color: NSColor(srgbRed: 0.918, green: 0.890, blue: 0.835, alpha: 0.90),
            kern: sourceFontSize * 0.08,
            shadowBlur: sourceFontSize * 0.22,
            shadowOffsetY: -max(1.5, h * 0.001),
            shadowAlpha: 0.52
        )

        let sourceAttrString = NSAttributedString(string: sourceText, attributes: sourceAttrs)
        let sourceSize = sourceAttrString.size()
        let barWidth = sourceFontSize * 1.15
        let barHeight = max(2.0, sourceFontSize * 0.095)
        let barGap = sourceFontSize * 0.55

        // Draw bottom-up in unflipped CoreGraphics coordinates (y=0 at bottom).
        let barY = bottomMargin + (sourceSize.height - barHeight) / 2.0
        ctx.saveGState()
        ctx.setFillColor(CGColor(srgbRed: 0.784, green: 0.243, blue: 0.169, alpha: 0.95))
        let barRect = CGRect(x: leftMargin, y: barY, width: barWidth, height: barHeight)
        ctx.fill(barRect)
        ctx.restoreGState()

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        sourceAttrString.draw(at: NSPoint(x: leftMargin + barWidth + barGap, y: bottomMargin))

        var currentY = bottomMargin + sourceSize.height + quoteFontSize * 0.50
        let lineSpacing = quoteFontSize * 0.26
        for line in quote.lines.reversed() {
            let attrLine = NSAttributedString(string: line, attributes: quoteAttrs)
            let lineSize = attrLine.size()
            attrLine.draw(at: NSPoint(x: leftMargin, y: currentY))
            currentY += lineSize.height + lineSpacing
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let outImage = ctx.makeImage() else {
            throw PoetryRenderError.failedToCreateContext
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw PoetryRenderError.failedToEncodeImage
        }
        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.92,
        ]
        CGImageDestinationAddImage(dest, outImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw PoetryRenderError.failedToEncodeImage
        }
        return mutableData as Data
    }

    private static func makeTextAttributes(
        font: NSFont,
        color: NSColor,
        kern: CGFloat,
        shadowBlur: CGFloat,
        shadowOffsetY: CGFloat,
        shadowAlpha: CGFloat
    ) -> [NSAttributedString.Key: Any] {
        let shadow = NSShadow()
        shadow.shadowBlurRadius = shadowBlur
        shadow.shadowOffset = NSSize(width: 0, height: shadowOffsetY)
        shadow.shadowColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: shadowAlpha)
        return [
            .font: font,
            .foregroundColor: color,
            .kern: kern,
            .shadow: shadow,
        ]
    }
}
