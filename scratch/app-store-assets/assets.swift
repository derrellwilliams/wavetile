// Renders the App Store header (21:9) and search results (3:2) creative assets.
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let repo = "/Users/williams_m6/projects/wavetile"
let shots = repo + "/scratch/Screenshots/appstore-sim/upload"
let outDir = CommandLine.arguments[1]
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: sRGB, components: [CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255, CGFloat(hex & 255) / 255, a])!
}
let canvasColor = rgb(0x232323), tan = rgb(0xECE4D2), bezel = rgb(0x0A0A0A), rim = rgb(0x3C3C3C)

func image(_ n: Int) -> CGImage {
    let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: String(format: "%@/%02d.png", shots, n)) as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(src, 0, nil)!
}
let fontURL = URL(fileURLWithPath: repo + "/Packages/WavetileKit/Sources/DesignSystem/Resources/Fonts/Inter-Regular.otf")
let interDesc = (CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as! [CTFontDescriptor])[0]

final class Canvas {
    let ctx: CGContext, w: CGFloat, h: CGFloat
    init(_ w: Int, _ h: Int) {
        self.w = CGFloat(w); self.h = CGFloat(h)
        ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.setFillColor(canvasColor); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    }
    /// Top-left rect to CG's bottom-left space.
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: self.h - y - h, width: w, height: h) }

    /// A phone like the marketing images: black body, faint rim, the screenshot inset with rounded corners.
    func phone(_ shot: Int, x: CGFloat, y: CGFloat, width: CGFloat) {
        let height = width * 2622 / 1206 * 1.0 + width * 0.056
        let body = r(x, y, width, height)
        let radius = width * 0.15
        let bodyPath = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -width * 0.03), blur: width * 0.12, color: rgb(0x000000, 0.45))
        ctx.addPath(bodyPath); ctx.setFillColor(bezel); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(bodyPath); ctx.setStrokeColor(rim); ctx.setLineWidth(max(2, width * 0.004)); ctx.strokePath()
        let inset = width * 0.028
        let screen = body.insetBy(dx: inset, dy: inset)
        let sr = radius - inset
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: screen, cornerWidth: sr, cornerHeight: sr, transform: nil)); ctx.clip()
        ctx.draw(image(shot), in: screen)
        ctx.restoreGState()
    }
    static func phoneHeight(_ width: CGFloat) -> CGFloat { width * 2622 / 1206 + width * 0.056 }

    /// The Wavetile wave (wave.svg), `width` wide, baseline centered at (cx, cy) top-left space.
    func wave(cx: CGFloat, cy: CGFloat, width: CGFloat) {
        let scale = width / 92, baseline: CGFloat = 7.9
        let lobes: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(16, 6, 11, -1.3), (31, 20.5109, 25.5109, 15.3), (46, 36, 41, 0.5), (61, 51.2703, 56.2703, 16.1), (76, 66, 71, -0.3), (91, 80.6341, 85.6341, 14.9)]
        let p = { (x: CGFloat, y: CGFloat) in CGPoint(x: cx - width / 2 + x * scale, y: self.h - (cy + (y - baseline) * scale)) }
        let path = CGMutablePath(); path.move(to: p(1, baseline))
        for l in lobes { path.addCurve(to: p(l.0, baseline), control1: p(l.1, l.3), control2: p(l.2, l.3)) }
        ctx.addPath(path); ctx.setStrokeColor(tan); ctx.setLineWidth(2 * scale); ctx.setLineCap(.round); ctx.strokePath()
    }

    /// Lines of Inter, each centered (or left-aligned at x) with its baseline at y + i * leading.
    func text(_ lines: [String], size: CGFloat, leading: CGFloat, x: CGFloat? = nil, centerX: CGFloat? = nil, firstBaseline y: CGFloat, color: CGColor = tan) {
        let font = CTFontCreateWithFontDescriptor(interDesc, size, nil)
        for (i, s) in lines.enumerated() {
            let attr = NSAttributedString(string: s, attributes: [kCTFontAttributeName as NSAttributedString.Key: font, kCTForegroundColorAttributeName as NSAttributedString.Key: color, kCTKernAttributeName as NSAttributedString.Key: -size * 0.01])
            let line = CTLineCreateWithAttributedString(attr)
            let lw = CTLineGetTypographicBounds(line, nil, nil, nil)
            let lx = centerX.map { $0 - lw / 2 } ?? x!
            ctx.textPosition = CGPoint(x: lx, y: h - (y + CGFloat(i) * leading))
            CTLineDraw(line, ctx)
        }
    }
    func guide(_ rect: CGRect) {
        ctx.setStrokeColor(rgb(0xFF3B30)); ctx.setLineWidth(4); ctx.stroke(r(rect.minX, rect.minY, rect.width, rect.height))
    }
    func save(_ name: String) {
        let url = URL(fileURLWithPath: outDir + "/" + name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil); CGImageDestinationFinalize(dest)
    }
}

let showGuides = CommandLine.arguments.contains("--guides")
let line1 = "Your Jellyfin music and", line2 = "your podcasts, in one app."

// MARK: Header, 3840 x 1646 (21:9). Safe area 1646 x 661 at (1097, 493).
do {
    let c = Canvas(3840, 1646)
    let pw: CGFloat = 560, ph = Canvas.phoneHeight(pw)
    let top = (1646 - ph) / 2 + 40
    // Two phones each side of the safe area, inner ones a step higher, like a shelf.
    c.phone(4, x: 1097 - 70 - pw - 40 - pw, y: top + 90, width: pw)
    c.phone(1, x: 1097 - 70 - pw, y: top, width: pw)
    c.phone(3, x: 2743 + 70, y: top, width: pw)
    c.phone(2, x: 2743 + 70 + pw + 40, y: top + 90, width: pw)
    c.wave(cx: 1920, cy: 640, width: 330)
    c.text([line1, line2], size: 104, leading: 136, centerX: 1920, firstBaseline: 880)
    if showGuides { c.guide(CGRect(x: 1097, y: 493, width: 1646, height: 661)) }
    c.save(showGuides ? "header-guides.png" : "wavetile-header-3840x1646.png")
}

// MARK: Search results, 3840 x 2560 (3:2). Safe area 2168 x 1030 at (836, 765).
do {
    let c = Canvas(3840, 2560)
    let pw: CGFloat = 660, gap: CGFloat = 70
    let px: CGFloat = 1990
    c.phone(1, x: px, y: 560, width: pw)
    c.phone(3, x: px + pw + gap, y: 680, width: pw)
    c.phone(6, x: px + (pw + gap) * 2, y: 800, width: pw)
    let tx: CGFloat = 900
    c.wave(cx: tx + 160, cy: 1010, width: 320)
    c.text(["Your Jellyfin music", "and your podcasts,", "in one app."], size: 118, leading: 156, x: tx, firstBaseline: 1250)
    if showGuides { c.guide(CGRect(x: 836, y: 765, width: 2168, height: 1030)) }
    c.save(showGuides ? "search-guides.png" : "wavetile-search-3840x2560.png")
}
