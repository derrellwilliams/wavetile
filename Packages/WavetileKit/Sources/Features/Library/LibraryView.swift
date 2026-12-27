import DesignSystem
import Library
import Persistence
import SwiftUI

/// The Music tab (the Jellyfin library): browse sections and Recently Added.
struct LibraryView: View {
    @ObserveInjection var inject
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store
    @Environment(\.gridContentWidth) private var gridContentWidth
    @Namespace private var zoom
    let reselects: Int
    /// Owned by the tab view, so the player can open an artist or album here.
    @Binding var path: NavigationPath
    @State private var refreshRequests = 0
    /// Driven by `onTabReselect`: a tab tap scrolls to the top, or at the top refreshes.
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var recentlyAdded: [AlbumRecord] = []
    /// `-openSection` fires once per launch.
    @State private var didOpenSection = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    OfflineNotice(gap: theme.spacing.md)
                    // iPhone Duo's inner display: the sections in the cover grid's columns, so a
                    // short list doesn't leave most of the screen empty.
                    if theme.grid.isWide(gridContentWidth) {
                        LazyVGrid(columns: theme.grid.coverColumns(theme.grid.halfCover, in: gridContentWidth), alignment: .leading, spacing: 0) {
                            sectionLinks
                        }
                    } else {
                        sectionLinks
                    }

                    LibrarySyncStatus()

                    if !recentlyAdded.isEmpty {
                        Text("Recently Added")
                            .textStyle(.sectionHeader)
                            .foregroundStyle(theme.palette.textPrimary)
                            .padding(.top, theme.grid.sectionSpace)
                            .padding(.bottom, theme.spacing.lg)
                            .accessibilityAddTraits(.isHeader)
                        CoverGrid {
                            ForEach(recentlyAdded) { album in
                                AlbumLink(album: album.summary, context: "library-recent")
                            }
                        }
                    }
                }
                .padding(.horizontal, theme.spacing.screenInset)
                .padding(.bottom, theme.grid.tailSpace)
                // The sync line fading in or out moves Recently Added smoothly, not in a jump.
                // Keyed on isSyncing (flips twice a sync), not the progress count, which changes
                // every page and would redraw this whole tab.
                .animation(theme.motion.smooth, value: store.isSyncing)
                .animation(theme.motion.smooth, value: store.syncError)
            }
            .themedBackground()
            // The offline notice (and dimming) slide in and out.
            .animatesConnectivity()
            .markRefreshable(trigger: refreshRequests) { await store.syncNow() }
            .onTabReselect(reselects, path: $path, scrollPosition: $scrollPosition) { refreshRequests += 1 }
            .navigationTitle("Music")
            .tabRootChrome()
            .libraryDestinations(zoom: zoom) { path.append($0) }
            .task {
                // Once per launch, not each time Music shows again.
                if let section = DebugFlags.openSection, !didOpenSection {
                    didOpenSection = true
                    path.append(LibraryRoute.section(section))
                }
            }
            .task {
                do {
                    for try await albums in store.observe(store.database.recentlyAddedAlbums(limit: 12)) {
                        recentlyAdded = albums
                    }
                } catch { Log.observationFailed(error) }
            }
        }
        .enableInjection()
    }

    private var sectionLinks: some View {
        ForEach(LibrarySection.allCases, id: \.self) { section in
            NavigationLink(value: LibraryRoute.section(section)) {
                LinkRow(title: section.title, glyph: section.glyph)
            }
            .buttonStyle(.plain)
        }
    }
}

/// The sync progress line. Its own view so per-page progress redraws only this line.
private struct LibrarySyncStatus: View {
    @Environment(\.theme) private var theme
    @Environment(LibraryStore.self) private var store

    var body: some View {
        if let status = store.statusText {
            HStack(spacing: theme.spacing.sm) {
                ProgressView().controlSize(.small)
                Text(status)
            }
            .textStyle(.caption)
            .foregroundStyle(theme.palette.textSecondary)
            .padding(.top, theme.spacing.sm)
            .transition(.opacity)
        } else if let error = store.syncError {
            Label(error, glyph: .warning)
                .textStyle(.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .padding(.top, theme.spacing.sm)
                .transition(.opacity)
        }
    }
}
