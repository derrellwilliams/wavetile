import AVKit
import DesignSystem
import Playback
import Podcasts
import PreviewSupport
import SwiftUI

/// Full player. Presented as a sheet so swipe-down dismisses it, zooming out of the mini player;
/// full screen in a wide window (iPhone Duo's inner display), with the art and the controls on
/// either side of the fold.
/// Episodes swap the music controls for podcast ones: skip back/forward, speed, sleep timer
/// and chapters.
struct NowPlayingView: View {
    @ObserveInjection var inject
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.gridContentWidth) private var gridContentWidth
    @Environment(\.windowHeight) private var windowHeight
    @Environment(\.hasSideBar) private var hasSideBar
    @Environment(\.openPodcastRoute) private var openPodcastRoute
    @Environment(\.openLibraryRoute) private var openLibraryRoute
    @Environment(AudioPlayer.self) private var player
    @Environment(LibraryStore.self) private var store
    @Environment(PodcastsStore.self) private var podcasts
    @State private var showQueue = false
    @State private var showChapters = false
    @State private var playPausePresses = 0
    @State private var chapters: [Chapter] = []
    /// The playing song's artist and album pages, when the library has them.
    @State private var songRoutes = SongRoutes()
    /// This view's own width: a sheet opened before the phone unfolded is narrower than the window.
    @State private var width: CGFloat?
    /// The controls' height under the art, for fitting the art above them on a short display.
    @State private var controlsHeight: CGFloat = 0
    /// The content's natural height per window width; the sheet is sized to it.
    @State private var heights = PlayerHeights()

    private var isWide: Bool {
        theme.grid.isWide(width.map { $0 - 2 * theme.spacing.screenInset } ?? gridContentWidth)
    }

    private var isEpisode: Bool { player.current?.isEpisode == true }

    /// The queue and chapters open in the art's half instead of a sheet: the split layout (iPhone
    /// Duo's inner display), as other players show lyrics beside the controls.
    private var panelsInline: Bool {
        if #available(iOS 27.1, *) { isWide } else { false }
    }

    /// The list shown in the art's place, if any.
    private var inlinePanel: InlinePanel? {
        guard panelsInline else { return nil }
        if showQueue { return .queue }
        if showChapters, !chapters.isEmpty { return .chapters }
        return nil
    }

    private enum InlinePanel { case queue, chapters }

    /// A sheet's binding while the lists are sheets. When the phone unfolds with one open, it
    /// moves into the art's half: the sheet closes without clearing the flag. Folding closes a
    /// panel (`onChange(of: panelsInline)`) rather than opening a sheet nobody asked for.
    private func sheetBinding(_ flag: Binding<Bool>) -> Binding<Bool> {
        Binding(
            get: { flag.wrappedValue && !panelsInline },
            set: { if !$0, !panelsInline { flag.wrappedValue = false } }
        )
    }

    private func openQueue() {
        if panelsInline {
            showChapters = false
            showQueue.toggle()
        } else {
            showQueue = true
        }
    }

    private func openChapters() {
        if panelsInline {
            showQueue = false
            showChapters.toggle()
        } else {
            showChapters = true
        }
    }

    /// The current chapter's label only ever shows the list (the Chapters button toggles it).
    private func showChaptersList() {
        showQueue = false
        showChapters = true
    }

    var body: some View {
        let contentHeight = heights[gridContentWidth]
        layout
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .presentationDetents(contentHeight > 0 && !isWide ? [.height(contentHeight)] : [.large])
        .background(theme.palette.background.ignoresSafeArea())
        .debugGridOverlay()
        .sheet(isPresented: sheetBinding($showQueue)) {
            QueueView()
                .presentationDetents([.medium, .large])
                .presentationBackground(theme.palette.background)
        }
        .sheet(isPresented: sheetBinding($showChapters)) {
            ChaptersSheet(chapters: chapters)
                .presentationDetents([.medium, .large])
                .presentationBackground(theme.palette.background)
        }
        .task(id: player.current?.trackID) { await loadChapters() }
        .onChange(of: player.current?.trackID, initial: true) {
            loadSongRoutes()
            // Chapters beside the art are the last episode's; the sheet keeps its own behavior.
            if panelsInline { showChapters = false }
        }
        .onChange(of: panelsInline) { _, inline in
            if !inline {
                showQueue = false
                showChapters = false
            }
        }
        // A sync can add the album or artist after the song started.
        .onChange(of: store.isSyncing) { _, syncing in if !syncing { loadSongRoutes() } }
        .enableInjection()
    }

    @ViewBuilder private var layout: some View {
        if #available(iOS 27.1, *), isWide {
            // Art first: on the left when the fold runs down the screen, on top when it runs across,
            // which leaves the controls on the half that lies flat when the phone is propped up.
            ArrangementView {
                if let inlinePanel {
                    panel(inlinePanel)
                        .transition(.opacity)
                } else {
                    artwork(cornerRadius: theme.radius.artwork)
                        .aspectRatio(1, contentMode: .fit)
                        .padding(theme.spacing.screenInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                }
            } secondary: {
                ScrollView {
                    controls.formWidth()
                }
                .defaultScrollAnchor(.center, for: .alignment)
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
            .arrangementViewStyle(.split)
            .animation(theme.motion.smooth, value: inlinePanel)
            .overlay(alignment: .topLeading) { closeButton }
        } else {
            // Fixed spacing, with the sheet sized to fit; scrolls only when large text makes it taller
            // than the screen (instead of squeezing and clipping the text).
            ScrollView {
                content
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[gridContentWidth] = $0 }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            // The artwork starts at the sheet's top edge.
            .ignoresSafeArea(.container, edges: .top)
        }
    }

    /// The cover's side where the full-width square and the controls don't both fit: iPhone Duo
    /// closed, which is nearly as wide as it is tall. As Apple Music does there, the whole cover
    /// shows as a card, centered in the room above the controls and clear of Close, rather than
    /// cropped. At least half the width; past that the page scrolls.
    private var fittedArtSide: CGFloat? {
        guard hasSideBar, let width, controlsHeight > 0, windowHeight > 0 else { return nil }
        let room = windowHeight - controlsHeight - theme.grid.headSpace
        guard room < width else { return nil }
        let clearOfClose = width - 2 * (theme.spacing.screenInset + TintedBar.size + theme.spacing.sm)
        return max(min(room, clearOfClose), width / 2)
    }

    private func loadChapters() async {
        chapters = []
        guard let track = player.current, track.isEpisode,
              let item = try? podcasts.database.episodeNow(id: track.trackID)
        else { return }
        let loaded = await podcasts.chapters(for: item.episode)
        guard !Task.isCancelled else { return }
        chapters = loaded
    }

    private func loadSongRoutes() {
        guard let track = player.current, !track.isEpisode else { songRoutes = SongRoutes(); return }
        let routes = store.songRoutes(
            albumID: track.albumID, albumTitle: track.albumTitle, albumArtist: track.artist,
            sourceID: "player-\(track.trackID)"
        )
        // The route resolves the album artist, which can differ from the displayed performer
        // on compilations and collaborations. Only link a name to its matching artist.
        let artist: LibraryRoute?
        if case let .artist(_, name) = routes.artist, name == track.artist {
            artist = routes.artist
        } else {
            artist = nil
        }
        songRoutes = SongRoutes(trackID: track.trackID, artist: artist, album: routes.album)
    }

    /// The routes for the playing song only: `onChange` runs after the next track's first frame,
    /// which mustn't link to the previous song's pages.
    private var currentRoutes: SongRoutes {
        songRoutes.trackID == player.current?.trackID ? songRoutes : SongRoutes()
    }

    /// The artwork edge to edge, flush with the sheet's top (the sheet's corners round it), with
    /// Close over it (on Duo's outer display, a card: `fittedArtSide`); then one column on the
    /// screen margins with fixed gaps: the info and playback controls, then the secondary
    /// controls in a capsule.
    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let side = fittedArtSide {
                    artwork(cornerRadius: theme.radius.artwork)
                        .frame(width: side, height: side)
                        .frame(maxWidth: .infinity)
                        .padding(.top, theme.grid.headSpace)
                } else {
                    artwork(cornerRadius: 0)
                        .clipped()
                }
            }
            .overlay(alignment: .topLeading) { closeButton }
            controls
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { controlsHeight = $0 }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: theme.grid.lines(1)) {
                info
                Scrubber(chapterStarts: chapters.map(\.start))
                transport
            }
            .padding(.vertical, theme.grid.lines(1))
            .padding(.horizontal, theme.spacing.screenInset)
            secondaryControls
                .padding(.horizontal, theme.spacing.lg)
                .background(theme.palette.tint, in: .capsule)
                .padding(.horizontal, theme.spacing.screenInset)
        }
        .padding(.bottom, theme.spacing.lg)
    }

    /// Two levels, as in other players: the title (22, main tan), then "Artist • Album", or the
    /// show for an episode (18, subtle). For a song, the artist and album are each a link to
    /// their page (one Text, so the line truncates as a whole).
    private var subtitle: AttributedString {
        guard let track = player.current else { return "" }
        if track.isEpisode { return AttributedString(track.albumTitle) }
        var parts: [AttributedString] = []
        let routes = currentRoutes
        if !track.artist.isEmpty { parts.append(Self.link(track.artist, routes.artist == nil ? nil : SongRoutes.artistURL)) }
        if !track.albumTitle.isEmpty { parts.append(Self.link(track.albumTitle, routes.album == nil ? nil : SongRoutes.albumURL)) }
        return parts.enumerated().reduce(into: AttributedString()) { line, part in
            if part.offset > 0 { line += AttributedString(" • ") }
            line += part.element
        }
    }

    private static func link(_ text: String, _ url: URL?) -> AttributedString {
        var string = AttributedString(text)
        string.link = url
        return string
    }

    private var info: some View {
        HStack(alignment: .bottom, spacing: theme.spacing.md) {
            // Title (28) + 8 + subtitle (24): three modules.
            VStack(alignment: .leading, spacing: theme.spacing.sm) {
                // An episode's title opens its page and the show name opens the show.
                linked(Text(player.current?.title ?? ""), to: .episode)
                    .textStyle(.title)
                    .foregroundStyle(theme.palette.textPrimary)
                    .accessibilityIdentifier("nowPlayingTitle")
                // An error takes the subtitle's line rather than adding one, and episodes always
                // keep a chapter line (blank until chapters load), so neither changes the sheet's height.
                Group {
                    if let error = player.errorMessage {
                        Label(error, glyph: .warning)
                            .transition(.opacity)
                    } else {
                        linked(Text(subtitle), to: .show)
                            // Links draw in the tint; keep them the subtitle's color.
                            .tint(theme.palette.textSecondary)
                            .environment(\.openURL, OpenURLAction { url in
                                openSongLink(url)
                                return .handled
                            })
                            .accessibilityIdentifier("nowPlayingSubtitle")
                            .accessibilityActions {
                                if let artist = currentRoutes.artist {
                                    Button("Go to Artist") { openLibraryRoute(artist) }
                                }
                                if let album = currentRoutes.album {
                                    Button("Go to Album") { openLibraryRoute(album) }
                                }
                            }
                    }
                }
                .textStyle(.lead)
                .foregroundStyle(theme.palette.textSecondary)
                if isEpisode {
                    CurrentChapterLabel(chapters: chapters) { showChaptersList() }
                }
            }
            .animation(theme.motion.smooth, value: player.errorMessage)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let track = player.current {
                if track.isEpisode {
                    SaveEpisodeButton(episodeID: track.trackID, size: theme.artwork.playerIcon)
                } else {
                    FavoriteButton(itemID: track.trackID, size: theme.artwork.playerIcon)
                }
            }
        }
        .contentTransition(.opacity)
        .animation(theme.motion.smooth, value: player.current?.queueID)
    }

    private enum Destination { case episode, show }

    /// The text as a link to the playing episode's page or show for an episode; plain for a song.
    @ViewBuilder private func linked(_ text: Text, to destination: Destination) -> some View {
        if isEpisode {
            Button { open(destination) } label: { text }
                .buttonStyle(.plain)
                .accessibilityHint(destination == .episode ? "Opens the episode page" : "Opens the show page")
        } else {
            text
        }
    }

    private func openSongLink(_ url: URL) {
        switch url {
        case SongRoutes.artistURL: if let artist = currentRoutes.artist { openLibraryRoute(artist) }
        case SongRoutes.albumURL: if let album = currentRoutes.album { openLibraryRoute(album) }
        default: break
        }
    }

    private func open(_ destination: Destination) {
        guard let track = player.current, track.isEpisode,
              let item = try? podcasts.database.episodeNow(id: track.trackID)
        else { return }
        openPodcastRoute(destination == .episode ? .episode(id: item.id) : .show(ShowRoute(item.show)))
    }

    /// The queue or chapters in the art's half: a title clear of Close, a button back to the
    /// art, and the same list as the sheet. Picking a chapter keeps it open, with that chapter lit.
    private func panel(_ panel: InlinePanel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: theme.spacing.md) {
                Text(panel == .queue ? "Queue" : "Chapters")
                    .textStyle(.sectionHeader)
                    .foregroundStyle(theme.palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    showQueue = false
                    showChapters = false
                } label: {
                    TintedBarIcon(panel == .queue ? "Hide Queue" : "Hide Chapters", glyph: .close)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(panel == .queue ? "Hide Queue" : "Hide Chapters")
            }
            // Level with Close, and clear of it.
            .padding(.leading, theme.spacing.screenInset + TintedBar.size + theme.spacing.md)
            .padding(.trailing, theme.spacing.screenInset)
            .padding(.top, theme.spacing.lg)
            .padding(.bottom, theme.spacing.sm)
            Group {
                switch panel {
                case .queue: QueueList(inPanel: true)
                case .chapters: ChaptersList(chapters: chapters)
                }
            }
            // The split gives the list no margin at the fold; match the header's.
            .contentMargins(.trailing, theme.spacing.screenInset, for: .scrollContent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Close only, using the same circle treatment as the navigation bar buttons;
    /// what's playing reads in the info block and the queue is in the capsule.
    private var closeButton: some View {
        Button { dismiss() } label: {
            TintedBarIcon("Close", glyph: .dismiss)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Close")
        .padding(.leading, theme.spacing.screenInset)
        .padding(.top, theme.spacing.lg)
    }

    /// Square and edge to edge. No shadow or paused "breathing": the art is the sheet's top, not a card on it.
    /// (In a wide window it is a card, in its own half of the screen.)
    private func artwork(cornerRadius: CGFloat) -> some View {
        let artworkID = player.current?.podcast?.artworkURL?.absoluteString ?? player.current?.albumID
        // Stacked, so the outgoing and incoming art crossfade in place.
        return ZStack {
            ArtworkView(store.artwork(for: player.current, maxPixelWidth: 1200), cornerRadius: cornerRadius)
                .id(artworkID)
                .transition(.blurFade)
        }
        .animation(theme.motion.smooth, value: artworkID)
    }

    /// Back and forward on the column edges, lined up with the controls under the hairline.
    private var transport: some View {
        HStack {
            if isEpisode {
                SkipButton(seconds: player.skipBackInterval, forward: false) { player.skip(by: -player.skipBackInterval) }
            } else {
                GlyphButton("Previous", glyph: .previous, size: theme.artwork.transportIcon) { player.previous() }
            }
            Spacer()
            // The main control: a tinted circle like the other tinted buttons, its icon at a normal
            // size so the stroke matches every other icon.
            Button {
                playPausePresses += 1
                player.togglePlayPause()
            } label: {
                (player.isPlaying ? Glyph.pause : Glyph.play).image
                    .resizable()
                    .frame(width: theme.artwork.playerIcon, height: theme.artwork.playerIcon)
                    .id(player.isPlaying)
                    .transition(.iconSwap)
                    .foregroundStyle(theme.palette.accent)
                    .frame(width: theme.artwork.playButton, height: theme.artwork.playButton)
                    .background(theme.palette.tint, in: .circle)
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            .animation(theme.motion.snappy, value: player.isPlaying)
            .overlay(alignment: .bottom) {
                if player.isBuffering { ProgressView().offset(y: theme.artwork.playerIcon) }
            }
            Spacer()
            if isEpisode {
                SkipButton(seconds: player.skipForwardInterval, forward: true) { player.skip(by: player.skipForwardInterval) }
            } else {
                GlyphButton("Next", glyph: .next, size: theme.artwork.transportIcon) { player.next() }
            }
        }
        .buttonStyle(.pressable)
        .foregroundStyle(theme.palette.accent)
        // The icons sit centered in tap areas; pull them out so their edges meet the margins.
        .padding(.horizontal, isEpisode ? 0 : -(theme.grid.minTapTarget - theme.artwork.transportIcon) / 2)
        // On the tap only: isPlaying also flips for interruptions and AirPods/Lock Screen commands.
        .sensoryFeedback(.impact(weight: .medium), trigger: playPausePresses)
    }

    /// Last in the capsule, as in other players; in the main tan like AirPlay (an action, not a toggle).
    private var queueButton: some View {
        Button("Queue", glyph: .queue) { openQueue() }
            .foregroundStyle(theme.palette.accent)
            .frame(minWidth: theme.grid.minTapTarget, minHeight: theme.grid.minTapTarget)
            // Beside the art it shows and hides the list, so it shows when it's on.
            .controlOn(inlinePanel == .queue)
    }

    @ViewBuilder private var secondaryControls: some View {
        if isEpisode { podcastControls } else { musicControls }
    }

    private var podcastControls: some View {
        HStack {
            Menu {
                Picker("Playback Speed", selection: Binding(get: { player.podcastRate }, set: { podcasts.setRate($0) })) {
                    ForEach(AudioPlayer.podcastRates, id: \.self) { rate in
                        Text("\(Double(rate).formatted())×").tag(rate)
                    }
                }
            } label: {
                Text("\(Double(player.podcastRate).formatted())×")
                    .textStyle(.playbackSpeed)
                    .foregroundStyle(theme.palette.accent)
                    .padding(.horizontal, theme.spacing.sm)
                    .frame(minWidth: theme.grid.minTapTarget, minHeight: theme.grid.minTapTarget)
                    .controlOn(player.podcastRate != 1)
            }
            .accessibilityLabel("Playback Speed")
            .accessibilityValue("\(Double(player.podcastRate).formatted()) times")
            Spacer()
            SleepTimerMenu()
            Spacer()
            AirPlayButton()
            // Only for episodes that have chapters; the Spacers spread the rest evenly without it.
            if !chapters.isEmpty {
                Spacer()
                Button("Chapters", glyph: .chapters) { openChapters() }
                    .frame(minWidth: theme.grid.minTapTarget, minHeight: theme.grid.minTapTarget)
                    .controlOn(inlinePanel == .chapters)
            }
            Spacer()
            queueButton
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(theme.palette.accent)
        .frame(height: theme.grid.minTapTarget)
        .sensoryFeedback(.selection, trigger: player.podcastRate)
    }

    private var musicControls: some View {
        HStack {
            Button("Shuffle", glyph: .shuffle) { player.toggleShuffle() }
                .frame(minWidth: theme.grid.minTapTarget, minHeight: theme.grid.minTapTarget)
                .controlOn(player.queue.isShuffled)
                .accessibilityValue(player.queue.isShuffled ? "On" : "Off")
            Spacer()
            SleepTimerMenu()
            Spacer()
            AirPlayButton()
            Spacer()
            Button("Repeat", glyph: player.queue.repeatMode == .one ? .repeatOne : .repeat) { player.cycleRepeat() }
                .frame(minWidth: theme.grid.minTapTarget, minHeight: theme.grid.minTapTarget)
                .controlOn(player.queue.repeatMode != .off)
                .accessibilityValue(player.queue.repeatMode.rawValue)
            Spacer()
            queueButton
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(theme.palette.accent)
        .frame(height: theme.grid.minTapTarget)
        .sensoryFeedback(.selection, trigger: player.queue.repeatMode)
        .sensoryFeedback(.selection, trigger: player.queue.isShuffled)
    }
}

/// Seek bar with live drag: moves 1:1 with the finger relative to where it was grabbed (touching
/// doesn't jump the position, like Apple Music) and seeks on release.
struct Scrubber: View {
    @Environment(\.theme) private var theme
    @Environment(AudioPlayer.self) private var player
    /// Chapter start times (seconds); each one after the first cuts a small gap in the bar.
    var chapterStarts: [Double] = []
    @State private var dragProgress: Double?
    /// Playback progress when the drag began; the drag offsets from here.
    @State private var dragStart: Double?

    var body: some View {
        let duration = max(player.duration, 1)
        let progress = dragProgress ?? min(player.currentTime / duration, 1)
        // Track (24) + time line (16): two modules.
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.palette.textPrimary.opacity(0.18))
                    Capsule().fill(dragProgress == nil ? theme.palette.textPrimary : theme.palette.accent)
                        .frame(width: proxy.size.width * progress)
                }
                .frame(height: dragProgress == nil ? theme.artwork.scrubberHeight : theme.artwork.scrubberActiveHeight)
                .mask { ChapterGaps(starts: chapterStarts, duration: player.duration, width: proxy.size.width) }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let start = dragStart ?? progress
                            dragStart = start
                            dragProgress = min(max(start + value.translation.width / proxy.size.width, 0), 1)
                        }
                        .onEnded { value in
                            // A touch without movement only highlights; it never seeks.
                            if let dragProgress, abs(value.translation.width) > 0 { player.seek(to: dragProgress * duration) }
                            dragProgress = nil
                            dragStart = nil
                        }
                )
                .animation(theme.motion.snappy, value: dragProgress == nil)
                // A tick each time the drag crosses into another chapter.
                .sensoryFeedback(.selection, trigger: scrubbedChapter) { old, new in old != nil && new != nil }
            }
            .frame(height: theme.artwork.scrubberTrack)

            HStack {
                Text(Duration.seconds(progress * duration), format: .time(pattern: .minuteSecond))
                Spacer()
                Text("-" + Duration.seconds(max(duration - progress * duration, 0)).formatted(.time(pattern: .minuteSecond)))
            }
            .textStyle(.monoCaption)
            .foregroundStyle(theme.palette.textSecondary)
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue(Duration.seconds(player.currentTime).formatted(.time(pattern: .minuteSecond)))
        .accessibilityAdjustableAction { direction in
            let step = 15.0
            switch direction {
            case .increment: player.seek(to: player.currentTime + step)
            case .decrement: player.seek(to: player.currentTime - step)
            @unknown default: break
            }
        }
    }

    /// The chapter under the finger while dragging; nil otherwise.
    private var scrubbedChapter: Int? {
        guard let dragProgress, chapterStarts.count > 1 else { return nil }
        let time = dragProgress * player.duration
        return chapterStarts.lastIndex { $0 <= time } ?? 0
    }
}

