import DesignSystem
import GRDB
import Podcasts
import SwiftUI
import UniformTypeIdentifiers

/// The Podcasts tab: Continue Listening, New Episodes, Your Top Shows, then the library shortcuts
/// (Recommended for You last), and nothing below (user-specified order). Latest Podcast Episodes also
/// stays on Home. The gear opens the podcast settings; the profile drawer only holds the on/off switch.
struct PodcastsView: View {
    @ObserveInjection var inject
    @Environment(\.theme) private var theme
    @Environment(PodcastsStore.self) private var podcasts
    @Environment(\.openPodcastSearch) private var openPodcastSearch
    @State private var continueListening: [EpisodeItem] = []
    @State private var latest: [EpisodeItem] = []
    @State private var topShows: [ShowSummary] = []
    @State private var hasShows = true
    /// The shelves were read for the first frame.
    @State private var hasLoaded = false
    let reselects: Int
    /// Owned by the main tab view, so the player can open an episode or show here.
    @Binding var path: NavigationPath
    @State private var refreshRequests = 0
    /// Refreshes finished with `-instantRefresh`.
    @State private var instantRefreshes = 0
    /// Driven by `onTabReselect`: a tab tap scrolls to the top, or at the top refreshes.
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @Namespace private var zoom
    @State private var showSettings = false
    /// `-openLatestEpisode` fires once per launch, not on every refresh of the list.
    @State private var didOpenLatest = false
    @State private var showAddFeed = false
    @State private var showImporter = false
    @State private var importMessage: String?

    var body: some View {
        NavigationStack(path: $path) {
            page
                .tabRootChrome {
                    AddPodcastMenu(showAddFeed: $showAddFeed, showImporter: $showImporter)
                    Button { showSettings = true } label: { TintedBarIcon("Podcast Settings", glyph: .settings) }
                        .accessibilityLabel("Podcast Settings")
                }
                .podcastDestinations(zoom: zoom) { path.append($0) }
        }
        .sheet(isPresented: $showSettings) {
            PodcastSettingsView()
                .presentationDetents([.large])
                .presentationBackground(theme.palette.background)
        }
        .enableInjection()
    }

