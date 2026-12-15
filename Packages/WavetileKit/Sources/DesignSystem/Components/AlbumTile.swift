import SwiftUI

/// Album artwork with title and subtitle, used in shelves and grids.
public struct AlbumTile: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let title: String
    private let subtitle: String
    private let artwork: ArtworkSource
    private let subtitleIsMetadata: Bool
    private let isDownloaded: Bool

    /// `subtitle` is a name (artist, author) in Inter; `subtitleIsMetadata` sets it in mono
    /// instead, for counts. `isDownloaded` puts the download mark on the artwork: something in it
    /// plays offline.
    public init(title: String, subtitle: String, artwork: ArtworkSource, subtitleIsMetadata: Bool = false, isDownloaded: Bool = false) {
        self.title = title
        self.subtitle = subtitle
        self.artwork = artwork
        self.subtitleIsMetadata = subtitleIsMetadata
        self.isDownloaded = isDownloaded
    }

    public var body: some View {
        // Title and artist stack on their 20pt lines; the artwork keeps two sub-units above them, so
        // the caption block is 48pt and a grid's row gap is the gutter plus that block.
        VStack(alignment: .leading, spacing: 0) {
            ArtworkView(artwork)
                // Shadow from a plain shape behind the art, not the clipped image itself: a known
                // path is cheap to blur, where an image's shadow needs an offscreen pass per tile.
                .background {
                    RoundedRectangle(cornerRadius: theme.radius.artwork, style: .continuous)
                        .fill(theme.palette.background)
                        .shadow(color: .black.opacity(theme.artwork.shadowOpacity), radius: theme.artwork.shadowRadius, y: 4)
                }
                .downloadMarked(isDownloaded)
                .padding(.bottom, theme.spacing.sm)
            Text(title)
                .textStyle(.itemTitle)
                .foregroundStyle(theme.palette.textPrimary)
                .accessibilityIdentifier("albumTile")
            Text(subtitle)
                .textStyle(subtitleIsMetadata ? .itemMetadata : .itemSubtitle)
                .foregroundStyle(theme.palette.textSecondary)
                .accessibilityIdentifier("albumTile")
        }
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
        // A tile is a fixed number of grid columns, so at the accessibility sizes a caption breaks
        // mid-word ("America / n"). Captions stop growing at the largest regular size; the lines
        // above still allow three, and everything else on screen keeps scaling.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isDownloaded ? "Downloaded" : "")
        // Lets UI tests recognize tiles (single-line titles truncate by design at normal sizes).
        .accessibilityIdentifier("albumTile")
    }
}

/// Artwork alone, no labels, for a two-row grid that scrolls sideways (Home's Recently Played). The
/// title and artist aren't drawn but VoiceOver reads them.
public struct CompactAlbumTile: View {
    @Environment(\.theme) private var theme
    private let title: String
    private let subtitle: String
    private let artwork: ArtworkSource
    private let isDownloaded: Bool

    public init(title: String, subtitle: String, artwork: ArtworkSource, isDownloaded: Bool = false) {
        self.title = title
        self.subtitle = subtitle
        self.artwork = artwork
        self.isDownloaded = isDownloaded
    }

    public var body: some View {
        ArtworkView(artwork)
            // Small, so it stays out of the way on small art; top-right like every tile.
            .overlay(alignment: .topTrailing) {
                if isDownloaded { DownloadMark(isCompact: true).padding(theme.spacing.xs) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([title, subtitle].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityValue(isDownloaded ? "Downloaded" : "")
            .accessibilityIdentifier("albumTile")
    }
}

/// Marks artwork whose album, playlist or collection plays offline: the download icon on a dark
/// grey disc, shown online and offline alike so what plays without a connection is never a guess.
public struct DownloadMark: View {
    @Environment(\.theme) private var theme
    private let isCompact: Bool

    /// `isCompact` draws the smaller mark for a compact tile's small artwork.
    public init(isCompact: Bool = false) {
        self.isCompact = isCompact
    }

    public var body: some View {
        let icon = isCompact ? theme.artwork.compactDownloadMarkIcon : theme.artwork.downloadMarkIcon
        let disc = isCompact ? theme.artwork.compactDownloadMark : theme.artwork.downloadMark
        Glyph.downloads.image
            .resizable()
            .frame(width: icon, height: icon)
            .foregroundStyle(theme.palette.downloadMarkIcon)
            .frame(width: disc, height: disc)
            .background(theme.palette.downloadMark, in: .circle)
            .accessibilityHidden(true)
    }
}

public extension View {
    /// Puts the download mark in the top-right corner of this artwork when `isDownloaded`.
    func downloadMarked(_ isDownloaded: Bool) -> some View {
        modifier(DownloadMarked(isDownloaded: isDownloaded))
    }
}

private struct DownloadMarked: ViewModifier {
    @Environment(\.theme) private var theme
    let isDownloaded: Bool

    func body(content: Content) -> some View {
        content.overlay(alignment: .topTrailing) {
            if isDownloaded { DownloadMark().padding(theme.spacing.sm) }
        }
    }
}

#Preview {
    HStack(spacing: 16) {
        AlbumTile(title: "In Rainbows", subtitle: "Radiohead", artwork: .placeholder(seed: 3))
        AlbumTile(title: "Kid A", subtitle: "Radiohead", artwork: .placeholder(seed: 4), isDownloaded: true)
    }
    .frame(width: 336)
    .padding()
}

#Preview("Compact") {
    Grid(horizontalSpacing: Theme.dark.spacing.sm, verticalSpacing: Theme.dark.spacing.sm) {
        GridRow {
            CompactAlbumTile(title: "In Rainbows", subtitle: "Radiohead", artwork: .placeholder(seed: 3))
            CompactAlbumTile(title: "No Depression in Heaven", subtitle: "Midwife", artwork: .placeholder(seed: 4), isDownloaded: true)
        }
    }
    .padding()
}