/// The system AirPlay picker, showing the standard iOS AirPlay audio icon tinted with the accent.
/// Tapping opens the system speaker list (AirPlay, Bluetooth, this iPhone).
struct AirPlayButton: View {
    @Environment(\.theme) private var theme
    /// Square tap area; nil in a navigation bar, which sizes its own items.
    var tapSize: CGFloat? = 44

    var body: some View {
        RoutePicker(tint: UIColor(theme.palette.accent))
            .frame(width: theme.artwork.airPlayIcon, height: theme.artwork.airPlayIcon)
            .frame(width: tapSize, height: tapSize)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("AirPlay")
    }

    private struct RoutePicker: UIViewRepresentable {
        let tint: UIColor

        func makeUIView(context: Context) -> AVRoutePickerView {
            let view = AVRoutePickerView()
            view.prioritizesVideoDevices = false
            return view
        }

        func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
            uiView.tintColor = tint
            uiView.activeTintColor = tint
        }
    }
}

/// Skip back/forward with the interval in the glyph, like Podcasts.
struct SkipButton: View {
    @Environment(\.theme) private var theme
    let seconds: Double
    let forward: Bool
    let action: () -> Void
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            ZStack {
                (forward ? Glyph.skipForward : Glyph.skipBack).image
                    .resizable()
                    .frame(width: theme.artwork.skipIcon, height: theme.artwork.skipIcon)
                Text("\(Int(seconds))")
                    .font(BrandFont.font(fixedSize: Theme.Typography.scale.caption, family: BrandFont.monoFamily))
                    .offset(y: 1) // grid-lint: allow (optical centering inside the glyph)
            }
            .frame(width: theme.artwork.playButton, height: theme.artwork.playButton)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(forward ? "Skip Forward \(Int(seconds)) Seconds" : "Skip Back \(Int(seconds)) Seconds")
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}

