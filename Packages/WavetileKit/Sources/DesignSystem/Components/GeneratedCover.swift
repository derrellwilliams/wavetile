import SwiftUI
import UIKit

/// Generated cover art for playlists and collections, after Müller-Brockmann's grid systems and
/// Agnes Martin's graphite grids: pencil lines, washes and quiet fields on a 60-unit square, one
/// grid per cover. Margins and gutters are whole units, fields span whole columns and rows, and
/// the tail is deeper than the head and holds a mono caption (the list's name and the date it
/// was made). Wavetile's near-black and tan in dark mode, Vellum (pale paper, graphite) in light.
///
/// The seed (item ID + shuffle count) decides the drawing, so a cover is the same on every
/// launch and device until it's shuffled; the appearance only picks the palette. Ported from
/// `scratch/grid-lab.html`, which uses the same seeds and is the place to experiment first.
///
/// Any change to the layouts, their order or the random draws changes existing covers. `version`
/// is part of every seed; bump it when that's intended, so it's a deliberate one-time reshuffle.
nonisolated public enum CoverArt {
    public static let version = "v2"

    /// The seed for an item's cover. `shuffle` is how many times the user has asked for a new one.
    public static func seed(id: String, shuffle: Int = 0) -> String {
        "\(version)|\(id)|\(shuffle)"
    }

    /// The text set in the cover's tail: the list's name, and the date it was made when known.
    public struct Caption: Hashable, Sendable {
        public var title: String
        public var date: Date?

        public init(title: String = "", date: Date? = nil) {
            self.title = title
            self.date = date
        }
    }

    /// The cover's paper, drawn while the cover renders so it fades in from its own color.
    public static func background(dark: Bool) -> Color {
        Color(cgColor: Palette.forAppearance(dark: dark).background)
    }

    /// The cover at `pixels` square, from the cache or freshly rendered. `scale` is the screen
    /// scale, so lines and the caption stay a legible size in points on small tiles.
    @concurrent public static func image(seed: String, caption: Caption = .init(), pixels: Int, scale: CGFloat, dark: Bool) async -> CGImage? {
        renderSync(seed: seed, caption: caption, pixels: pixels, scale: scale, dark: dark)
    }

    /// Already-rendered cover, if any, so a view can show it on its first frame.
    public static func cached(seed: String, caption: Caption = .init(), pixels: Int, dark: Bool) -> CGImage? {
        cache.object(forKey: key(seed, caption, pixels, dark))
    }

    public static func renderSync(seed: String, caption: Caption = .init(), pixels: Int, scale: CGFloat, dark: Bool) -> CGImage? {
        guard pixels > 0 else { return nil }
        if let hit = cached(seed: seed, caption: caption, pixels: pixels, dark: dark) { return hit }
        let spec = Spec(seed: seed, style: Style(), dark: dark)
        let image = Renderer(spec: spec, caption: caption, size: pixels, scale: scale).draw()
        if let image { cache.setObject(image, forKey: key(seed, caption, pixels, dark), cost: pixels * pixels * 4) }
        return image
    }

    private nonisolated(unsafe) static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 64 << 20
        return cache
    }()

    private static func key(_ seed: String, _ caption: Caption, _ pixels: Int, _ dark: Bool) -> NSString {
        "\(seed)@\(pixels)\(dark ? "d" : "l")|\(caption.title)|\(caption.date?.timeIntervalSince1970 ?? 0)" as NSString
    }
}

// MARK: - Palettes

