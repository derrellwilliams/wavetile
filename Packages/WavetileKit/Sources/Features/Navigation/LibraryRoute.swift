import DesignSystem
import JellyfinKit
import Persistence
import SwiftUI

/// Every library destination, shared by the Home, Library and Search stacks.
enum LibraryRoute: Hashable {
    case album(AlbumRoute)
    case artist(id: String, name: String)
    case genre(String)
    /// `sourceID` names the tile the page zooms out of (see `zoomSource`); nil is a plain push.
    case playlist(PlaylistRecord, sourceID: String? = nil)
    case collection(CollectionRecord, sourceID: String? = nil)
    case section(LibrarySection)
}

enum LibrarySection: String, CaseIterable, Hashable {
    case playlists, collections, favorites, artists, albums, songs, genres

    var title: String { rawValue.capitalized }

    var glyph: Glyph {
        switch self {
        case .playlists: .playlist
        case .collections: .collection
        case .favorites: .favorite
        case .artists: .artist
        case .albums: .album
        case .songs: .song
        case .genres: .genre
        }
    }
}

extension EnvironmentValues {
    /// The current navigation stack's namespace for zooming a page out of its artwork tile
    /// (albums, playlists, collections, episodes, shows).
    @Entry var zoomNamespace: Namespace.ID?
    /// Pushes a route on the current tab's stack (for menus and sheets, which can't hold a NavigationLink).
    @Entry var pushLibraryRoute: (LibraryRoute) -> Void = { _ in }
    /// Closes the player and opens a library route on the Music tab's stack (the player sits
    /// above the tabs).
    @Entry var openLibraryRoute: (LibraryRoute) -> Void = { _ in }
}

extension View {
    /// Registers `LibraryRoute` destinations. Call once, on a tab's root screen.
    /// `zoom` is shared with pushed screens so any album tile can zoom into its page; `path` is
    /// the stack's path, so menus anywhere in the stack can push via `pushLibraryRoute`.
    func libraryDestinations(zoom: Namespace.ID, path: Binding<[LibraryRoute]>) -> some View {
        libraryDestinations(zoom: zoom) { path.wrappedValue.append($0) }
    }

    /// For stacks with a `NavigationPath` (Search and Downloaded also hold podcast routes).
    func libraryDestinations(zoom: Namespace.ID, push: @escaping (LibraryRoute) -> Void) -> some View {
        environment(\.zoomNamespace, zoom)
            .environment(\.pushLibraryRoute, push)
            .navigationDestination(for: LibraryRoute.self) { route in
                LibraryDestination(route: route, zoom: zoom)
                    .environment(\.zoomNamespace, zoom)
                    .environment(\.pushLibraryRoute, push)
            }
    }
}

private struct LibraryDestination: View {
    @Environment(LibraryStore.self) private var store
    let route: LibraryRoute
    let zoom: Namespace.ID

    var body: some View {
        switch route {
        case let .album(album):
            AlbumDestination(album: album.album)
                .navigationTransition(.zoom(sourceID: album.sourceID, in: zoom))
        case let .artist(id, name):
            ArtistDetailView(artistID: id, name: name)
        case let .genre(genre):
            AlbumGridView(title: genre, source: .genre(genre))
        case let .playlist(playlist, sourceID):
            PlaylistDetailView(playlist: playlist)
                .zoomTransition(from: sourceID, in: zoom)
        case let .collection(collection, sourceID):
            CollectionDetailView(collection: collection)
                .zoomTransition(from: sourceID, in: zoom)
        case .section(.collections):
            CollectionsView()
        case .section(.favorites):
            FavoritesView()
        case .section(.albums):
            AlbumGridView(title: "Albums", source: .all)
        case .section(.artists):
            ArtistsView()
        case .section(.songs):
            SongsView()
        case .section(.genres):
            GenresView()
        case .section(.playlists):
            PlaylistsView()
        }
    }
}