    private var page: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: theme.grid.sectionSpace) {
                OfflineNotice(podcasts: true)
                if !hasShows {
                    emptyState
                }
                if !continueListening.isEmpty {
                    EpisodeShelf(title: "Continue Listening", items: continueListening)
                }
                if !latest.isEmpty {
                    EpisodeShelf(title: "New Episodes", items: latest, playSource: .latest)
                }
                if !topShows.isEmpty {
                    ShelfSection("Your Top Shows", items: topShows) { TopShowLink(summary: $0) }
                }
                libraryLinks
            }
            .padding(.top, theme.grid.headSpace)
            .padding(.bottom, theme.grid.tailSpace)
        }
        .themedBackground()
        // The offline notice (and dimming) slide in and out.
        .animatesConnectivity()
        .navigationTitle("Podcasts")
        .markRefreshable(trigger: refreshRequests) {
            await refresh()
        }
        .accessibilityIdentifier(DebugFlags.instantRefresh ? "podcasts-refreshed-\(instantRefreshes)" : "")
        .onTabReselect(reselects, path: $path, scrollPosition: $scrollPosition) { refreshRequests += 1 }
        .onAppear(perform: loadFirstFrame)
        // On the always-present scroll view: a task on a shelf that isn't shown never runs.
        .task { await observe(podcasts.database.continueListening()) { continueListening = $0 } }
        .task {
            await observe(podcasts.database.latestEpisodes(limit: 15)) {
                latest = $0
                if DebugFlags.openLatestEpisode, !didOpenLatest, let first = $0.first {
                    didOpenLatest = true
                    path.append(PodcastRoute.episode(id: first.id))
                }
            }
        }
        .task { await observe(podcasts.database.followedShows()) { hasShows = !$0.isEmpty } }
        .task { await observe(podcasts.database.topShows()) { topShows = $0 } }
        .sheet(isPresented: $showAddFeed) { AddFeedSheet() }
        .opmlImporter(isPresented: $showImporter, message: $importMessage)
    }

    /// The tab opens with its shelves in place. Without this the shortcuts show alone at the top
    /// for a frame or two, then jump down when the shelves arrive.
    private func loadFirstFrame() {
        guard !hasLoaded else { return }
        hasLoaded = true
        let database = podcasts.database
        continueListening = podcasts.current(database.continueListening()) ?? []
        latest = podcasts.current(database.latestEpisodes(limit: 15)) ?? []
        topShows = podcasts.current(database.topShows()) ?? []
        hasShows = podcasts.current(database.followedShows())?.isEmpty != true
    }

    private func refresh() async {
        if DebugFlags.instantRefresh {
            instantRefreshes += 1
            return
        }
        // Offline there is nothing to fetch (tab tap and pull alike); the scroll to top still plays.
        guard Connectivity.shared.hasNetwork else { return }
        await podcasts.refreshAll()
    }

    /// The first load appears as-is; later changes animate.
    private func observe<T: Sendable & Equatable>(_ observation: GRDBObservation<T>, update: (T) -> Void) async {
        await podcasts.observe(observation, animation: theme.motion.smooth, update: update)
    }

    private var libraryLinks: some View {
        VStack(spacing: 0) {
            ForEach(EpisodeList.allCases, id: \.self) { list in
                NavigationLink(value: PodcastRoute.list(list)) {
                    LinkRow(title: list.title, glyph: list.glyph)
                }
                .buttonStyle(.plain)
            }
            NavigationLink(value: PodcastRoute.shows) {
                LinkRow(title: "Shows", glyph: .collection)
            }
            .buttonStyle(.plain)
            NavigationLink(value: PodcastRoute.recommended) {
                LinkRow(title: "Recommended for You", glyph: .rate)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, theme.spacing.screenInset)
    }

    /// Feed links and OPML import live in the + menu and Podcast Settings.
    private var emptyState: some View {
        EmptyPrompt("Find Your Shows", message: "Follow a show to see its episodes here.", button: "Find Shows") {
            openPodcastSearch()
        }
    }
}

typealias GRDBObservation<T> = ValueObservation<ValueReducers.Fetch<T>>

/// The "+" on the Podcasts tab: search, add a feed link, or import OPML.
struct AddPodcastMenu: View {
    @Environment(\.openPodcastSearch) private var openPodcastSearch
    @Binding var showAddFeed: Bool
    @Binding var showImporter: Bool

    var body: some View {
        Menu {
            Button("Search Apple Podcasts", glyph: .search) { openPodcastSearch() }
            Button("Add Show by Link", glyph: .feed) { showAddFeed = true }
            Button("Import OPML", glyph: .download) { showImporter = true }
        } label: {
            TintedBarIcon("Add Podcast", glyph: .add)
        }
        .accessibilityLabel("Add Podcast")
    }
}

extension View {
    /// The OPML file picker; reports how many shows were added.
    func opmlImporter(isPresented: Binding<Bool>, message: Binding<String?>) -> some View {
        modifier(OPMLImporter(isPresented: isPresented, message: message))
    }
}

private struct OPMLImporter: ViewModifier {
    @Environment(PodcastsStore.self) private var podcasts
    @Binding var isPresented: Bool
    @Binding var message: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [UTType(filenameExtension: "opml") ?? .xml, .xml]) { result in
                guard case let .success(url) = result else { return }
                Task {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    // Bound the read itself, before allocating memory for an untrusted file.
                    guard let file = try? FileHandle(forReadingFrom: url) else {
                        message = "That file couldn't be read."
                        return
                    }
                    defer { try? file.close() }
                    guard let data = try? file.read(upToCount: 5_000_000), data.count < 5_000_000 else {
                        message = "That file couldn't be read."
                        return
                    }
                    message = "Importing…"
                    let added = await podcasts.importOPML(data)
                    message = added == 0 ? "No new shows found in that file." : "Added \(added) show\(added == 1 ? "" : "s")."
                }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil && message != "Importing…" }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            }
    }
}
