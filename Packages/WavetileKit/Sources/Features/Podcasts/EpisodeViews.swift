import DesignSystem
import Playback
import Podcasts
import SwiftUI

/// An episode in a list: date, title, summary, and a play pill with time left, like Apple
/// Podcasts. Tapping the row opens the episode; the pill plays or pauses it.
struct EpisodeRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.pushPodcastRoute) private var push
    @Environment(\.episodePlaySource) private var playSource
    let item: EpisodeItem
    /// Hidden on the show's own page.
    var showsArtwork = true

    var body: some View {
        // A tap gesture, not a Button: the play pill and ⋯ menu inside must stay tappable.
        // The art's top meets the caption's cap height; the text stacks on its own lines.
        HStack(alignment: .firstTextBaseline, spacing: theme.grid.gutter) {
            if showsArtwork {
                ArtworkView(.unsized(item.artworkURL, maxPixelWidth: 168), cornerRadius: theme.radius.small)
                    .gridSpan(theme.grid.smallCover, square: true)
                    .capAligned(to: .caption)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(caption)
                    .textStyle(.caption)
                    .foregroundStyle(theme.palette.textSecondary)
                    .textCase(.uppercase)
                Text(item.episode.title)
                    .textStyle(.body)
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                if !item.episode.summary.isEmpty {
                    Text(item.episode.summary)
                        .textStyle(.itemSubtitle)
                        .foregroundStyle(theme.palette.textSecondary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 2)
                }
                HStack(spacing: theme.spacing.sm) {
                    EpisodePlayButton(item: item)
                    EpisodeDownloadBadge(episodeID: item.id)
                    if item.episode.isSaved {
                        Glyph.saved.image
                            .resizable()
                            .frame(width: theme.artwork.rowStatusIcon, height: theme.artwork.rowStatusIcon)
                            .foregroundStyle(theme.palette.accent)
                            .accessibilityLabel("Saved")
                    }
                    Spacer(minLength: 0)
                    EpisodeMenuButton(item: item)
                }
                .padding(.top, theme.spacing.sm)
            }
            .multilineTextAlignment(.leading)
        }
        .padding(.vertical, theme.spacing.md)
        .contentShape(.rect)
        .onTapGesture { push(.episode(id: item.id, playSource: playSource)) }
        .opacity(item.episode.isPlayed ? 0.6 : 1)
        .contextMenu { EpisodeMenu(item: item) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Show Episode") { push(.episode(id: item.id, playSource: playSource)) }
    }

    private var caption: String {
        let date = EpisodeFormat.date(item.episode.publishedAt)
        return showsArtwork ? [date, item.show.title].filter { !$0.isEmpty }.joined(separator: " · ") : date
    }
}

/// Play/pause pill with progress and time left.
struct EpisodePlayButton: View {
    @Environment(\.theme) private var theme
    @Environment(AudioPlayer.self) private var player
    @Environment(PodcastsStore.self) private var podcasts
    @Environment(\.episodePlaySource) private var playSource
    let item: EpisodeItem
    @State private var taps = 0

    private var isCurrent: Bool { player.current?.trackID == item.id }
    private var isPlaying: Bool { isCurrent && player.isPlaying }

    var body: some View {
        Button {
            taps += 1
            if isCurrent { player.togglePlayPause() } else { podcasts.play(item, source: playSource) }
        } label: {
            HStack(spacing: theme.spacing.xs) {
                (isPlaying ? Glyph.pause : Glyph.play).image
                    .resizable()
                    .frame(width: theme.artwork.pillIcon, height: theme.artwork.pillIcon)
                if item.episode.isInProgress && !isCurrent {
                    ProgressView(value: item.episode.progress)
                        .progressViewStyle(.linear)
                        .tint(theme.palette.accent)
                        .frame(width: theme.artwork.pillProgress)
                }
                Text(isCurrent ? liveStatus : EpisodeFormat.status(item.episode))
                    .textStyle(.monoCaption)
            }
        }
        .buttonStyle(.tinted(.small))
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
        .accessibilityValue(EpisodeFormat.status(item.episode))
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    private var liveStatus: String {
        guard player.duration > 0 else { return EpisodeFormat.status(item.episode) }
        return "\(EpisodeFormat.length(max(player.duration - player.currentTime, 0))) left"
    }
}

/// Small download state glyph: progress ring while downloading, check when done.
struct EpisodeDownloadBadge: View {
    @Environment(\.theme) private var theme
    @Environment(PodcastsStore.self) private var podcasts
    let episodeID: String

