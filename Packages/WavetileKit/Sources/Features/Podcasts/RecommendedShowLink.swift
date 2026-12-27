import DesignSystem
import Podcasts
import SwiftUI

/// A tile on the Recommended for You page: opens the show to preview and follow it. The
/// subtitle says why it's suggested, and Not Interested keeps it from coming back.
struct RecommendedShowLink: View {
    @Environment(PodcastsStore.self) private var podcasts
    @Environment(\.zoomNamespace) private var zoom
    let show: RecommendedShow

    private var sourceID: String { "recommended-\(show.directoryID)" }

    var body: some View {
        NavigationLink(value: PodcastRoute.show(route)) {
            ShowTile(title: show.title, subtitle: show.reason, artworkURL: show.artworkURL)
                .zoomSource(sourceID, in: zoom)
        }
        .buttonStyle(.pressable)
        .contextMenu {
            Button("Not Interested", glyph: .close) { podcasts.dismissRecommendation(show) }
        }
    }

    private var route: ShowRoute {
        var route = ShowRoute(feedURL: show.feedURL, title: show.title, author: show.author, artworkURL: show.artworkURL)
        route.sourceID = sourceID
        return route
    }
}

/// Recommended for You, opened from the last of the Podcasts tab's links. Recommendations refresh
/// when it opens (cached, so this is cheap); only show titles and genre IDs leave the device.
struct RecommendedShowsView: View {
    @Environment(\.theme) private var theme
    @Environment(PodcastsStore.self) private var podcasts
    @State private var shows: [RecommendedShow] = []
    /// The cached list was read for the first frame.
    @State private var hasLoaded = false
    @State private var isRefreshing = false

    var body: some View {
        ScrollView {
            CoverGrid {
                ForEach(shows) { RecommendedShowLink(show: $0) }
            }
            .padding(.horizontal, theme.spacing.screenInset)
            .padding(.top, theme.grid.headSpace)
            .padding(.bottom, theme.grid.tailSpace)
        }
        .overlay {
            if shows.isEmpty, hasLoaded, !isRefreshing {
                EmptyState("No Recommendations Yet", message: "Follow and listen to a few shows to get suggestions here.")
            }
        }
        .themedBackground()
        .navigationTitle("Recommended for You")
        .listBar()
        .onAppear {
            guard !hasLoaded else { return }
            shows = podcasts.current(podcasts.database.recommendedShows()) ?? []
            hasLoaded = true
        }
        .task {
            do {
                for try await value in podcasts.observe(podcasts.database.recommendedShows()) { shows = value }
            } catch { Log.observationFailed(error) }
        }
        .task {
            isRefreshing = true
            await podcasts.refreshRecommendations()
            isRefreshing = false
        }
    }
}