nonisolated extension CoverArt {
    struct Palette {
        let background: CGColor
        let ink: CGColor
        /// The washes: a deeper one and a quieter one.
        let washes: [CGColor]

        static let wavetile = Palette(
            background: rgb(Theme.CoverPalette.ink), ink: rgb(Theme.CoverPalette.tan),
            washes: [rgb(Theme.CoverPalette.inkWash), rgb(Theme.CoverPalette.inkWashQuiet)]
        )
        static let vellum = Palette(
            background: rgb(Theme.CoverPalette.vellum), ink: rgb(Theme.CoverPalette.graphite),
            washes: [rgb(Theme.CoverPalette.vellumWash), rgb(Theme.CoverPalette.vellumWashQuiet)]
        )

        static func forAppearance(dark: Bool) -> Palette { dark ? wavetile : vellum }
    }

    static func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

// MARK: - Randomness

nonisolated extension CoverArt {
    /// cyrb53 folded to 32 bits: a fast, well-mixed string hash (same as the lab).
    static func hash(_ string: String) -> UInt32 {
        var h1: UInt32 = 0xDEADBEEF, h2: UInt32 = 0x41C6CE57
        for unit in string.utf16 {
            let c = UInt32(unit)
            h1 = (h1 ^ c) &* 2_654_435_761
            h2 = (h2 ^ c) &* 1_597_334_677
        }
        h1 = ((h1 ^ (h1 >> 16)) &* 2_246_822_507) ^ ((h2 ^ (h2 >> 13)) &* 3_266_489_909)
        h2 = ((h2 ^ (h2 >> 16)) &* 2_246_822_507) ^ ((h1 ^ (h1 >> 13)) &* 3_266_489_909)
        return h1 ^ h2
    }

    /// mulberry32: tiny seeded PRNG, uniform in [0, 1).
    struct Random {
        private var state: UInt32
        init(_ seed: UInt32) { state = seed }

        mutating func next() -> Double {
            state = state &+ 0x6D2B_79F5
            var t = (state ^ (state >> 15)) &* (1 | state)
            t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
            return Double(t ^ (t >> 14)) / 4_294_967_296
        }

        mutating func pick<T>(_ items: [T]) -> T { items[min(items.count - 1, Int(next() * Double(items.count)))] }
    }

    /// Smooth noise in about -1...1 along t in 0...1: three sines with seeded phases. Draws six
    /// numbers, in the lab's order.
    struct Noise {
        let f: (Double, Double, Double), p: (Double, Double, Double)

        init(_ r: inout Random) {
            f = (1.2 + r.next() * 1.6, 3.5 + r.next() * 3, 9 + r.next() * 7)
            p = (r.next() * 6.2832, r.next() * 6.2832, r.next() * 6.2832)
        }

        func callAsFunction(_ t: Double) -> Double {
            0.6 * sin(f.0 * t * 6.2832 + p.0) + 0.3 * sin(f.1 * t * 6.2832 + p.1) + 0.1 * sin(f.2 * t * 6.2832 + p.2)
        }
    }
}

// MARK: - Grid

nonisolated extension CoverArt {
    /// Units per side: every measure on a cover is in sixtieths of it.
    static let units = 60.0

    /// The type area, in units.
    struct Area {
        var x, y, w, h: Double

        /// Left edge of column `c` of `cols`, with gutter `g`.
        func colX(_ cols: Int, _ g: Double, _ c: Int) -> Double { x + Double(c) * ((w - Double(cols - 1) * g) / Double(cols) + g) }
        /// Origin and width of columns `c0..<c1`.
        func span(_ cols: Int, _ g: Double, _ c0: Int, _ c1: Int) -> (Double, Double) {
            (colX(cols, g, c0), colX(cols, g, c1) - g - colX(cols, g, c0))
        }
        func rowY(_ rows: Int, _ g: Double, _ r: Int) -> Double { y + Double(r) * ((h - Double(rows - 1) * g) / Double(rows) + g) }
        func rowSpan(_ rows: Int, _ g: Double, _ r0: Int, _ r1: Int) -> (Double, Double) {
            (rowY(rows, g, r0), rowY(rows, g, r1) - g - rowY(rows, g, r0))
        }
    }

    /// A pencil line. Lines in an evenly spaced family carry their `pitch` and index, so small
    /// covers can thin them to every k-th line (`keeps`).
    struct Line {
        var x0, y0, x1, y1: Double
        var weight = 1.0
        var alpha = 1.0
        var pitch: Double?
        var index = 0
        var count = 0
        /// The family's last line is an edge, kept however much the family is thinned.
        var isEdgeFamily = false

        /// Keeps every k-th line, k a divisor of the count, so the grid stays whole; with no
        /// divisor, only the first line and the edge.
        func keeps(minPitch: Double) -> Bool {
            guard let pitch, pitch < minPitch else { return true }
            var k = Int.max
            if count >= 2 {
                for d in 2...count where count % d == 0 && pitch * Double(d) >= minPitch { k = d; break }
            }
            return index % k == 0 || (isEdgeFamily && index == count)
        }
    }

    enum Prim {
        case line(Line)
        /// A wash over the rectangle; `tone` indexes the palette's washes.
        case wash(x: Double, y: Double, w: Double, h: Double, tone: Int, alpha: Double, solid: Bool)
        /// A bar lifted off the lines: paper-filled, outlined in pencil.
        case poly([SIMD2<Double>])
    }

    static func vertical(_ x: Double, _ a: Area, weight: Double = 1, alpha: Double = 1, pitch: Double? = nil, index: Int = 0, count: Int = 0, edges: Bool = false) -> Prim {
        .line(Line(x0: x, y0: a.y, x1: x, y1: a.y + a.h, weight: weight, alpha: alpha, pitch: pitch, index: index, count: count, isEdgeFamily: edges))
    }

    static func horizontal(_ y: Double, _ a: Area, weight: Double = 1, alpha: Double = 1, pitch: Double? = nil, index: Int = 0, count: Int = 0, edges: Bool = false) -> Prim {
        .line(Line(x0: a.x, y0: y, x1: a.x + a.w, y1: y, weight: weight, alpha: alpha, pitch: pitch, index: index, count: count, isEdgeFamily: edges))
    }
}

// MARK: - Layouts

nonisolated extension CoverArt {
    struct Built {
        var area: Area
        var prims: [Prim]
        var label: String
        /// The layout draws its own edge, so the plate edge isn't added.
        var framed = false
    }

    /// Six layouts after the paintings. Their order is part of every cover; append new ones.
    enum Layout: String, CaseIterable {
        case lattice, stripes, nested, bands, fields, shelves

        func build(_ r: inout Random, _ A: Area, _ style: Style) -> Built {
            switch self {
            case .lattice:
                // The fine graphite grid of rectangular cells, shortened to whole cells (the
                // book's 57 → 55 lines); the tail takes the remainder.
                let V = max(4, Int((Double(r.pick([12, 16, 20, 24])) * style.density).rounded()))
                let cw = A.w / Double(V), ch = cw * r.pick([0.5, 1, 1.5, 2, 3])
                let H = max(2, Int((A.h / ch).rounded(.down)))
                var a = A
                a.h = Double(H) * ch
                var prims: [Prim] = (0...V).map { vertical(a.x + Double($0) * cw, a, pitch: cw, index: $0, count: V, edges: true) }
                prims += (0...H).map { horizontal(a.y + Double($0) * ch, a, pitch: ch, index: $0, count: H, edges: true) }
                return Built(area: a, prims: prims, label: "LAT.\(V)×\(H)", framed: true)

            case .stripes:
                // Vertical lines alone: even, or in clusters on the column edges.
                if r.next() < 0.5 {
                    let n = max(6, Int((Double(r.pick([24, 32, 40])) * style.density).rounded()))
                    let prims = (0...n).map { vertical(A.x + Double($0) * A.w / Double(n), A, weight: 0.8, pitch: A.w / Double(n), index: $0, count: n, edges: true) }
                    return Built(area: A, prims: prims, label: "STR.\(n)")
                }
                let cols = r.pick([4, 5, 6, 8]), q = r.pick([3, 4, 5, 6])
                let cw = A.w / Double(cols), s = cw * r.pick([0.06, 0.09, 0.12])
                var prims: [Prim] = []
                for c in 0..<cols {
                    for j in 0..<q {
                        prims.append(vertical(A.x + Double(c) * cw + Double(j) * s, A, weight: 0.7, pitch: s, index: j, count: q - 1))
                    }
                }
                prims.append(vertical(A.x + A.w, A, weight: 0.7))
                return Built(area: A, prims: prims, label: "STR.\(cols)/\(q)")

            case .nested:
                // A major grid of fields, each column ruled again with fine verticals.
                let C = r.pick([3, 4, 5]), R = r.pick([4, 5, 6]), q = max(2, Int((Double(r.pick([4, 6, 8])) * style.density).rounded()))
                let cw = A.w / Double(C)
                var prims: [Prim] = []
                for c in 0..<C {
                    for i in 1..<q {
                        prims.append(vertical(A.x + Double(c) * cw + Double(i) * cw / Double(q), A, weight: 0.55, alpha: 0.75, pitch: cw / Double(q), index: i, count: q))
                    }
                }
                prims += (0...C).map { vertical(A.x + Double($0) * cw, A, weight: 1.15, pitch: cw, index: $0, count: C, edges: true) }
                prims += (0...R).map { horizontal(A.y + Double($0) * A.h / Double(R), A, weight: 1.15, pitch: A.h / Double(R), index: $0, count: R, edges: true) }
                return Built(area: A, prims: prims, label: "NST.\(C)×\(R)/\(q)", framed: true)

            case .bands:
                // Wide and narrow bands, 2:1, the narrow ones washed.
                let n = r.pick([2, 3, 4]), isVertical = r.next() < 0.7, cols = n * 3
                let prims: [Prim] = (0..<n).map { k in
                    let c0 = k * 3 + 2
                    if isVertical {
                        let (x, w) = A.span(cols, 0, c0, c0 + 1)
                        return .wash(x: x, y: A.y, w: w, h: A.h, tone: 0, alpha: 1, solid: false)
                    }
                    let (y, h) = A.rowSpan(cols, 0, c0, c0 + 1)
                    return .wash(x: A.x, y: y, w: A.w, h: h, tone: 0, alpha: 1, solid: false)
                }
                return Built(area: A, prims: prims, label: "BND.\(n)\(isVertical ? "V" : "H")", framed: true)

            case .fields:
                // Stacked rectangles on the column grid: one to three fields, one empty row apart.
                let n = r.pick([1, 2, 2, 2, 3]), f = n == 3 ? r.pick([2, 3]) : r.pick([2, 3, 4])
                let rows = n * f + n + 1, cols = r.pick([8, 10, 12]), g = style.gutter
                let wc = Int((Double(cols) * r.pick([0.5, 0.6, 0.7])).rounded())
                let c0 = Int((Double(cols - wc) / 2).rounded()) + r.pick([0, 0, 1])
                let start = min(c0, cols - wc)
                let (x, w) = A.span(cols, g, start, start + wc)
                let first = r.next() < 0.5 ? 0 : 1
                let prims: [Prim] = (0..<n).map { k in
                    let r0 = 1 + k * (f + 1)
                    let (y, h) = A.rowSpan(rows, g, r0, r0 + f)
                    return .wash(x: x, y: y, w: w, h: h, tone: (first + k) % 2, alpha: 1, solid: true)
                }
                return Built(area: A, prims: prims, label: "FLD.\(n)×\(f)")

            case .shelves:
                // Lines behind lifted bars, every other row, with an optional slant.
                let n = max(8, Int((Double(r.pick([28, 36, 44])) * style.density).rounded())), K = r.pick([3, 4, 5, 6]), rows = 2 * K + 1
                let pitch = A.w / Double(n)
                let inset = (Double(n) * r.pick([0.1, 0.14])).rounded() * pitch
                let skew = r.pick([0.0, 0, 1, 2]) * pitch
                var prims: [Prim] = (0...n).map { vertical(A.x + Double($0) * pitch, A, weight: 0.7, pitch: pitch, index: $0, count: n, edges: true) }
                for k in 0..<K {
                    let (y, h) = A.rowSpan(rows, 0, 2 * k + 1, 2 * k + 2), x0 = A.x + inset, x1 = A.x + A.w - inset
                    prims.append(.poly([[x0 + skew, y], [x1 + skew, y], [x1 - skew, y + h], [x0 - skew, y + h]]))
                }
                return Built(area: A, prims: prims, label: "SHV.\(K)")
            }
        }
    }
}

// MARK: - Spec

nonisolated extension CoverArt {
    /// The lab's defaults, in units of 1/60 of the cover: margin, extra tail depth and gutter;
    /// line density, pencil weight (px per 1000px), hand wobble, wash strength, paper grain, and
    /// the closest two lines may come on screen, in points.
    struct Style {
        var margin = 6.0
        var tail = 3.0
        var gutter = 1.0
        var density = 1.0
        var weight = 1.0
        var wobble = 0.5
        var wash = 0.7
        var grain = 0.05
        var minPitch = 2.5

        /// The type area: equal head and sides, a deeper tail.
        var area: Area {
            Area(x: margin, y: margin, w: units - 2 * margin, h: units - 2 * margin - tail)
        }
    }

    /// Everything a seed decides, plus the appearance's palette.
    struct Spec {
        let seed: UInt32
        let palette: Palette
        let layout: Layout
        let style: Style
        let built: Built

        init(seed string: String, style: Style, dark: Bool) {
            seed = CoverArt.hash(string)
            var r = Random(seed)
            layout = r.pick(Layout.allCases)
            palette = .forAppearance(dark: dark)
            self.style = style
            var shapes = Random(seed ^ 0x9E37_79B9)
            built = layout.build(&shapes, style.area, style)
        }
    }
}

// MARK: - Rendering

nonisolated extension CoverArt {
    struct Renderer {
        let spec: Spec
        let caption: Caption
        let size: Int
        let scale: CGFloat

        func draw() -> CGImage? {
            guard let cg = CGContext(
                data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return nil }
            // y down, as in the lab and UIKit.
            cg.translateBy(x: 0, y: CGFloat(size))
            cg.scaleBy(x: 1, y: -1)

            let s = Double(size), u = s / units, style = spec.style
            var pen = Pen(cg: cg, u: u, size: s, scale: Double(scale), style: style, palette: spec.palette, rand: Random(spec.seed ^ 0x51ED_270B))
            cg.setFillColor(spec.palette.background)
            cg.fill(CGRect(x: 0, y: 0, width: s, height: s))

            let minPitch = style.minPitch * Double(scale) / u
            for prim in spec.built.prims {
                switch prim {
                case let .wash(x, y, w, h, tone, alpha, solid): pen.wash(x: x, y: y, w: w, h: h, tone: tone, alpha: alpha, solid: solid)
                case let .poly(points): pen.poly(points)
                case let .line(line): if line.keeps(minPitch: minPitch) { pen.line(line) }
                }
            }
            grain(cg, amount: style.grain)
            drawCaption(cg, u: u)
            return cg.makeImage()
        }

        /// Paper grain: every pixel nudged lighter or darker, seeded.
        private func grain(_ cg: CGContext, amount: Double) {
            guard amount > 0, let data = cg.data else { return }
            let bytes = data.bindMemory(to: UInt8.self, capacity: cg.bytesPerRow * size)
            var rand = Random(spec.seed ^ 0x2545_F491)
            let a = amount * 255
            for row in 0..<size {
                let base = row * cg.bytesPerRow
                for col in 0..<size {
                    let v = (rand.next() - 0.5) * a, i = base + col * 4
                    for c in 0..<3 { bytes[i + c] = UInt8(max(0, min(255, (Double(bytes[i + c]) + v).rounded()))) }
                }
            }
        }

        /// The list's name and the date it was made, in mono, on a unit line in the tail and
        /// flush with the type area's edges (the book's page number: aligned to the column edge,
        /// an empty line or more below the type area). Only on covers big enough to read it.
        private func drawCaption(_ cg: CGContext, u: Double) {
            let area = spec.built.area, type = spec.style.area
            let tail = units - (area.y + area.h)
            guard Double(size) / Double(scale) >= 200, tail >= 3 else { return }
            let date = caption.date.map { Self.dateFormat.string(from: $0) } ?? ""
            guard !caption.title.isEmpty || !date.isEmpty else { return }

            let baseline = (area.y + area.h + max(2, (tail / 2).rounded())).rounded() * u
            let fontSize = (u * 1.2).rounded()
            let font = UIFont(name: BrandFont.monoName, size: fontSize) ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: UIColor(cgColor: spec.palette.ink).withAlphaComponent(0.7), .paragraphStyle: paragraph,
            ]
            let top = baseline - font.ascender, left = type.x * u, right = (type.x + type.w) * u
            UIGraphicsPushContext(cg)
            defer { UIGraphicsPopContext() }
            let dateText = NSAttributedString(string: date, attributes: attributes)
            let dateWidth = dateText.size().width
            dateText.draw(at: CGPoint(x: right - dateWidth, y: top))
            // The name takes the rest of the line, two units clear of the date.
            let nameWidth = right - left - (date.isEmpty ? 0 : dateWidth + 2 * u)
            NSAttributedString(string: caption.title, attributes: attributes)
                .draw(with: CGRect(x: left, y: top, width: max(0, nameWidth), height: font.lineHeight), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }

        private static let dateFormat: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy.MM.dd"
            return f
        }()
    }

    /// Draws in pencil and wash, taking its randomness in the lab's order.
    struct Pen {
        let cg: CGContext
        let u: Double
        let size: Double
        let scale: Double
        let style: Style
        let palette: Palette
        var rand: Random

        mutating func line(_ p: Line) {
            let x0 = p.x0 * u, y0 = p.y0 * u, dx = (p.x1 - p.x0) * u, dy = (p.y1 - p.y0) * u
            let length = (dx * dx + dy * dy).squareRoot()
            guard length >= 1 else { return }
            let nx = -dy / length, ny = dx / length, amp = style.wobble * u * 0.06
            let wobble = Noise(&rand), pressure = Noise(&rand)
            let steps = max(2, Int((length / (2.5 * scale)).rounded(.up))), chunk = 6
            cg.setLineWidth(max(0.5 * scale, style.weight * size / 1000 * p.weight))
            cg.setStrokeColor(palette.ink)
            cg.setLineCap(.butt)
            cg.setLineJoin(.round)
            let base = p.alpha * 0.9
            for s in stride(from: 0, to: steps, by: chunk) {
                if rand.next() < 0.002 * style.wobble { continue } // the pencil skips
                for j in s...min(steps, s + chunk) {
                    let t = Double(j) / Double(steps), o = wobble(t) * amp
                    let point = CGPoint(x: x0 + dx * t + nx * o, y: y0 + dy * t + ny * o)
                    j == s ? cg.move(to: point) : cg.addLine(to: point)
                }
                let press = 0.5 + 0.5 * pressure((Double(s) + Double(chunk) / 2) / Double(steps))
                cg.setAlpha(base * (0.6 + 0.32 * press) * (0.9 + 0.1 * rand.next()))
                cg.strokePath()
            }
            cg.setAlpha(1)
        }

        mutating func wash(x ux: Double, y uy: Double, w uw: Double, h uh: Double, tone: Int, alpha: Double, solid: Bool) {
            let color = palette.washes[tone]
            let x = ux * u, y = uy * u, w = uw * u, h = uh * u, j = style.wobble * u * 0.07
            cg.saveGState()
            cg.addPath(edgePath(x, y, w, h, jitter: j, step: 6 * scale))
            cg.clip()
            cg.setAlpha(min(1, style.wash * alpha * (solid ? 1.25 : 1)))
            cg.setFillColor(color)
            cg.fill(CGRect(x: x - 2 * j, y: y - 2 * j, width: w + 4 * j, height: h + 4 * j))

            // Pigment pools and lifts: soft blotches of the wash and of the paper.
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            let blotches = min(60, 6 + Int((w * h / (u * u * 10)).rounded()))
            for _ in 0..<blotches {
                let cx = x + rand.next() * w, cy = y + rand.next() * h, radius = min(w, h) * (0.3 + rand.next() * 0.9)
                let c = rand.next() < 0.5 ? color : palette.background
                let clear = c.copy(alpha: 0) ?? c
                guard let gradient = CGGradient(colorsSpace: space, colors: [c, clear] as CFArray, locations: [0, 1]) else { continue }
                cg.setAlpha(style.wash * (0.04 + rand.next() * 0.1))
                cg.drawRadialGradient(gradient, startCenter: CGPoint(x: cx, y: cy), startRadius: 0, endCenter: CGPoint(x: cx, y: cy), endRadius: radius, options: [])
            }

            // Brush streaks along the long side.
            let isVertical = h > w, streaks = Int(((isVertical ? w : h) / (u * 0.5)).rounded())
            cg.setStrokeColor(color)
            for _ in 0..<streaks {
                cg.setLineWidth(u * (0.15 + rand.next() * 0.5))
                cg.setAlpha(style.wash * (0.03 + rand.next() * 0.05))
                let o = rand.next()
                if isVertical {
                    cg.move(to: CGPoint(x: x + o * w, y: y))
                    cg.addLine(to: CGPoint(x: x + o * w + (rand.next() - 0.5) * u * 0.4, y: y + h))
                } else {
                    cg.move(to: CGPoint(x: x, y: y + o * h))
                    cg.addLine(to: CGPoint(x: x + w, y: y + o * h + (rand.next() - 0.5) * u * 0.4))
                }
                cg.strokePath()
            }
            cg.restoreGState()
            cg.setAlpha(1)
        }

        mutating func poly(_ points: [SIMD2<Double>]) {
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: $0.x * u, y: $0.y * u) })
            path.closeSubpath()
            cg.addPath(path)
            cg.setFillColor(palette.background)
            cg.fillPath()
            for (i, a) in points.enumerated() {
                let b = points[(i + 1) % points.count]
                line(Line(x0: a.x, y0: a.y, x1: b.x, y1: b.y, weight: 0.8))
            }
        }

        /// The rectangle's outline with hand-wavered edges.
        private mutating func edgePath(_ x: Double, _ y: Double, _ w: Double, _ h: Double, jitter: Double, step: Double) -> CGPath {
            let path = CGMutablePath()
            let corners = [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]
            for e in 0..<4 {
                let (ax, ay) = corners[e], (bx, by) = corners[(e + 1) % 4]
                let length = ((bx - ax) * (bx - ax) + (by - ay) * (by - ay)).squareRoot()
                let n = max(2, Int((length / step).rounded(.up))), noise = Noise(&rand)
                let nx = -(by - ay) / length, ny = (bx - ax) / length
                for i in 0..<n {
                    let t = Double(i) / Double(n), o = noise(t) * jitter
                    let point = CGPoint(x: ax + (bx - ax) * t + nx * o, y: ay + (by - ay) * t + ny * o)
                    e == 0 && i == 0 ? path.move(to: point) : path.addLine(to: point)
                }
            }
            path.closeSubpath()
            return path
        }
    }
}