/// Sleep timer: minutes or the end of the episode (or song). The moon fills with the accent when set.
struct SleepTimerMenu: View {
    @Environment(\.theme) private var theme
    @Environment(AudioPlayer.self) private var player

    var body: some View {
        Menu {
            Button(player.current?.isEpisode == false ? "End of Song" : "End of Episode") { player.setSleepTimer(.endOfItem) }
            ForEach([5, 15, 30, 45, 60], id: \.self) { minutes in
                Button("\(minutes) Minutes") { player.setSleepTimer(.at(.now + Double(minutes) * 60)) }
            }
            if player.sleepTimer != nil {
                Divider()
                Button("Turn Off Timer", role: .destructive) { player.setSleepTimer(nil) }
            }
        } label: {
            HStack(spacing: theme.spacing.xs) {
                Glyph.sleepTimer.image
                if case let .at(date) = player.sleepTimer {
                    Text(timerInterval: Date.now ... max(date, .now), countsDown: true)
                        .textStyle(.monoCaption)
                        .frame(maxWidth: 48) // grid-lint: allow (room for m:ss)
                }
            }
            .padding(.horizontal, isCountingDown ? theme.spacing.sm : 0)
            .foregroundStyle(theme.palette.accent)
            .frame(minWidth: theme.grid.minTapTarget, minHeight: theme.grid.minTapTarget)
            .controlOn(player.sleepTimer != nil)
        }
        .accessibilityLabel("Sleep Timer")
        .accessibilityValue(player.sleepTimer == nil ? "Off" : "On")
        .sensoryFeedback(.selection, trigger: player.sleepTimer)
    }

