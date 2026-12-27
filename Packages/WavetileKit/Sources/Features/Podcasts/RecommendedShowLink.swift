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

/// Recommended for You, opened from the last of the Podcasts tab's links. The picks are kept fresh
/// in the background (`PodcastsStore.refreshAll`); opening the page tops them up (cached, so this is
/// cheap). Only show titles and genre IDs leave the device.
struct RecommendedShowsView: View {
    @Environment(\.theme) private var theme
    @Environment(PodcastsStore.self) private var podcasts
    @State private var shows: [RecommendedShow] = []
    /// Starts true so an empty cache shows the loading mark, not the empty state, until the
    /// refresh has had its say.
    @State private var isRefreshing = true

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
            if shows.isEmpty { emptyOverlay }
        }
        .themedBackground()
        // Shorter than the link's "Recommended for You": that's wider than the screen at the large title size.
        .navigationTitle("Recommended")
        .listBar()
        .onAppear { shows = podcasts.current(podcasts.database.recommendedShows()) ?? shows }
        .task {
            do {
                for try await value in podcasts.observe(podcasts.database.recommendedShows()) { shows = value }
            } catch { Log.observationFailed(error) }
        }
        .task {
            // Offline there's nothing to fetch; the cached picks (if any) stay.
            if Connectivity.shared.hasNetwork { await podcasts.refreshRecommendations() }
            isRefreshing = false
        }
    }

    @ViewBuilder private var emptyOverlay: some View {
        if isRefreshing {
            LoadingMark()
        } else if !Connectivity.shared.hasNetwork {
            EmptyState("No Recommendations", message: "Recommendations load when you're back online.")
        } else {
            EmptyState("No Recommendations Yet", message: "Follow and listen to a few shows to get suggestions here.")
        }
    }
}
