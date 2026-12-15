import DesignSystem
import Library
import Persistence
import Playback
import SwiftUI

/// Song-based playlists as a grid of covers, like Collections: create, delete, open.
struct PlaylistsView: View {
    @ObserveInjection var inject
    @Environment(\.theme) private var theme
    @Environment(\.zoomNamespace) private var zoom
    @Environment(LibraryStore.self) private var store
    @Environment(DownloadsStore.self) private var downloads
    @Environment(LibraryActions.self) private var actions
    @State private var playlists: [PlaylistRecord] = []
    @State private var showNew = false
    @State private var newName = ""
    @State private var pendingDelete: PlaylistRecord?
    @State private var pickingCover: String?
    /// Set after the first read, so the empty prompt doesn't flash before the list loads.
    @State private var loaded = false

    var body: some View {
        ScrollView {
            LazyVGrid(
                columns: theme.grid.coverColumns(theme.grid.halfCover),
                alignment: .leading,
                spacing: theme.grid.gutter
            ) {
                ForEach(playlists) { playlist in
                    let sourceID = "library-playlist-\(playlist.id)"
                    NavigationLink(value: LibraryRoute.playlist(playlist, sourceID: sourceID)) {
                        VStack(alignment: .leading, spacing: theme.spacing.xs) {
                            ArtworkView(store.cover(for: playlist, maxPixelWidth: 480))
                                .downloadMarked(downloads.available.playlistIDs.contains(playlist.id))
                                .zoomSource(sourceID, in: zoom)
                            Text(playlist.name)
                                .textStyle(.itemTitle)
                                .foregroundStyle(theme.palette.textPrimary)
                            Text("\(playlist.trackCount) song\(playlist.trackCount == 1 ? "" : "s")")
                                .textStyle(.itemMetadata)
                                .foregroundStyle(theme.palette.textSecondary)
                        }
                        .lineLimit(1)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityValue(downloads.available.playlistIDs.contains(playlist.id) ? "Downloaded" : "")
                    .offlineDimmed(available: downloads.available.playlistIDs.contains(playlist.id))
                    .contextMenu {
                        CoverMenuItems(itemID: playlist.id, imageTag: playlist.imageTag, owner: .playlist, pickingCover: $pickingCover)
                        Button("Delete Playlist", glyph: .trash, role: .destructive) { pendingDelete = playlist }
                            .requiresServer()
                    }
                }
            }
            .padding(.horizontal, theme.spacing.screenInset)
            .padding(.top, theme.grid.headSpace)
            .padding(.bottom, theme.grid.tailSpace)
        }
        .overlay(alignment: .top) {
            if playlists.isEmpty {
                if !store.hasSyncedOnce {
                    LibraryEmptyState()
                        .frame(maxHeight: .infinity)
                } else if loaded {
                    EmptyPrompt("Make a Playlist", message: "Gather songs for any mood, then find them here and on Home.", button: "New Playlist") {
                        showNew = true
                    }
                    .requiresServer()
                    .padding(.top, theme.grid.lines(1))
                }
            }
        }
        .themedBackground()
        .navigationTitle("Playlists")
        .coverImagePicker(itemID: $pickingCover, owner: .playlist)
        .listBar {
            Button { showNew = true } label: { TintedBarIcon(glyph: .add) }
                .requiresServer()
                .accessibilityLabel("New Playlist")
        }
        .alert("New Playlist", isPresented: $showNew) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) { newName = "" }
            Button("Create") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                newName = ""
                guard !name.isEmpty else { return }
                Task {
                    do { try await store.editor.createPlaylist(name: name) } catch {
                        actions.editFailed("create playlists", error)
                    }
                }
            }
        }
        .confirmationDialog(
            "Delete “\(pendingDelete?.name ?? "")”?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Playlist", role: .destructive) {
                guard let playlist = pendingDelete else { return }
                Task {
                    do {
                        try await store.editor.deletePlaylist(id: playlist.id)
                        downloads.remove(collectionID: playlist.id)
                    } catch {
                        actions.editFailed("delete this playlist", error)
                    }
                }
            }
        } message: {
            Text("This deletes it from your Jellyfin server for all your devices.")
        }
        .task { await store.observe(store.database.playlists()) { playlists = $0; loaded = true } }
        .enableInjection()
    }
}