    var body: some View {
        if let record = podcasts.downloadStates[episodeID] {
            DownloadIcon(state: record.indicator, title: record.indicator.episodeTitle, size: theme.artwork.rowStatusIcon)
                .foregroundStyle(theme.palette.textSecondary)
        }
    }
}

/// The episode page's toolbar download control, matching albums' `DownloadButton`:
/// download → progress ring (menu to cancel) → downloaded (menu to remove).
struct EpisodeDownloadButton: View {
    @Environment(\.theme) private var theme
    @Environment(PodcastsStore.self) private var podcasts
    let item: EpisodeItem
    @State private var showStatus = false

    private var indicator: DownloadIndicator { podcasts.downloadStates[item.id]?.indicator ?? .none }

    var body: some View {
        Group {
            switch indicator {
            case .done:
                Menu {
                    Button("Remove Download", glyph: .trash, role: .destructive) { podcasts.removeDownload(item.id) }
                } label: {
                    DownloadIcon(state: indicator, title: indicator.episodeTitle)
                }
            case .inProgress:
                // Like an album's progress ring: the status sheet, where cancelling is confirmed.
                Button { showStatus = true } label: {
                    DownloadIcon(state: indicator, title: indicator.episodeTitle)
                }
            case .none, .failed:
                Button { podcasts.download(item) } label: {
                    DownloadIcon(state: indicator, title: indicator.episodeTitle)
                }
            }
        }
        // On the control: a Menu drops its label's accessibility label (see `DownloadButton`).
        .accessibilityLabel(indicator.episodeTitle)
        .accessibilityHint(indicator.isInProgress ? "Shows download status" : "")
        .sheet(isPresented: $showStatus) { EpisodeDownloadStatusSheet(episodeID: item.id) }
        // Stays open on a failure, where it shows why; closes once finished or removed.
        .onChange(of: indicator) { _, new in
            switch new {
            case .done, .none: showStatus = false
            case .inProgress, .failed: break
            }
        }
        .animation(theme.motion.smooth, value: indicator)
        .sensoryFeedback(.success, trigger: indicator == .done) { _, done in done }
    }
}

/// An episode download's progress and its cancel, the twin of `DownloadStatusSheet`.
struct EpisodeDownloadStatusSheet: View {
    @Environment(\.theme) private var theme
    @Environment(PodcastsStore.self) private var podcasts
    @Environment(\.dismiss) private var dismiss
    let episodeID: String
    @State private var confirmCancel = false

    private var record: EpisodeDownloadRecord? { podcasts.downloadStates[episodeID] }

    private var message: String {
        guard let record else { return "Not downloading" }
        switch record.state {
        case .queued: return Connectivity.shared.hasNetwork ? "Waiting to start" : "Waiting for a network connection"
        case .downloading:
            let received = ByteCountFormatter.string(fromByteCount: record.bytes, countStyle: .file)
            return record.bytes > 0 ? "Downloading · \(received) received" : "Downloading"
        case .done: return "Downloaded"
        case .failed: return record.error ?? "The download failed"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(message)
                    if let record, record.state == .downloading, record.progress.isFinite {
                        Text("\(Int(min(max(record.progress, 0), 1) * 100))% downloaded")
                            .textStyle(.itemMetadata)
                    }
                }
                Section {
                    Button("Cancel and Remove Download", role: .destructive) { confirmCancel = true }
                }
            }
            .textStyle(.itemTitle)
            .navigationTitle("Download Status")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Remove this download?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Remove Download", role: .destructive) {
                    podcasts.removeDownload(episodeID)
                    dismiss()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

extension EpisodeDownloadRecord {
    var indicator: DownloadIndicator {
        switch state {
        case .queued, .downloading: .inProgress(progress)
        case .done: .done
        case .failed: .failed
        }
    }
}

extension DownloadIndicator {
    var episodeTitle: String {
        switch self {
        case .none: "Download"
        case let .inProgress(progress): "Downloading \(Int(progress * 100))%"
        case .done: "Downloaded"
        case .failed: "Download Failed, Retry"
        }
    }
}

/// The ⋯ button on an episode, with the same actions as its long-press menu.
struct EpisodeMenuButton: View {
    @Environment(\.theme) private var theme
    let item: EpisodeItem