    private var isCountingDown: Bool {
        if case .at = player.sleepTimer { true } else { false }
    }
}

private extension View {
    /// A switched-on control in the secondary capsule: every icon stays in the accent, and "on"
    /// reads from a backing inset 4pt inside the 44pt tap area (a circle for an icon, a pill for text).
    func controlOn(_ isOn: Bool) -> some View {
        modifier(ControlOnBacking(isOn: isOn))
    }
}

private struct ControlOnBacking: ViewModifier {
    @Environment(\.theme) private var theme
    let isOn: Bool

    func body(content: Content) -> some View {
        content
            .background {
                if isOn {
                    Capsule()
                        .fill(theme.palette.controlOn)
                        .padding(theme.spacing.xs)
                        .transition(.opacity)
                }
            }
            .animation(theme.motion.snappy, value: isOn)
    }
}

/// Bookmark toggle for an episode: the podcast twin of `FavoriteButton` (player and episode page).
struct SaveEpisodeButton: View {
    @Environment(\.theme) private var theme
    @Environment(PodcastsStore.self) private var podcasts
    let episodeID: String
    /// Nil in a navigation bar: a plain bar item, sized and tinted like its neighbours.
    var size: CGFloat?
    @State private var isSaved = false

    var body: some View {
        button
            .sensoryFeedback(.selection, trigger: isSaved)
            .task(id: episodeID) {
                do {
                    for try await item in podcasts.observe(podcasts.database.episode(id: episodeID)) {
                        let saved = item?.episode.isSaved ?? false
                        if saved != isSaved { withAnimation(theme.motion.snappy) { isSaved = saved } }
                    }
                } catch { Log.observationFailed(error) }
            }
    }