/// Playlist page: full-bleed artwork, name and stats, then tracks. Rename, edit, delete in the menu.
struct PlaylistDetailView: View {
    @ObserveInjection var inject
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var store
    @Environment(LibraryActions.self) private var actions
    @Environment(AudioPlayer.self) private var player
    @Environment(DownloadsStore.self) private var downloads
    @State private var playlist: PlaylistRecord
    @State private var items: [PlaylistItem] = []
    /// Set after the first read, so the empty state doesn't flash before the songs arrive.
    @State private var loaded = false
    @State private var showPicker = false
    @State private var showRename = false
    @State private var newName = ""
    @State private var showEditor = false
    @State private var confirmDelete = false
    @State private var pickingCover: String?

    init(playlist: PlaylistRecord) {
        _playlist = State(initialValue: playlist)
    }

    private var tracks: [TrackRecord] { items.map(\.track) }

    var body: some View {
        ScrollView {
            VStack(spacing: theme.grid.lines(1)) {
                VStack(spacing: theme.spacing.md) {
                    ArtworkHero(artwork: store.cover(for: playlist, maxPixelWidth: 1320), fadesIntoPage: playlist.imageTag != nil)
                    DetailHeader(playlist.name, metadata: "\(playlist.trackCount) songs · \(Duration.milliseconds(playlist.durationMs).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))")
                }

                if loaded, items.isEmpty {
                    emptyState
                }

                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let track = item.track
                        PlayableRow(trackID: track.id, index: index, tracks: { tracks.map(QueuedTrack.init) }) {
                            TrackRow(
                                title: track.title,
                                subtitle: track.artistName,
                                duration: track.durationMs.map { .milliseconds($0) },
                                leading: .artwork(store.artwork(itemID: track.albumID, tag: track.albumImageTag, maxPixelWidth: 144)),
                                isPlaying: player.current?.trackID == track.id,
                                isDownloaded: downloads.isDownloaded(track.id)
                            )
                            .padding(.horizontal, theme.spacing.screenInset)
                            .padding(.vertical, theme.spacing.sm)
                        }
                    }
                }
            }
            .padding(.bottom, theme.grid.tailSpace)
        }
        // Full-bleed art: no bar background or blur band under the navigation bar.
        .detailPageChrome()
        .detailBarButtons {
            DownloadButton(collectionID: playlist.id, canDownload: !items.isEmpty) {
                downloads.download(playlist: playlist, trackIDs: tracks.map(\.id), albumIDs: tracks.compactMap(\.albumID))
            }
            Menu {
                Button("Rename", glyph: .edit) {
                    newName = playlist.name
                    showRename = true
                }
                .requiresServer()
                CoverMenuItems(itemID: playlist.id, imageTag: playlist.imageTag, owner: .playlist, pickingCover: $pickingCover)
                Button("Edit Songs", glyph: .playlist) { showEditor = true }
                    .requiresServer()
                    .disabled(items.isEmpty)
                Divider()
                Button("Delete Playlist", glyph: .trash, role: .destructive) { confirmDelete = true }
                    .requiresServer()
            } label: {
                TintedBarIcon(glyph: .more)
            }
            .accessibilityLabel("More")
        }
        .alert("Rename Playlist", isPresented: $showRename) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, name != playlist.name else { return }
                run("rename this playlist") { try await store.editor.renamePlaylist(id: playlist.id, to: name) }
            }
        }
        .confirmationDialog("Delete “\(playlist.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Playlist", role: .destructive) {
                Task {
                    do {
                        try await store.editor.deletePlaylist(id: playlist.id)
                        downloads.remove(collectionID: playlist.id)
                        dismiss()
                    } catch {
                        actions.editFailed("delete this playlist", error)
                    }
                }
            }
        } message: {
            Text("This deletes it from your Jellyfin server for all your devices.")
        }
        .coverImagePicker(itemID: $pickingCover, owner: .playlist)
        .sheet(isPresented: $showPicker) {
            LibraryPicker(target: .playlist(id: playlist.id))
                .presentationBackground(theme.palette.background)
        }
        .sheet(isPresented: $showEditor) {
            PlaylistEditor(playlistID: playlist.id, playlistName: playlist.name, items: items)
                .presentationBackground(theme.palette.background)
        }
        .task { await observe() }
        .enableInjection()
    }

    /// `action` completes the failure message ("Couldn't rename this playlist", or the ask-your-admin one).
    private func run(_ action: String, _ work: @escaping () async throws -> Void) {
        Task {
            do { try await work() } catch { actions.editFailed(action, error) }
        }
    }

    /// Under the header, like the Podcasts tab's: what goes here and a way to add it.
    private var emptyState: some View {
        EmptyPrompt("Fill This Playlist", message: "Pick songs from your library, or long-press any song and choose Add to Playlist.", button: "Add Songs") {
            showPicker = true
        }
        .requiresServer()
    }

    private func observe() async {
        async let items: Void = observeItems()
        async let record: Void = observeRecord()
        _ = await (items, record)
    }

    private func observeItems() async {
        do {
            for try await value in store.observe(store.database.playlistItems(playlistID: playlist.id)) {
                items = value
                loaded = true
            }
        } catch { Log.observationFailed(error) }
    }

    private func observeRecord() async {
        do {
            for try await value in store.observe(store.database.playlistObservation(id: playlist.id)) {
                if let value { playlist = value }
            }
        } catch { Log.observationFailed(error) }
    }
}

