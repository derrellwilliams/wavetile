import DesignSystem
import Playback
import SwiftUI

/// Now Playing + Up Next in a sheet. Drag to reorder, swipe to remove, tap to jump.
struct QueueView: View {
    var body: some View {
        NavigationStack {
            QueueList()
                .navigationTitle("Queue")
                .navigationBarTitleDisplayMode(.inline)
                // Brand bar titles and the tinted Back (SwiftUI's own bar appearances ignore the proxy).
                .tintedSystemBack()
        }
    }
}

/// The queue's list: the sheet's, and Now Playing's own panel on iPhone Duo's inner display.
struct QueueList: View {
    @Environment(\.theme) private var theme
    @Environment(AudioPlayer.self) private var player
    @Environment(LibraryStore.self) private var store
    @Environment(PodcastsStore.self) private var podcasts
    /// In Now Playing's panel rather than a sheet: outside a sheet iOS fills a plain list's
    /// section footer with black, so the empty note is a row there.
    var inPanel = false

    var body: some View {
        List {
            if let current = player.current {
                Section("Now Playing") {
                    row(current, isPlaying: true)
                }
            }
            Section {
                if inPanel, player.queue.upNext.isEmpty {
                    Text(emptyNote)
                        .textStyle(.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .moveDisabled(true)
                        .deleteDisabled(true)
                }
                ForEach(player.queue.upNext) { track in
                    Button { player.jump(to: track.queueID) } label: { row(track, isPlaying: false) }
                        .buttonStyle(.plain)
                }
                .onMove {
                    player.moveUpNext(fromOffsets: $0, toOffset: $1)
                    podcasts.syncQueueOrder()
                }
                .onDelete { offsets in
                    let upcoming = Array(player.queue.upNext)
                    for track in offsets.map({ upcoming[$0] }) {
                        player.remove(track.queueID)
                        // Episodes also leave the saved podcast Up Next.
                        if track.isEpisode { podcasts.removeFromUpNext(track.trackID) }
                    }
                }
            } header: {
                Text("Up Next")
            } footer: {
                if !inPanel, player.queue.upNext.isEmpty {
                    Text(emptyNote)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(.active))
    }

    private var emptyNote: LocalizedStringKey {
        player.current?.isEpisode == true ? "Nothing queued. Long-press an episode to add it." : "Nothing queued. Long-press a song to add it."
    }

    private func row(_ track: QueuedTrack, isPlaying: Bool) -> some View {
        TrackRow(
            title: track.title,
            subtitle: track.isEpisode ? track.albumTitle : track.artist,
            duration: track.duration,
            leading: .artwork(store.artwork(for: track, maxPixelWidth: 144)),
            isPlaying: isPlaying
        )
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}
