import CoreGraphics
import CoreText
import Foundation

/// Procedural high-craft 512x512 album cover generator for built-in albums and
/// fallback covers for user-imported local tapes without embedded artwork.
/// Pure CoreGraphics/CoreText so it runs identically on iOS, iPadOS, and macOS host tests.
enum ArtworkGenerator {
    private static let maxCacheEntries = 24
    private static let cacheLock = NSLock()
    private nonisolated(unsafe) static var cache: [String: CGImage] = [:]
    private nonisolated(unsafe) static var cacheOrder: [String] = []

    private static func storeCached(_ img: CGImage, forKey key: String) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if cache[key] == nil {
            cacheOrder.append(key)
        }
        cache[key] = img
        while cacheOrder.count > maxCacheEntries {
            let oldest = cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    static func builtInCover(style: String, title: String, artist: String, accentHex: String) -> CGImage? {
        let key = "builtin:\(style):\(title):\(artist):\(accentHex)"
        cacheLock.lock()
        if let hit = cache[key] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let img = renderCover(style: style, title: title, artist: artist, accentHex: accentHex)
        if let img { storeCached(img, forKey: key) }
        return img
    }

    static func fallbackCover(tapeID: String, title: String, artist: String, accentHex: String) -> CGImage? {
        let key = "fallback:\(tapeID):\(title):\(artist):\(accentHex)"
        cacheLock.lock()
        if let hit = cache[key] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let img = renderCover(style: "vinyl-minimal", title: title, artist: artist, accentHex: accentHex)
        if let img { storeCached(img, forKey: key) }
        return img
    }

    private static func renderCover(style: String, title: String, artist: String, accentHex: String) -> CGImage? {
        let size = 512
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let w = CGFloat(size)
        let h = CGFloat(size)
        let rect = CGRect(x: 0, y: 0, width: w, height: h)

        switch style {
        case "night-train":
            drawNightTrain(ctx: ctx, rect: rect)
        case "blue-hour":
            drawBlueHour(ctx: ctx, rect: rect)
        case "sunny-tape":
            drawSunnyTape(ctx: ctx, rect: rect)
        case "tokyo-84":
            drawTokyo84(ctx: ctx, rect: rect)
        default:
            drawVinylMinimal(ctx: ctx, rect: rect, accentHex: accentHex)
        }

        // Subtle analog paper / print grain scanlines
        ctx.saveGState()
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.025))
        var y: CGFloat = 0
        while y < h {
            ctx.fill(CGRect(x: 0, y: y, width: w, height: 1))
            y += 4
        }
        ctx.restoreGState()