/// Reorder (drag) and remove (swipe) songs. Each change is sent to the server right away.
private struct PlaylistEditor: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var store
    @Environment(LibraryActions.self) private var actions
    let playlistID: String
    let playlistName: String
    @State var items: [PlaylistItem]
    /// Server removals made during this edit, each returning the songs it removed (none if it
    /// failed). Announced with Undo when the editor closes, since the banner would sit behind the
    /// sheet; waiting on these means a quick Done still gets its Undo.
    @State private var removals: [Task<[String], Never>] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    TrackRow(
                        title: item.track.title,
                        subtitle: item.track.artistName,
                        leading: .artwork(store.artwork(itemID: item.track.albumID, tag: item.track.albumImageTag, maxPixelWidth: 144))
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                .onMove(perform: move)
                .onDelete(perform: delete)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))
            .onDisappear { announceRemovals() }
            .navigationTitle("Edit Songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                TintedSheetButton("Done", glyph: .check, placement: .confirmationAction) { dismiss() }
            }
            // Brand bar titles and the tinted Back (SwiftUI's own bar appearances ignore the proxy).
            .tintedSystemBack()
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        guard let from = source.first else { return }
        let item = items[from]
        items.move(fromOffsets: source, toOffset: destination)
        let newIndex = items.firstIndex(of: item) ?? 0
        guard let entryID = item.entry.entryID else { return }
        Task {
            do { try await store.editor.movePlaylistEntry(id: playlistID, entryID: entryID, to: newIndex) } catch {
                actions.editFailed("reorder this playlist", error)
            }
        }
    }

    private func delete(at offsets: IndexSet) {
        let entryIDs = offsets.compactMap { items[$0].entry.entryID }
        let trackIDs = offsets.map { items[$0].entry.trackID }
        items.remove(atOffsets: offsets)
        removals.append(Task {
            do {
                try await store.editor.removeFromPlaylist(id: playlistID, entryIDs: entryIDs)
                return trackIDs
            } catch {
                actions.editFailed("remove songs from this playlist", error)
                return []
            }
        })
    }

    private func announceRemovals() {
        let pending = removals
        removals = []
        guard !pending.isEmpty else { return }
        let (id, name, store, actions) = (playlistID, playlistName, store, actions)
        Task {
            var trackIDs: [String] = []
            for removal in pending { trackIDs += await removal.value }
            if !trackIDs.isEmpty { actions.removedFromPlaylist(id: id, name: name, trackIDs: trackIDs, store: store) }
        }
    }
}
