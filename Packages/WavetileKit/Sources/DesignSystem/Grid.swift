import SwiftUI

public extension EnvironmentValues {
    /// The grid's content width: the window's width minus both screen insets. `RootView` measures
    /// it once (`measuresGridContentWidth()`), so a span means the same width on every screen.
    @Entry var gridContentWidth: CGFloat = 362
}

public extension View {
    /// Sets a text style: its font and its line height on the grid (`Theme.TextStyle`).
    func textStyle(_ style: Theme.TextStyle) -> some View {
        modifier(TextStyleModifier(style: style))
    }

    /// Sizes the view to `columns` grid columns and the gutters between them (`Theme.Grid`), as a
    /// square when `square` is set (covers).
    func gridSpan(_ columns: CGFloat, square: Bool = false) -> some View {
        modifier(GridSpan(columns: columns, square: square))
    }

    /// Caps running text at the grid's reading measure (`Grid.readingMeasure` characters of body
    /// text), scaling with Dynamic Type. Headings don't use it.
    func readingMeasure() -> some View {
        modifier(ReadingMeasure())
    }

    /// For artwork beside text in an `HStack(alignment: .firstTextBaseline)`: puts this view's top
    /// on the cap height of the first line in `style`, as images meet type in Müller-Brockmann's
    /// grids. (Its bottom meets the last baseline in `.lastTextBaseline` stacks by default.)
    func capAligned(to style: Theme.TextStyle) -> some View {
        modifier(CapAligned(style: style))
    }

    /// For an icon beside text in an `HStack(alignment: .firstTextBaseline)`: centers this view on
    /// the capitals of the first line in `style`, so it stays on that line when the text wraps.
    func capCentered(on style: Theme.TextStyle) -> some View {
        modifier(CapCentered(style: style))
    }

    /// Publishes this view's width, minus the screen insets, as `gridContentWidth`. Applied once,
    /// at the root.
    func measuresGridContentWidth() -> some View {
        modifier(GridContentWidthReader())
    }
}

private struct TextStyleModifier: ViewModifier {
    @Environment(\.theme) private var theme
    let style: Theme.TextStyle

    func body(content: Content) -> some View {
        content
            .font(theme.typography.font(style))
            // A multiple of the point size, so the line height scales with Dynamic Type.
            .lineHeight(.multiple(factor: style.lineHeight / style.size))
    }
}

private struct CapAligned: ViewModifier {
    let style: Theme.TextStyle
    /// Dynamic Type's scale for the style's own text style, applied to its cap height.
    @ScaledMetric private var scale: CGFloat

    init(style: Theme.TextStyle) {
        self.style = style
        _scale = ScaledMetric(wrappedValue: 1, relativeTo: style.dynamicTypeStyle)
    }

    func body(content: Content) -> some View {
        let capHeight = style.capHeight * scale
        return content.alignmentGuide(.firstTextBaseline) { _ in capHeight }
    }
}

private struct CapCentered: ViewModifier {
    let style: Theme.TextStyle
    /// Dynamic Type's scale for the style's own text style, applied to its cap height.
    @ScaledMetric private var scale: CGFloat

    init(style: Theme.TextStyle) {
        self.style = style
        _scale = ScaledMetric(wrappedValue: 1, relativeTo: style.dynamicTypeStyle)
    }

    func body(content: Content) -> some View {
        // From the middle of the caps down to their baseline.
        let offset = style.capHeight * scale / 2
        return content.alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + offset }
    }
}

private struct GridSpan: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.gridContentWidth) private var contentWidth
    let columns: CGFloat
    let square: Bool

    func body(content: Content) -> some View {
        let width = theme.grid.span(columns, in: contentWidth)
        content.frame(width: width, height: square ? width : nil)
    }
}

private struct ReadingMeasure: ViewModifier {
    @Environment(\.theme) private var theme
    /// Inter's average character width at body size, about half the point size.
    @ScaledMetric(relativeTo: .body) private var characterWidth = Theme.Typography.scale.body / 2

    func body(content: Content) -> some View {
        content.frame(maxWidth: theme.grid.readingMeasure * characterWidth, alignment: .leading)
    }
}

private struct GridContentWidthReader: ViewModifier {
    @Environment(\.theme) private var theme
    @State private var width: CGFloat?

    func body(content: Content) -> some View {
        content
            .environment(\.gridContentWidth, width.map { $0 - 2 * theme.spacing.screenInset } ?? EnvironmentValues().gridContentWidth)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// The grid drawn over the screen (debug `-gridOverlay`): the 14 columns inside the screen insets,
/// and a line every module from the top of the safe area, darker every fifth.
public struct GridOverlay: View {
    @Environment(\.theme) private var theme

    public init() {}

    public var body: some View {
        GeometryReader { proxy in
            let grid = theme.grid
            let inset = theme.spacing.screenInset
            let content = proxy.size.width - 2 * inset
            let column = grid.columnWidth(in: content)
            let accent = theme.palette.accent
            Canvas { context, size in
                for index in 0..<Int(grid.columns) {
                    let x = inset + CGFloat(index) * (column + grid.gutter)
                    context.fill(Path(CGRect(x: x, y: 0, width: column, height: size.height)), with: .color(accent.opacity(0.08)))
                }
                var line = 0
                var y: CGFloat = 0
                while y < size.height {
                    let path = Path(CGRect(x: 0, y: y, width: size.width, height: 0.5))
                    context.fill(path, with: .color(accent.opacity(line % 5 == 0 ? 0.45 : 0.2)))
                    y += grid.module
                    line += 1
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

public extension Theme.Grid {
    /// Space above a screen's first block: `head` modules.
    var headSpace: CGFloat { lines(head) }
    /// Space between shelves and sections: `section` modules.
    var sectionSpace: CGFloat { lines(section) }
    /// Space below a screen's last block: `tail` modules.
    var tailSpace: CGFloat { lines(tail) }

    /// Columns for a vertical grid of covers `span` grid columns wide (`halfCover`: 2-up), in a
    /// container already inset to the screen margins. Cells are separated by the gutter.
    func coverColumns(_ span: CGFloat) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: gutter, alignment: .top), count: max(1, Int(columns / span)))
    }
}
