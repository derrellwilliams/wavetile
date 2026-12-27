import DesignSystem
import Podcasts
import SwiftUI

/// A tile on the Podcasts tab's Your Top Shows shelf: a show the user listens to most. No new-episode
/// badge here (user-specified); the Shows page keeps it.
struct TopShowLink: View {
    @Environment(\.zoomNamespace) private var zoom
    let summary: ShowSummary

    private var sourceID: String { "top-\(summary.show.feedURL)" }

    var body: some View {
        NavigationLink(value: PodcastRoute.show(route)) {
            ShowTile(title: summary.show.title, subtitle: summary.show.author, artworkURL: summary.show.artworkURL)
                .zoomSource(sourceID, in: zoom)
        }
        .buttonStyle(.pressable)
    }

    private var route: ShowRoute {
        var route = ShowRoute(summary.show)
        route.sourceID = sourceID
        return route
    }
}
