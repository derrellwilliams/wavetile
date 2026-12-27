import SwiftUI

/// A scrolling detail page (album, playlist, collection, artist, episode) in two parts: its lead
/// (art, title, main buttons) and the rest (tracks, albums, notes). On iPhone Duo's inner display
/// in landscape (`Grid.isSpread`) they're two iPhone-wide pages either side of the fold, each
/// scrolling on its own, so nothing sits on the crease and the art stays in view. Anywhere else
/// it's one column, lead first, as on every iPhone.
public struct DetailSpread<Lead: View, Rest: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.gridContentWidth) private var contentWidth
    private let alignment: HorizontalAlignment
    private let spacing: CGFloat?
    private let lead: Lead
    private let rest: Rest

    /// `alignment` and `spacing` are the column's (nil spacing is one module), and each page's
    /// in a spread.
    public init(
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder lead: () -> Lead,
        @ViewBuilder rest: () -> Rest
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.lead = lead()
        self.rest = rest()
    }

    public var body: some View {
        let spacing = spacing ?? theme.grid.lines(1)
        if #available(iOS 27.1, *), theme.grid.isSpread(contentWidth) {
            ArrangementView {
                ScrollView {
                    VStack(alignment: alignment, spacing: spacing) { lead }
                        .padding(.bottom, theme.grid.tailSpace)
                }
                .scrollBounceBehavior(.basedOnSize)
                .modifier(SpreadPage(estimate: pageEstimate))
                .modifier(LeadingEdgeBleed())
            } secondary: {
                ScrollView {
                    VStack(alignment: alignment, spacing: spacing) { rest }
                        .padding(.top, theme.grid.headSpace)
                        .padding(.bottom, theme.grid.tailSpace)
                }
                .modifier(SpreadPage(estimate: pageEstimate))
            }
            // Side by side only: 28 columns is always landscape, but never let a closed phone
            // drop the second page.
            .arrangementViewStyle(.split.axes(.horizontal))
        } else {
            ScrollView {
                VStack(alignment: alignment, spacing: spacing) {
                    lead
                    rest
                }
                .padding(.bottom, theme.grid.tailSpace)
            }
        }
    }

    /// A page's content width before it's measured: half the window, less its own insets.
    private var pageEstimate: CGFloat {
        contentWidth / 2 - theme.spacing.screenInset
    }
}

/// The leading page runs to the screen's left edge, so `DetailHero`'s art fills its half edge to
/// edge, as Apple Music's does. Only left to right: the side bar is on the other edge.
private struct LeadingEdgeBleed: ViewModifier {
    @Environment(\.layoutDirection) private var layoutDirection

    func body(content: Content) -> some View {
        content.ignoresSafeArea(.container, edges: layoutDirection == .leftToRight ? .leading : [])
    }
}

/// One page of a spread: its own grid, 14 columns, so covers, shelves and rows lay out as on an
/// iPhone.
private struct SpreadPage: ViewModifier {
    @Environment(\.theme) private var theme
    let estimate: CGFloat
    @State private var width: CGFloat?

    func body(content: Content) -> some View {
        content
            .scrollIndicators(.hidden)
            .environment(\.gridContentWidth, width.map { $0 - 2 * theme.spacing.screenInset } ?? estimate)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