    var body: some View {
        Menu {
            EpisodeMenu(item: item)
        } label: {
            Glyph.more.image
                .foregroundStyle(theme.palette.accent)
                .frame(width: theme.grid.minTapTarget, height: theme.grid.minTapTarget)
                .contentShape(.rect)
        }
        .accessibilityLabel("More for \(item.episode.title)")
    }
}

/// Episode actions: play, Up Next, download, save, played state, and go to show.
struct EpisodeMenu: View {
    @Environment(PodcastsStore.self) private var podcasts
    @Environment(AudioPlayer.self) private var player
    @Environment(\.pushPodcastRoute) private var push
    @Environment(\.episodePlaySource) private var playSource
    let item: EpisodeItem
    var includeGoToShow = true

    var body: some View {
        let episode = item.episode
        Button(episode.isInProgress ? "Resume" : "Play", glyph: .play) { podcasts.play(item, source: playSource) }
        Button("Play Next", glyph: .playNext) { podcasts.playNext(item) }
        Button("Play Last", glyph: .addToQueue) { podcasts.playLast(item) }
        Divider()
        switch podcasts.downloadStates[item.id]?.state {
        case .done?:
            Button("Remove Download", glyph: .trash, role: .destructive) { podcasts.removeDownload(item.id) }
        case .queued?, .downloading?:
            Button("Cancel Download", glyph: .close) { podcasts.removeDownload(item.id) }
        case .failed?, nil:
            Button("Download", glyph: .download) { podcasts.download(item) }
        }
        Button(episode.isSaved ? "Unsave" : "Save Episode", glyph: episode.isSaved ? .saved : .save) {
            podcasts.setSaved(item.id, !episode.isSaved)
        }
        Button(episode.isPlayed ? "Mark as Unplayed" : "Mark as Played", glyph: .check) {
            podcasts.setPlayed([item.id], !episode.isPlayed)
        }
        if includeGoToShow {
            Divider()
            Button("Go to Show", glyph: .podcasts) { push(.show(ShowRoute(item.show))) }
        }
    }
}

/// An episode tile for podcast shelves: art, title, show and time left.
struct EpisodeCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.pushPodcastRoute) private var push
    @Environment(\.zoomNamespace) private var zoom
    @Environment(\.episodePlaySource) private var playSource
    let item: EpisodeItem
    /// Disambiguates the same episode on several shelves of one screen.
    var context = ""
    /// Time left under the show; off on Home.
    var showsStatus = true

    var body: some View {
        let sourceID = "\(context)-\(item.id)"
        // A button, not a tap gesture, so the card presses in under the finger like album tiles.
        Button { push(.episode(id: item.id, sourceID: sourceID, playSource: playSource)) } label: {
            // As an album tile: two sub-units under the art, then the text on its 20pt lines.
            VStack(alignment: .leading, spacing: 0) {
                ArtworkView(.unsized(item.artworkURL, maxPixelWidth: 840), cornerRadius: theme.radius.small)
                    .padding(.bottom, theme.spacing.sm)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.episode.title)
                        .textStyle(.itemTitle)
                        .foregroundStyle(theme.palette.textPrimary)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                    Text(item.show.title)
                        .textStyle(.itemSubtitle)
                        .foregroundStyle(theme.palette.textSecondary)
                        .lineLimit(1)
                }
                // Time left as plain text, matching album tiles; tapping the card opens the episode.
                if showsStatus {
                    Text(EpisodeFormat.status(item.episode))
                        .textStyle(.itemMetadata)
                        .foregroundStyle(theme.palette.textSecondary)
                }
            }
            .contentShape(.rect)
            .zoomSource(sourceID, in: zoom)
        }
        .buttonStyle(.pressable)
        .contextMenu { EpisodeMenu(item: item) }
    }
}

/// Show art with title and a new-episode count, for grids and shelves.
struct ShowTile: View {
    @Environment(\.theme) private var theme
    let title: String
    let subtitle: String
    let artworkURL: URL?
    var newCount = 0

    var body: some View {
        AlbumTile(title: title, subtitle: subtitle, artwork: .unsized(artworkURL, maxPixelWidth: 480))
            .overlay(alignment: .topTrailing) {
                if newCount > 0 {
                    Badge("\(newCount)")
                        .padding(theme.spacing.xs)
                        .accessibilityLabel("\(newCount) new episodes")
                }
            }
    }
}