/// Album tile that pushes the album with a zoom transition from the tapped artwork.
struct AlbumLink: View {
    @Environment(LibraryStore.self) private var store
    @Environment(DownloadsStore.self) private var downloads
    @Environment(\.pushLibraryRoute) private var push
    @Environment(LibraryActions.self) private var actions
    @Environment(\.zoomNamespace) private var zoom
    let album: AlbumSummary
    /// Disambiguates the same album appearing in several places on one screen.
    var context: String = ""
    /// Adds "Remove from Recently Played" to the long-press menu (Home's Recently Played shelf).
    var onRemoveFromRecents: (() -> Void)?
    /// Adds "Remove from Collection" to the long-press menu (a collection's own page).
    var onRemoveFromCollection: (() -> Void)?
    /// Artwork alone, for a two-row grid (Home's Recently Played), instead of the shelf tile.
    var isCompact = false

    var body: some View {
        let route = AlbumRoute(album: album, sourceID: "\(context)-\(album.id)")
        let isDownloaded = downloads.available.albumIDs.contains(album.id)
        NavigationLink(value: LibraryRoute.album(route)) {
            Group {
                if isCompact {
                    CompactAlbumTile(
                        title: album.title,
                        subtitle: album.artist,
                        artwork: store.artwork(itemID: album.id, tag: album.imageTag, maxPixelWidth: 480),
                        isDownloaded: isDownloaded
                    )
                } else {
                    AlbumTile(
                        title: album.title,
                        subtitle: album.artist,
                        artwork: store.artwork(itemID: album.id, tag: album.imageTag, maxPixelWidth: 480),
                        isDownloaded: isDownloaded
                    )
                }
            }
            .zoomSource(route.sourceID, in: zoom)
        }
        .buttonStyle(.pressable)
        .offlineDimmed(available: downloads.available.albumIDs.contains(album.id))
        .contextMenu {
            Button("Add to Collection", glyph: .collection) { actions.addToCollection([album.id]) }
                .requiresServer()
            FavoriteButton(itemID: album.id, showsConfirmation: true)
            // Hidden on the artist's own page.
            if context != "artist", let route = store.artistRoute(albumID: album.id) {
                Button("Go to Artist", glyph: .artist) { push(route) }
            }
            if let onRemoveFromCollection {
                Divider()
                Button("Remove from Collection", glyph: .trash, role: .destructive, action: onRemoveFromCollection)
                    .requiresServer()
            }
            if let onRemoveFromRecents {
                Divider()
                Button("Remove from Recently Played", glyph: .close, action: onRemoveFromRecents)
            }
        }
    }
}

extension View {
    /// Marks an artwork tile as where the page it opens zooms out of.
    func zoomSource(_ id: String, in namespace: Namespace.ID?) -> some View {
        modifier(ZoomSource(id: id, namespace: namespace))
    }

    /// Zooms a pushed page out of the tile that opened it; a plain push when it wasn't a tile.
    func zoomTransition(from id: String?, in namespace: Namespace.ID?) -> some View {
        modifier(ZoomTransition(id: id, namespace: namespace))
    }
}

private struct ZoomTransition: ViewModifier {
    let id: String?
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let id, let namespace {
            content.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            content
        }
    }
}

private struct ZoomSource: ViewModifier {
    let id: String
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let namespace {
            content.matchedTransitionSource(id: id, in: namespace)
        } else {
            content
        }
    }
}

/// Builds the album page's model once. This destination is re-created whenever the screen
/// underneath redraws; building the model inline would repeat its database reads each time,
/// only for `@State` to throw the new model away.
private struct AlbumDestination: View {
    @Environment(LibraryStore.self) private var store
    let album: AlbumSummary
    @State private var model: AlbumDetailModel?

    var body: some View {
        if let model {
            AlbumDetailView(model: model)
        } else {
            Color.clear.themedBackground().tintedSystemBack().onAppear { model = AlbumDetailModel(album: album, store: store) }
        }
    }
}
