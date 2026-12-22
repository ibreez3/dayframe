import CoreGraphics
import CoreText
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

        let quoteColor = CGColor(srgbRed: 0.973, green: 0.961, blue: 0.933, alpha: 0.96)
        let sourceColor = CGColor(srgbRed: 0.918, green: 0.890, blue: 0.835, alpha: 0.90)

        var quoteFont = makeCTFont(candidates: ["STKaiti", "STSong", "PingFangSC-Regular"], size: quoteFontSize)
        var quoteCTLines = quote.lines.map {
            makeCTLine(text: $0, font: quoteFont, color: quoteColor, kern: quoteFontSize * 0.10)
        }

        let widestWidth = quoteCTLines.map { lineBounds($0).width }.max() ?? 0
        if widestWidth > maxTextWidth && widestWidth > 0 {
            quoteFontSize = max(18.0, quoteFontSize * (maxTextWidth / widestWidth))
            quoteFont = makeCTFont(candidates: ["STKaiti", "STSong", "PingFangSC-Regular"], size: quoteFontSize)
            quoteCTLines = quote.lines.map {
                makeCTLine(text: $0, font: quoteFont, color: quoteColor, kern: quoteFontSize * 0.10)
            }
        }

        let sourceFont = makeCTFont(candidates: ["STSong", "PingFangSC-Light", "PingFangSC-Regular"], size: sourceFontSize)
        let sourceCTLine = makeCTLine(
            text: "《\(quote.source)》",
            font: sourceFont,
            color: sourceColor,
            kern: sourceFontSize * 0.08
        )
        let sourceMetrics = lineMetrics(sourceCTLine)
        let barWidth = sourceFontSize * 1.15
        let barHeight = max(2.0, sourceFontSize * 0.095)
        let barGap = sourceFontSize * 0.55

        ctx.textMatrix = .identity

        // Cinnabar-red accent bar beside source attribution
        let sourceBaselineY = bottomMargin + sourceMetrics.descent
        let sourceMidY = bottomMargin + (sourceMetrics.ascent + sourceMetrics.descent) / 2.0
        ctx.saveGState()
        ctx.setFillColor(CGColor(srgbRed: 0.784, green: 0.243, blue: 0.169, alpha: 0.95))
        ctx.fill(CGRect(x: leftMargin, y: sourceMidY - barHeight / 2.0, width: barWidth, height: barHeight))
        ctx.restoreGState()

        // Source text
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -max(1.5, h * 0.001)),
            blur: sourceFontSize * 0.22,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.52)
        )
        ctx.textPosition = CGPoint(x: leftMargin + barWidth + barGap, y: sourceBaselineY)
        CTLineDraw(sourceCTLine, ctx)
        ctx.restoreGState()

        // Quote lines stacked bottom-up
        var currentBottomY = bottomMargin + sourceMetrics.height + quoteFontSize * 0.50
        let lineSpacing = quoteFontSize * 0.26
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -max(2.0, h * 0.0015)),
            blur: quoteFontSize * 0.18,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.50)
        )
        for line in quoteCTLines.reversed() {
            let metrics = lineMetrics(line)
            ctx.textPosition = CGPoint(x: leftMargin, y: currentBottomY + metrics.descent)
            CTLineDraw(line, ctx)
            currentBottomY += metrics.height + lineSpacing
        }
        ctx.restoreGState()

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

    private static func makeCTFont(candidates: [String], size: CGFloat) -> CTFont {
        // Resolve against installed font PostScript names to avoid blocking on asset downloads in headless CI.
        let installed = CTFontManagerCopyAvailablePostScriptNames() as? [String] ?? []
        let installedSet = Set(installed)
        for name in candidates where installedSet.contains(name) {
            return CTFontCreateWithName(name as CFString, size, nil)
        }
        return CTFontCreateUIFontForLanguage(.system, size, "zh-Hans" as CFString)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    private static func makeCTLine(
        text: String,
        font: CTFont,
        color: CGColor,
        kern: CGFloat
    ) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font,
            NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(rawValue: kCTKernAttributeName as String): kern,
        ]
        let attrString = NSAttributedString(string: text, attributes: attributes)
        return CTLineCreateWithAttributedString(attrString)
    }

    private static func lineBounds(_ line: CTLine) -> CGRect {
        CTLineGetBoundsWithOptions(line, [])
    }

    private static func lineMetrics(_ line: CTLine) -> (ascent: CGFloat, descent: CGFloat, height: CGFloat) {
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        return (ascent, descent, ascent + descent)
    }
}
