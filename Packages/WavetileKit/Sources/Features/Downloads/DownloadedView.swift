import DesignSystem
import JellyfinKit
import Persistence
import Podcasts
import SwiftUI

/// Everything on the device: downloaded albums and playlists, with progress, and (with podcasts
/// on) downloaded episodes behind a Music | Podcasts filter. (Sizes live in `StorageView`.)
struct DownloadedView: View {
    @ObserveInjection var inject
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(LibraryStore.self) private var library
    @Environment(DownloadsStore.self) private var downloads
    @Environment(PodcastsStore.self) private var podcasts
    @Namespace private var zoom
    let reselects: Int
    @State private var path = NavigationPath()
    /// Driven by `onTabReselect`: a tab tap scrolls to the top.
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var statusCollection: DownloadCollectionRecord?
    @State private var collections: [DownloadedCollection] = []
    @State private var confirmRemoveAll = false
    @State private var showStorage = false
    @State private var filter: MediaKind = .music
    @State private var episodes: [EpisodeItem] = []
    /// Set after each list's first read, so its empty state doesn't flash in before it loads.
    @State private var collectionsLoaded = false
    @State private var episodesLoaded = false

    private var showsPodcasts: Bool { podcasts.isEnabled && filter == .podcasts }

    var body: some View {
        NavigationStack(path: $path) {
            // One scroll view for both filters: swapping whole scroll views made the large title
            // flash on every switch, since it follows whichever one is on screen.
            ScrollView {
                VStack(spacing: 0) {
                    OfflineNotice(gap: theme.spacing.md)
                    filterHeader
                    if showsPodcasts { podcastContent } else { musicContent }
                }
                .animatesConnectivity()
            }
            .themedBackground()
            .navigationTitle("Downloads")
            .onTabReselect(reselects, path: $path, scrollPosition: $scrollPosition)
            .sheet(item: $statusCollection) { DownloadStatusSheet(collectionID: $0.id) }
            .confirmationDialog(showsPodcasts ? "Remove all downloaded episodes?" : "Remove all downloaded music?", isPresented: $confirmRemoveAll, titleVisibility: .visible) {
                Button("Remove All", role: .destructive) {
                    if showsPodcasts { podcasts.removeAllDownloads() } else { downloads.removeAll() }
                }
            } message: {
                Text("You can download it again anytime.")
            }
            .tabRootChrome {
                Menu {
                    Button("Manage Storage", glyph: .downloads) { showStorage = true }
                    Button("Remove All Downloads", glyph: .trash, role: .destructive) { confirmRemoveAll = true }
                        .disabled(showsPodcasts ? episodes.isEmpty : collections.isEmpty)
                } label: {
                    TintedBarIcon(glyph: .more)
                }
                .accessibilityLabel("More")
            }
            .sheet(isPresented: $showStorage) { StorageView() }
            .libraryDestinations(zoom: zoom) { path.append($0) }
            .podcastDestinations(zoom: zoom) { path.append($0) }
            .task {
                do {
                    for try await value in library.observe(library.database.downloadedCollections()) {
                        // The first load appears as-is; later changes (removals, new downloads) animate.
                        if collections.isEmpty { collections = value } else {
                            withAnimation(theme.motion.smooth) { collections = value }
                        }
                        collectionsLoaded = true
                    }
                } catch { Log.observationFailed(error) }
            }
            .task {
                do {
                    for try await value in podcasts.observe(podcasts.database.downloads()) {
                        if episodes.isEmpty { episodes = value } else {
                            withAnimation(theme.motion.smooth) { episodes = value }
                        }
                        episodesLoaded = true
                    }
                } catch { Log.observationFailed(error) }
            }
        }
        .enableInjection()
    }

    @ViewBuilder private var podcastContent: some View {
        if episodesLoaded, episodes.isEmpty {
            EmptyPrompt("No Downloaded Episodes Yet", message: "Download any episode to listen without a connection.")
                .padding(.top, theme.grid.lines(1))
        } else {
            PodcastDownloadsList(items: episodes)
        }
    }

    /// Scrolls with the content (not pinned) so the large title and filter move together;
    /// a pinned filter let the title slide under it on overscroll.
    @ViewBuilder private var filterHeader: some View {
        if podcasts.isEnabled { MediaFilter(selection: $filter) }
    }

