import SwiftUI

/// Contents of the tab bar bottom accessory. The system supplies the Liquid Glass capsule;
/// this view adapts to the `.inline` placement when the tab bar minimizes on scroll.
public struct MiniPlayerBar: View {
    @Environment(\.theme) private var theme
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    private let title: String
    private let subtitle: String
    private let artwork: ArtworkSource
    private let isPlaying: Bool
    private let nextGlyph: Glyph
    private let nextTitle: String
    private let onPlayPause: () -> Void
    private let onNext: () -> Void
    /// Haptics follow the tap, not `isPlaying`, which also changes on interruptions and remote commands.
    @State private var playPausePresses = 0

    public init(
        title: String,
        subtitle: String,
        artwork: ArtworkSource,
        isPlaying: Bool,
        nextGlyph: Glyph = .next,
        nextTitle: String = "Next",
        onPlayPause: @escaping () -> Void,
        onNext: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.artwork = artwork
        self.isPlaying = isPlaying
        self.nextGlyph = nextGlyph
        self.nextTitle = nextTitle
        self.onPlayPause = onPlayPause
        self.onNext = onNext
    }

    public var body: some View {
        HStack(spacing: theme.spacing.md) {
            ArtworkView(artwork)
                .frame(width: theme.artwork.miniPlayerThumbnail)
            VStack(alignment: .leading, spacing: 0) {
                // Explicit: the accessory's glass picks its own text color, which turned white
                // (invisible) over the Light theme's tan.
                Text(title)
                    .textStyle(.itemTitle)
                    .foregroundStyle(theme.palette.textPrimary)
                if placement != .inline {
                    Text(subtitle)
                        .textStyle(.caption)
                        // The main tan, like the title: the subtle tan washed out when the glass
                        // turns light over light artwork.
                        .foregroundStyle(theme.palette.textPrimary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Button {
                playPausePresses += 1
                onPlayPause()
            } label: {
                Label(isPlaying ? "Pause" : "Play", glyph: isPlaying ? .pause : .play)
                    .id(isPlaying)
                    .transition(.iconSwap)
            }
                .animation(theme.motion.snappy, value: isPlaying)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
            if placement != .inline {
                Button(nextTitle, glyph: nextGlyph, action: onNext)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
        }
        // The system fixes the capsule's height, so larger text would be cut off at its edges.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .tint(theme.palette.accent)
        .foregroundStyle(theme.palette.accent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Now playing: \(title), \(subtitle)")
        .padding(.horizontal, theme.spacing.md)
        .sensoryFeedback(.selection, trigger: playPausePresses)
    }
}

#Preview {
    @Previewable @State var isPlaying = true
    TabView {
        Tab { Text("Home") } label: { Label("Home", glyph: .home) }
        Tab { Text("Music") } label: { Label("Music", glyph: .library) }
    }
    .tabViewBottomAccessory {
        MiniPlayerBar(
            title: "Weird Fishes/Arpeggi",
            subtitle: "Radiohead",
            artwork: .placeholder(seed: 5),
            isPlaying: isPlaying,
            onPlayPause: { isPlaying.toggle() },
            onNext: {}
        )
    }
}
