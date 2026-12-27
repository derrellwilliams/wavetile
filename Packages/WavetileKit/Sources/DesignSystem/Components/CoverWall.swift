import SwiftUI

/// A wall of generated covers that fills its space and drifts behind the sign-in screen: medium
/// covers on the grid's columns, running off both edges, each column moving against its neighbors.
///
/// Always the dark covers, in both themes: pale paper is too bright behind a form. It's
/// decoration: hidden from VoiceOver, and still with Reduce Motion.
public struct CoverWall: View {
    @Environment(\.theme) private var theme
    @Environment(\.gridContentWidth) private var contentWidth
    @Environment(\.hasSideBar) private var hasSideBar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    /// Points per second: slow enough to sit behind a form.
    private static let speed = 10.0
    /// Covers in a column before it repeats: taller than any iPhone's wall.
    private static let rows = 7
    /// Where each column starts in its loop, as a share of it, so no two line up.
    private static let offsets = [0.55, 0.12, 0.38, 0.05, 0.7]

    public init() {}

    public var body: some View {
        let side = theme.grid.span(theme.grid.mediumCover, in: contentWidth)
        let step = side + theme.grid.gutter
        // One column off the left edge, then as many as reach the right one: three whole columns and
        // part of a fourth on an iPhone in portrait, more in a wider window. One more where the wall
        // runs on under the side bar's strip, which the content width leaves out.
        let columns = -1...(max(0, Int((contentWidth + 2 * theme.spacing.screenInset) / step)) + (hasSideBar ? 1 : 0))
        // Takes the space it's given; the columns overflow it and are clipped.
        Color.clear
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(columns), id: \.self) { column in
                        let index = column - columns.lowerBound
                        Drift(
                            loop: step * CGFloat(Self.rows),
                            offset: Self.offsets[index % Self.offsets.count],
                            speed: index.isMultiple(of: 2) ? Self.speed : -Self.speed,
                            start: start,
                            isPaused: reduceMotion
                        ) {
                            covers(column: index, side: side)
                        }
                        .offset(x: theme.spacing.screenInset + CGFloat(column) * step)
                    }
                }
            }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The column's covers twice over, so the loop has no seam.
    private func covers(column: Int, side: CGFloat) -> some View {
        VStack(spacing: theme.grid.gutter) {
            ForEach(0..<Self.rows * 2, id: \.self) { index in
                let row = index % Self.rows
                GeneratedCover(seed: CoverArt.seed(id: "wall-\(column)-\(row)"), caption: .init())
                    .environment(\.theme, .dark)
                    // A cover's paper is the dark canvas's own color; a light wash gives each tile its edge.
                    .overlay(Theme.dark.palette.tint.opacity(0.5))
                    .frame(width: side, height: side)
            }
        }
    }
}

/// Moves its content up (or down, at a negative speed) forever, repeating every `loop` points. The
/// content is built once; only its offset changes per frame.
private struct Drift<Content: View>: View {
    let loop: CGFloat
    let offset: Double
    let speed: Double
    let start: Date
    let isPaused: Bool
    @ViewBuilder let content: Content

    var body: some View {
        TimelineView(.animation(paused: isPaused)) { context in
            let elapsed = isPaused ? 0 : context.date.timeIntervalSince(start)
            content.offset(y: -Self.position(offset: offset * loop, travelled: elapsed * speed, loop: loop))
        }
    }

    /// In 0..<loop, whichever way it moves.
    private static func position(offset: Double, travelled: Double, loop: Double) -> Double {
        guard loop > 0 else { return 0 }
        let position = (offset + travelled).truncatingRemainder(dividingBy: loop)
        return position < 0 ? position + loop : position
    }
}

#Preview {
    CoverWall()
        .background(Theme.dark.palette.background)
}
