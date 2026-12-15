import SwiftUI

/// Edge-to-edge square artwork at the top of a detail page. Its bottom edge fades into the
/// page background so the art doesn't end on a hard line.
public struct ArtworkHero: View {
    @Environment(\.theme) private var theme
    private let artwork: ArtworkSource
    private let fadesIntoPage: Bool

    /// `fadesIntoPage: false` shows the art whole, ending on its own edge. Playlists and
    /// collections use it: their generated covers carry a caption along the bottom.
    public init(artwork: ArtworkSource, fadesIntoPage: Bool = true) {
        self.artwork = artwork
        self.fadesIntoPage = fadesIntoPage
    }

    public var body: some View {
        ArtworkView(artwork, cornerRadius: 0)
            .overlay {
                if fadesIntoPage { fadeOverlay }
            }
            .overlay(alignment: .bottom) {
                if fadesIntoPage { seamCoverStrip }
            }
    }

    private var fadeOverlay: some View {
        Group {
                // Over the bottom 45%, eased (smoothstep) rather than linear: a linear fade shows a
                // line where it starts, most on light art.
                LinearGradient(stops: Self.fade.map { .init(color: theme.palette.background.opacity($0.opacity), location: $0.location) },
                               startPoint: .top, endPoint: .bottom)
        }
    }

    // While a zoom transition scales the page, the art's bottom edge lands between pixels and
    // its antialiased last row lets a light line of the cover through the fade. A strip of the
    // background straddling the edge hides it; below the edge it is background on background.
    private var seamCoverStrip: some View {
        theme.palette.background
            .frame(height: Self.seamCover * 2)
            .offset(y: Self.seamCover)
    }

    /// How far the cover strip reaches above and below the art's bottom edge.
    private static let seamCover: CGFloat = 2

    private static let fade: [(location: CGFloat, opacity: Double)] = (0...10).map { step in
        let t = Double(step) / 10
        return (0.55 + 0.45 * t, t * t * (3 - 2 * t))
    }
}