// MARK: - View

/// A generated cover, rendered off the main thread at the view's pixel size and cached. Shows the
/// cover's paper until it's ready. Use through `ArtworkView(.generated(seed:caption:))`.
struct GeneratedCover: View {
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    let seed: String
    let caption: CoverArt.Caption
    @State private var rendered: (key: String, image: CGImage)?

    var body: some View {
        GeometryReader { proxy in
            let dark = (theme.colorScheme ?? colorScheme) == .dark
            let pixels = Self.bucket(proxy.size.width * displayScale)
            let key = "\(seed)@\(pixels)\(dark)|\(caption.hashValue)"
            let image = rendered?.key == key ? rendered?.image : CoverArt.cached(seed: seed, caption: caption, pixels: pixels, dark: dark)
            ZStack {
                CoverArt.background(dark: dark)
                if let image {
                    Image(decorative: image, scale: displayScale)
                        .resizable()
                        .interpolation(.high)
                        .transition(.opacity)
                }
            }
            .task(id: key) {
                guard pixels > 0 else { return }
                // Keep a cache hit in state too: the cache can evict it later, and the task won't
                // run again while the key stays the same.
                if let hit = CoverArt.cached(seed: seed, caption: caption, pixels: pixels, dark: dark) {
                    rendered = (key, hit)
                    return
                }
                guard let image = await CoverArt.image(seed: seed, caption: caption, pixels: pixels, scale: displayScale, dark: dark) else { return }
                withAnimation(theme.motion.snappy) { rendered = (key, image) }
            }
        }
    }

    /// Rounds up to 32px so near-identical sizes share one cached render.
    private static func bucket(_ pixels: CGFloat) -> Int {
        Int((pixels / 32).rounded(.up)) * 32
    }
}

#Preview {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))]) {
            ForEach(0..<12, id: \.self) { i in
                ArtworkView(.generated(seed: CoverArt.seed(id: "preview-\(i)"), caption: .init(title: "Late Night", date: .now)))
            }
        }
        .padding()
    }
}