        // Bottom dark legibility scrim for typography
        drawLinearGradient(
            ctx: ctx,
            colors: [
                CGColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 0.88),
                CGColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 0.35),
                CGColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 0.0)
            ],
            locations: [0.0, 0.28, 0.50],
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: 0, y: h * 0.55)
        )

        // Stereo HI-FI top-left vintage badge
        drawText(ctx: ctx, text: "STEREO · TYPE II CrO2", x: 30, y: h - 46, size: 13, bold: true, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.72))

        // Album title & artist at bottom
        drawText(ctx: ctx, text: artist.uppercased(), x: 30, y: 84, size: 15, bold: true, color: CGColor(red: 0.96, green: 0.74, blue: 0.38, alpha: 0.95))
        drawText(ctx: ctx, text: title, x: 30, y: 34, size: 32, bold: true, color: CGColor(red: 0.98, green: 0.98, blue: 0.99, alpha: 0.98))

        // Inner hairline sleeve border
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
        ctx.setLineWidth(2)
        ctx.stroke(rect.insetBy(dx: 12, dy: 12))

        return ctx.makeImage()
    }

    private static func drawNightTrain(ctx: CGContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        drawLinearGradient(
            ctx: ctx,
            colors: [
                CGColor(red: 0.04, green: 0.08, blue: 0.16, alpha: 1),
                CGColor(red: 0.09, green: 0.21, blue: 0.36, alpha: 1),
                CGColor(red: 0.05, green: 0.10, blue: 0.20, alpha: 1)
            ],
            locations: [0.0, 0.55, 1.0],
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: 0, y: h)
        )
        // Glowing moon
        ctx.saveGState()
        ctx.setFillColor(CGColor(red: 0.96, green: 0.93, blue: 0.80, alpha: 0.92))
        ctx.fillEllipse(in: CGRect(x: w * 0.64, y: h * 0.62, width: 112, height: 112))
        ctx.setFillColor(CGColor(red: 0.07, green: 0.16, blue: 0.29, alpha: 0.95))
        ctx.fillEllipse(in: CGRect(x: w * 0.68, y: h * 0.65, width: 96, height: 96))
        ctx.restoreGState()

        // Distant city skyline
        ctx.setFillColor(CGColor(red: 0.04, green: 0.07, blue: 0.14, alpha: 0.9))
        let buildings: [(CGFloat, CGFloat, CGFloat)] = [
            (20, 48, 130), (74, 36, 175), (118, 56, 145), (186, 44, 200),
            (242, 62, 160), (314, 42, 185), (366, 54, 140), (430, 62, 170)
        ]
        for (bx, bw, bh) in buildings {
            ctx.fill(CGRect(x: bx, y: 180, width: bw, height: bh))
        }

        // Elevated railway viaduct + glowing train windows
        ctx.setFillColor(CGColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 176, width: w, height: 22))
        ctx.setFillColor(CGColor(red: 0.12, green: 0.16, blue: 0.24, alpha: 1))
        ctx.fill(CGRect(x: 24, y: 198, width: w - 48, height: 42))

        ctx.setFillColor(CGColor(red: 0.98, green: 0.78, blue: 0.40, alpha: 0.95))
        var wx: CGFloat = 42
        while wx < w - 60 {
            ctx.fill(CGRect(x: wx, y: 210, width: 26, height: 18))
            wx += 38
        }
        // Neon cyan reflection line below track
        ctx.setFillColor(CGColor(red: 0.30, green: 0.82, blue: 0.95, alpha: 0.75))
        ctx.fill(CGRect(x: 0, y: 172, width: w, height: 3))
    }

    private static func drawBlueHour(ctx: CGContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        drawLinearGradient(
            ctx: ctx,
            colors: [
                CGColor(red: 0.08, green: 0.13, blue: 0.25, alpha: 1),
                CGColor(red: 0.17, green: 0.29, blue: 0.52, alpha: 1),
                CGColor(red: 0.85, green: 0.55, blue: 0.32, alpha: 1)
            ],
            locations: [0.0, 0.62, 1.0],
            start: CGPoint(x: 0, y: h),
            end: CGPoint(x: 0, y: 0)
        )
        // Large warm vinyl / sun disc
        ctx.saveGState()
        let discRect = CGRect(x: w * 0.18, y: h * 0.26, width: w * 0.64, height: w * 0.64)
        ctx.setFillColor(CGColor(red: 0.96, green: 0.86, blue: 0.68, alpha: 0.90))
        ctx.fillEllipse(in: discRect)
        // Concentric jazz grooves
        ctx.setStrokeColor(CGColor(red: 0.12, green: 0.22, blue: 0.40, alpha: 0.24))
        ctx.setLineWidth(2)
        for inset in stride(from: CGFloat(18), through: 110, by: 16) {
            ctx.strokeEllipse(in: discRect.insetBy(dx: inset, dy: inset))
        }
        // Center indigo label
        ctx.setFillColor(CGColor(red: 0.12, green: 0.21, blue: 0.40, alpha: 1))
        ctx.fillEllipse(in: discRect.insetBy(dx: 118, dy: 118))
        ctx.setFillColor(CGColor(red: 0.95, green: 0.62, blue: 0.28, alpha: 1))
        ctx.fillEllipse(in: discRect.insetBy(dx: 146, dy: 146))
        ctx.restoreGState()
    }

    private static func drawSunnyTape(ctx: CGContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        drawLinearGradient(
            ctx: ctx,
            colors: [
                CGColor(red: 0.96, green: 0.52, blue: 0.24, alpha: 1),
                CGColor(red: 0.98, green: 0.78, blue: 0.42, alpha: 1),
                CGColor(red: 0.32, green: 0.68, blue: 0.86, alpha: 1)
            ],
            locations: [0.0, 0.45, 1.0],
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: 0, y: h)
        )
        // Retro warm sun
        ctx.setFillColor(CGColor(red: 1.0, green: 0.96, blue: 0.84, alpha: 0.95))
        ctx.fillEllipse(in: CGRect(x: w * 0.54, y: h * 0.52, width: 146, height: 146))

        // Stylized coastal hills / waves
        ctx.setFillColor(CGColor(red: 0.16, green: 0.42, blue: 0.56, alpha: 0.88))
        ctx.beginPath()
        ctx.move(to: CGPoint(x: 0, y: 220))
        ctx.addQuadCurve(to: CGPoint(x: w * 0.55, y: 245), control: CGPoint(x: w * 0.25, y: 310))
        ctx.addQuadCurve(to: CGPoint(x: w, y: 210), control: CGPoint(x: w * 0.80, y: 280))
        ctx.addLine(to: CGPoint(x: w, y: 0))
        ctx.addLine(to: CGPoint(x: 0, y: 0))
        ctx.closePath()
        ctx.fillPath()

        // Classic diagonal 80s racing stripes
        let stripeColors = [
            CGColor(red: 0.98, green: 0.85, blue: 0.36, alpha: 0.95),
            CGColor(red: 0.94, green: 0.44, blue: 0.22, alpha: 0.95),
            CGColor(red: 0.80, green: 0.22, blue: 0.28, alpha: 0.95)
        ]
        for (i, c) in stripeColors.enumerated() {
            ctx.setFillColor(c)
            let yBase = 175.0 + CGFloat(i) * 14.0
            ctx.fill(CGRect(x: 0, y: yBase, width: w, height: 9))
        }
    }

    private static func drawTokyo84(ctx: CGContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        drawLinearGradient(
            ctx: ctx,
            colors: [
                CGColor(red: 0.10, green: 0.04, blue: 0.18, alpha: 1),
                CGColor(red: 0.42, green: 0.11, blue: 0.36, alpha: 1),
                CGColor(red: 0.88, green: 0.34, blue: 0.42, alpha: 1)
            ],
            locations: [0.0, 0.52, 1.0],
            start: CGPoint(x: 0, y: h),
            end: CGPoint(x: 0, y: 0)
        )
        // Sliced synthwave sun
        ctx.saveGState()
        let sunRect = CGRect(x: w * 0.23, y: h * 0.36, width: w * 0.54, height: w * 0.54)
        ctx.addEllipse(in: sunRect)
        ctx.clip()
        drawLinearGradient(
            ctx: ctx,
            colors: [
                CGColor(red: 1.0, green: 0.92, blue: 0.45, alpha: 1),
                CGColor(red: 0.98, green: 0.42, blue: 0.46, alpha: 1),
                CGColor(red: 0.72, green: 0.16, blue: 0.52, alpha: 1)
            ],
            locations: [0.0, 0.55, 1.0],
            start: CGPoint(x: 0, y: sunRect.maxY),
            end: CGPoint(x: 0, y: sunRect.minY)
        )
        ctx.setFillColor(CGColor(red: 0.22, green: 0.06, blue: 0.24, alpha: 1))
        for i in 0..<6 {
            let sy = sunRect.minY + CGFloat(i) * 24 + 10
            ctx.fill(CGRect(x: sunRect.minX, y: sy, width: sunRect.width, height: CGFloat(7 - i)))
        }
        ctx.restoreGState()

        // Perspective neon floor grid
        ctx.setFillColor(CGColor(red: 0.07, green: 0.03, blue: 0.14, alpha: 0.95))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: 196))
        ctx.setStrokeColor(CGColor(red: 0.30, green: 0.92, blue: 0.98, alpha: 0.65))
        ctx.setLineWidth(1.5)
        for i in 0...7 {
            let gy = 196.0 - pow(CGFloat(i) / 7.0, 1.8) * 196.0
            ctx.move(to: CGPoint(x: 0, y: gy))
            ctx.addLine(to: CGPoint(x: w, y: gy))
        }
        for i in -5...5 {
            ctx.move(to: CGPoint(x: w * 0.5 + CGFloat(i) * 26, y: 196))
            ctx.addLine(to: CGPoint(x: w * 0.5 + CGFloat(i) * 96, y: 0))
        }
        ctx.strokePath()
    }

    private static func drawVinylMinimal(ctx: CGContext, rect: CGRect, accentHex: String) {
        let w = rect.width, h = rect.height
        let (r, g, b) = parseHex(accentHex)
        drawLinearGradient(
            ctx: ctx,
            colors: [
                CGColor(red: r * 0.28, green: g * 0.28, blue: b * 0.28, alpha: 1),
                CGColor(red: r * 0.68, green: g * 0.68, blue: b * 0.68, alpha: 1),
                CGColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1)
            ],
            locations: [0.0, 0.45, 1.0],
            start: CGPoint(x: 0, y: h),
            end: CGPoint(x: w, y: 0)
        )
        // Minimal Bauhaus geometric cassette reel motif
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
        ctx.fillEllipse(in: CGRect(x: 84, y: 186, width: 170, height: 170))
        ctx.fillEllipse(in: CGRect(x: 258, y: 186, width: 170, height: 170))
        ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 0.92))
        ctx.fill(CGRect(x: 30, y: 152, width: w - 60, height: 10))
    }

    private static func drawLinearGradient(
        ctx: CGContext, colors: [CGColor], locations: [CGFloat], start: CGPoint, end: CGPoint
    ) {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locations) else { return }
        ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func drawText(
        ctx: CGContext, text: String, x: CGFloat, y: CGFloat, size: CGFloat, bold: Bool, color: CGColor
    ) {
        let fontName: CFString = bold ? "Helvetica-Bold" as CFString : "Helvetica" as CFString
        let font = CTFontCreateWithName(fontName, size, nil)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color
        ]
        let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        ctx.saveGState()
        ctx.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func parseHex(_ hex: String) -> (CGFloat, CGFloat, CGFloat) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        if clean.count == 6 {
            return (
                CGFloat((int >> 16) & 0xFF) / 255.0,
                CGFloat((int >> 8) & 0xFF) / 255.0,
                CGFloat(int & 0xFF) / 255.0
            )
        }
        return (0.85, 0.36, 0.17)
    }
}