    @ViewBuilder private var button: some View {
        let title = isSaved ? "Unsave Episode" : "Save Episode"
        let glyph: Glyph = isSaved ? .saved : .save
        if let size {
            GlyphButton(title, glyph: glyph, size: size, action: toggle)
                .foregroundStyle(theme.palette.accent)
        } else {
            Button(title, glyph: glyph, action: toggle)
        }
    }

    private func toggle() {
        // Same frame as the tap, so the icon swap answers the touch immediately.
        withAnimation(theme.motion.snappy) { isSaved.toggle() }
        podcasts.setSaved(episodeID, isSaved)
    }
}

/// The chapter playing now. Its own view so the clock (twice a second) redraws only this label,
/// not the whole Now Playing screen.
private struct CurrentChapterLabel: View {
    @Environment(\.theme) private var theme
    @Environment(AudioPlayer.self) private var player
    let chapters: [Chapter]
    /// Opens the chapters list.
    let showAll: () -> Void

    var body: some View {
        let chapter = chapters.current(at: player.currentTime)
        // A space keeps the line's height before chapters load or the first one starts.
        Button(action: showAll) {
            Text(chapter?.title ?? " ")
                .textStyle(.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .contentTransition(.opacity)
                .animation(theme.motion.smooth, value: chapter)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(chapters.isEmpty)
        .accessibilityHint("Shows all chapters")
        // Nothing to read or open until chapters load, or for an episode without any.
        .accessibilityHidden(chapters.isEmpty)
    }
}

/// The playing episode's chapters; tapping one jumps there.
struct ChaptersSheet: View {
    @Environment(\.dismiss) private var dismiss
    let chapters: [Chapter]

    var body: some View {
        NavigationStack {
            ChaptersList(chapters: chapters) { dismiss() }
                .navigationTitle("Chapters")
                .navigationBarTitleDisplayMode(.inline)
                // Brand bar titles and the tinted Back (SwiftUI's own bar appearances ignore the proxy).
                .tintedSystemBack()
        }
    }
}

/// The chapters' list: the sheet's, and Now Playing's own panel on iPhone Duo's inner display.
/// A tap plays from that chapter, then runs `onPick`.
struct ChaptersList: View {
    @Environment(AudioPlayer.self) private var player
    let chapters: [Chapter]
    var onPick: () -> Void = {}

    var body: some View {
        List(chapters) { chapter in
            ChapterRow(chapter: chapter, isCurrent: chapters.current(at: player.currentTime) == chapter) {
                player.seek(to: chapter.start)
                if !player.isPlaying { player.resume() }
                onPick()
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}

/// One chapter: start time and title, highlighted while it plays. Shared by the player's
/// chapter sheet and the episode page.
struct ChapterRow: View {
    @Environment(\.theme) private var theme
    let chapter: Chapter
    var isCurrent = false
    /// Padding inside the tap area, so one- and two-line rows get the same space above and
    /// below. Lists add their own row insets and leave this at 0.
    var verticalPadding: CGFloat = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.md) {
                Text(Duration.seconds(chapter.start), format: .time(pattern: chapter.start >= 3600 ? .hourMinuteSecond : .minuteSecond))
                    .textStyle(.monoCaption)
                    .foregroundStyle(theme.palette.textSecondary)
                    .frame(minWidth: 52, alignment: .leading) // grid-lint: allow (room for h:mm:ss)
                Text(chapter.title)
                    .textStyle(.body)
                    .foregroundStyle(isCurrent ? theme.palette.accent : theme.palette.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, verticalPadding)
            .frame(minHeight: theme.grid.minTapTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// Opaque everywhere except a 2pt gap at each chapter start, so the scrubber reads as
/// segments (like Apple Podcasts).
private struct ChapterGaps: View {
    let starts: [Double]
    let duration: Double
    let width: CGFloat

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            guard duration > 0 else { return }
            context.blendMode = .clear
            for start in starts where start > 0 && start < duration {
                let x = width * start / duration
                context.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: size.height)), with: .color(.black)) // grid-lint: allow (2pt chapter gap)
            }
        }
    }
}

extension [Chapter] {
    /// The chapter playing at `time` (half a second early, so a jump lands in the new one).
    func current(at time: Double) -> Chapter? {
        last { $0.start <= time + 0.5 }
    }
}

/// Now Playing's natural height for each window width (iPhone Duo has more than one). Kept across
/// launches, so even the first open after launch starts at its size instead of opening tall and
/// settling down while the zoom lands.
private struct PlayerHeights {
    private var measured: [Int: CGFloat] = [:]

    subscript(width: CGFloat) -> CGFloat {
        get {
            if let height = measured[Int(width)] { return height }
            let defaults = UserDefaults.standard
            let saved = defaults.double(forKey: Self.key(width))
            if saved > 0 { return CGFloat(saved) }
            // Before iPhone Duo support (1.0.5) there was one height, for the one window width.
            // It goes to the first width that asks (the window the app runs in after updating),
            // not to every new width, where it would be the wrong size.
            let legacy = defaults.double(forKey: Self.legacyKey)
            guard legacy > 0 else { return 0 }
            defaults.removeObject(forKey: Self.legacyKey)
            defaults.set(legacy, forKey: Self.key(width))
            return CGFloat(legacy)
        }
        set {
            // Ignores sub-point jitter so the sheet only resizes for a real change.
            guard abs(newValue - self[width]) > 1 else { return }
            measured[Int(width)] = newValue
            UserDefaults.standard.set(Double(newValue), forKey: Self.key(width))
        }
    }

    private static let legacyKey = "nowPlayingContentHeight"
    private static func key(_ width: CGFloat) -> String { "\(legacyKey)-\(Int(width))" }
}

/// The playing song's artist and album pages, and the in-text link URLs that stand for them.
private struct SongRoutes {
    static let artistURL = URL(string: "wavetile-player:artist")!
    static let albumURL = URL(string: "wavetile-player:album")!
    var trackID: String?
    var artist: LibraryRoute?
    var album: LibraryRoute?
}

#if DEBUG
#Preview {
    let app = AppModel.preview()
    if case let .signedIn(signedIn) = app.phase {
        NowPlayingView()
            .previewEnvironment(signedIn)
            .task {
                signedIn.player.canStream = { _ in true }
                signedIn.player.play(Fixtures.tracks.map { track in
                    QueuedTrack(trackID: track.id, title: track.title, artist: track.artist, albumTitle: Fixtures.albums[0].title, albumID: Fixtures.albums[0].id, duration: track.duration)
                })
            }
    }
}
#endif