    private var musicContent: some View {
        VStack(alignment: .leading, spacing: theme.grid.lines(1)) {
            if collectionsLoaded, collections.isEmpty {
                EmptyPrompt("No Downloaded Music Yet", message: "Download any album or playlist to play it without a connection.")
            } else {
                LazyVGrid(
                    columns: theme.grid.coverColumns(theme.grid.halfCover),
                    alignment: .leading,
                    spacing: theme.grid.gutter
                ) {
                    ForEach(collections) { item in
                        tile(item)
                            // Removing a download fades the tile out; the rest slide into place.
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, theme.spacing.screenInset)
            }
        }
        .padding(.top, theme.grid.headSpace)
        .padding(.bottom, theme.grid.tailSpace)
    }

    @ViewBuilder private func tile(_ item: DownloadedCollection) -> some View {
        let collection = item.collection
        NavigationLink(value: library.route(for: collection)) {
            // As an album tile: two sub-units under the art, then the text on its 20pt lines.
            VStack(alignment: .leading, spacing: 0) {
                ArtworkView(library.artwork(for: item, maxPixelWidth: 480))
                    .zoomSource("downloaded-\(collection.id)", in: zoom)
                    .overlay(alignment: .bottomTrailing) {
                        if item.status.isInProgress || item.status.paused > 0 {
                            Button { statusCollection = collection } label: {
                                ProgressRing(progress: item.status.progress)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Download status")
                                // The download mark's 24pt disc: a 16pt ring and one sub-unit around it.
                                .frame(width: theme.artwork.rowStatusIcon, height: theme.artwork.rowStatusIcon)
                                .padding(theme.spacing.xs)
                                .background(.black.opacity(0.55), in: .circle)
                                .padding(theme.spacing.sm)
                        }
                    }
                    .padding(.bottom, theme.spacing.sm)
                Text(collection.name)
                    .textStyle(.itemTitle)
                    .foregroundStyle(theme.palette.textPrimary)
                // The artist (or "Playlist") in Inter like every name under an item; status lines
                // ("3 of 12 songs") are metadata, in mono.
                Text(subtitle(item))
                    .textStyle(subtitleIsStatus(item) ? .itemMetadata : .itemSubtitle)
                    .foregroundStyle(theme.palette.textSecondary)
            }
            .lineLimit(1)
        }
        .buttonStyle(.pressable)
        .contextMenu {
            Button("Download Status") { statusCollection = collection }
            Button("Remove Download", glyph: .trash, role: .destructive) {
                downloads.remove(collectionID: collection.id)
            }
        }
    }

    private func subtitle(_ item: DownloadedCollection) -> String {
        if item.isStale { return "Not on your server" }
        if item.status.paused > 0 { return "Paused · \(item.status.done) of \(item.status.total) songs" }
        if item.status.isInProgress { return "\(item.status.done) of \(item.status.total) songs" }
        if item.status.failed > 0 { return "\(item.status.failed) failed" }
        return item.collection.subtitle
    }

    private func subtitleIsStatus(_ item: DownloadedCollection) -> Bool {
        item.isStale || item.status.paused > 0 || item.status.isInProgress || item.status.failed > 0
    }
}

extension LibraryStore {
    /// Where a download opens: its album, playlist or collection page, or Favorites.
    func route(for download: DownloadCollectionRecord) -> LibraryRoute {
        switch download.kind {
        case .album:
            let year = (try? database.album(id: download.id))?.year
            let album = AlbumSummary(id: download.id, title: download.name, artist: download.subtitle, year: year, imageTag: download.imageTag)
            return .album(AlbumRoute(album: album, sourceID: "downloaded-\(download.id)"))
        case .playlist:
            let playlist = (try? database.playlist(id: download.id))
                ?? PlaylistRecord(id: download.id, name: download.name, imageTag: download.imageTag, trackCount: 0, durationMs: 0, generation: 0)
            return .playlist(playlist, sourceID: "downloaded-\(download.id)")
        case .collection:
            let record = (try? database.collection(id: download.id))
                ?? CollectionRecord(id: download.id, name: download.name, sortName: download.name, imageTag: download.imageTag, albumCount: 0, generation: 0)
            return .collection(record, sourceID: "downloaded-\(download.id)")
        case .favorites:
            return .section(.favorites)
        }
    }

    /// A download's art: an album's own, or the cover of a playlist, collection or Favorites
    /// (server art, or the generated one). Playlists and collections still in the library use
    /// their record, so the generated cover's caption (name and date) matches their own pages.
    func artwork(for item: DownloadedCollection, maxPixelWidth: Int) -> ArtworkSource {
        // The records came with the observation, so a render does no database read.
        if item.collection.kind == .album {
            return artwork(itemID: item.collection.id, tag: item.collection.imageTag, maxPixelWidth: maxPixelWidth)
        }
        if let playlist = item.playlist { return cover(for: playlist, maxPixelWidth: maxPixelWidth) }
        if let collection = item.libraryCollection { return cover(for: collection, maxPixelWidth: maxPixelWidth) }
        return cover(for: item.collection.id, tag: item.collection.imageTag, name: item.collection.name, maxPixelWidth: maxPixelWidth)
    }

    /// The same for a download without its observation row (Home's Downloaded shelf, which
    /// reads a handful of tiles).
    func artwork(for download: DownloadCollectionRecord, maxPixelWidth: Int) -> ArtworkSource {
        switch download.kind {
        case .album:
            return artwork(itemID: download.id, tag: download.imageTag, maxPixelWidth: maxPixelWidth)
        case .playlist:
            if let playlist = try? database.playlist(id: download.id) { return cover(for: playlist, maxPixelWidth: maxPixelWidth) }
        case .collection:
            if let collection = try? database.collection(id: download.id) { return cover(for: collection, maxPixelWidth: maxPixelWidth) }
        case .favorites:
            break
        }
        return cover(for: download.id, tag: download.imageTag, name: download.name, maxPixelWidth: maxPixelWidth)
    }
}
