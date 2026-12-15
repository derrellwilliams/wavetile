import Nuke
import NukeUI
import SwiftUI

/// A smaller alternative to `ArtworkHero`: the art as a centered square over a very abstract
/// blur of the same art, darkened by a scrim. The color fills the whole area behind the art and
/// only fades into the page below it. Used on episode pages, where full-width show art read too big.
public struct ArtworkSpotlight: View {
    @Environment(\.theme) private var theme
    private let artwork: ArtworkSource
    /// A fixed size, or nil for the spotlight cover (10 of 14 grid columns, centered).
    private let size: CGFloat?
    private let onFailure: (@MainActor @Sendable () -> Void)?

    /// Space below the art inside this view: two modules.
    /// How far the color runs past this view, behind the title, while it fades out.
    private let overhang: CGFloat = 120
    /// Length of the fade; it starts just above the art's bottom edge.
    private let fade: CGFloat = 200
    /// How far the cover strip reaches above and below the backdrop's bottom edge.
    private let seamCover: CGFloat = 2

    /// `onFailure` runs when the art can't be loaded, so the caller can try another URL.
    public init(artwork: ArtworkSource, size: CGFloat? = nil, onFailure: (@MainActor @Sendable () -> Void)? = nil) {
        self.artwork = artwork
        self.size = size
        self.onFailure = onFailure
    }

    public var body: some View {
        ArtworkView(artwork, cornerRadius: theme.radius.small, onFailure: onFailure)
            .modifier(SpotlightSize(size: size))
            .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
            // Clears the status bar and the navigation bar's buttons (the page runs under them),
            // with room to breathe below the grouped toolbar actions: six modules.
            .padding(.top, theme.grid.lines(6))
            .padding(.bottom, theme.grid.sectionSpace)
            .frame(maxWidth: .infinity)
            // Extends below the view so the fade can be long without pushing the title down.
            .background(alignment: .top) { backdrop.padding(.bottom, -overhang) }
            .accessibilityElement(children: .contain)
    }

    private var backdrop: some View {
        GeometryReader { proxy in
            // Oversized so the blur's soft edges fall outside the clip.
            let side = max(proxy.size.width, proxy.size.height) * 1.5
            blurredArt
                .frame(width: side, height: side)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .clipped()
        // Dark screen in both themes, so the art stands off it and the bar buttons stay legible.
        .overlay(Color.black.opacity(0.2))
        .overlay(alignment: .bottom) {
            // Eased (smoothstep) rather than linear, so there's no visible line where it starts.
            LinearGradient(
                stops: stride(from: 0.0, through: 1.0, by: 0.125).map { t in
                    .init(color: theme.palette.background.opacity(t * t * (3 - 2 * t)), location: t)
                },
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: fade)
        }
        // While a zoom transition scales the page, the backdrop's bottom edge lands between pixels
        // and its antialiased last row lets a light line of the blurred art through the fade (most
        // on light art). A strip of the background straddling the edge hides it, as in `ArtworkHero`.
        .overlay(alignment: .bottom) {
            theme.palette.background
                .frame(height: seamCover * 2)
                .offset(y: seamCover)
        }
        .accessibilityHidden(true)
    }

    /// Heavy enough that the art reads only as its colors. The blur is baked into a 64px copy
    /// once (and cached), then scaled up, instead of blurring the full-size art live while the page scrolls.
    @ViewBuilder private var blurredArt: some View {
        switch artwork {
        case let .url(url), let .unsized(url, _):
            let size = CGSize(width: 64, height: 64)
            let request = url.map {
                ImageRequest(url: $0, processors: [.resize(size: size, unit: .pixels, contentMode: .aspectFill, crop: true), .gaussianBlur(radius: 8)])
            }
            LazyImage(request: request, transaction: Transaction(animation: theme.motion.snappy)) { state in
                if let image = state.image { image.resizable().scaledToFill() }
            }
        case .placeholder, .generated:
            ArtworkView(artwork, cornerRadius: 0).blur(radius: 80)
        }
    }
}

/// A fixed square, or the grid's spotlight cover.
private struct SpotlightSize: ViewModifier {
    @Environment(\.theme) private var theme
    let size: CGFloat?

    func body(content: Content) -> some View {
        if let size {
            content.frame(width: size, height: size)
        } else {
            content.gridSpan(theme.grid.spotlightCover, square: true)
        }
    }
}
