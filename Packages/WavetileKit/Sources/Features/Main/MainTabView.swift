import DesignSystem
import GRDB
import Library
import Playback
import Podcasts
import SwiftUI
import UIKit

struct MainTabView: View {
    @ObserveInjection var inject
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.gridContentWidth) private var gridContentWidth
    let app: AppModel
    let signedIn: AppModel.SignedIn
    @State private var home: HomeModel
    @State private var searchText = ""
    @State private var showNowPlaying = false
    /// Whether Now Playing opened full screen (a wide window, where a sheet would sit across the
    /// fold). Set when it opens and kept until it closes, so folding the phone doesn't close it.
    @State private var playerIsFullScreen = false
    @State private var connectivity = Connectivity.shared
    @State private var actions = LibraryActions()
    @State private var homePath = NavigationPath()
    @State private var musicPath = NavigationPath()
    @State private var podcastsPath = NavigationPath()
    /// The last page the player opened and its tab's stack right after, so opening the same page
    /// again from the player doesn't stack a copy on top of it. The whole stack is compared, not
    /// its depth: a page the user opened at the same depth since is a different stack.
    @State private var playerRoute: (route: AnyHashable, tab: AppTab, path: NavigationPath)?
    /// Bumped per tab when its tab is tapped while already selected: back to the root, then a refresh.
    @State private var reselects: [AppTab: Int] = [:]
    @Namespace private var playerZoom
    @State private var selection: AppTab = DebugFlags.initialTab
    // Debug launch argument `-openSettings` starts with the drawer open (screenshots, design review).
    @State private var showSettings = DebugFlags.openSettings
    /// Whether each tab's navigation stack is showing its root screen (drives edge-swipe-to-open).
    @State private var atRoot: [AppTab: Bool] = [:]
    /// Search's All | Music | Podcasts filter (Podcasts' "+" opens Search on the Podcasts side).
    @State private var searchScope: MediaKind = .all
    @State private var showOPMLImporter = false
    @State private var opmlMessage: String?

    enum AppTab: String, Hashable { case home, music, podcasts, downloaded, search }

    init(app: AppModel, signedIn: AppModel.SignedIn) {
        self.app = app
        self.signedIn = signedIn
        let home = HomeModel(library: signedIn.library.api, database: signedIn.library.database, userID: signedIn.session.userID)
        home.onRecentlyPlayed = { [weak work = signedIn.work] albums in work?.widgets?.recentsChanged(albums) }
        home.isSigningOut = { signedIn.isShuttingDown }
        _home = State(initialValue: home)
    }

    var body: some View {
        SideDrawer(isOpen: $showSettings, edgeSwipeEnabled: atRoot[selection, default: true]) {
            tabs
                .environment(\.openProfile) { showSettings = true }
                .environment(\.openNowPlaying) { openPlayer() }
                .environment(\.openPodcastRoute, openPodcastRoute)
                .environment(\.openLibraryRoute, openLibraryRoute)
                .environment(\.openPodcastSearch, openPodcastSearch)
        } drawer: {
            SettingsDrawer(app: app, session: signedIn.session, isOpen: $showSettings)
        }
        // Sheets must sit inside the environment below, or their content can't find the library
        // store and SwiftUI traps (TestFlight 1.0.0 (2): Add to Collection crashed).
        .libraryActionSheets(actions)
        .environment(signedIn.library)
        .environment(\.isAudioPlaying, signedIn.player.isPlaying)
        .environment(signedIn.player)
        .environment(signedIn.downloads)
        .environment(signedIn.podcasts)
        .environment(connectivity)
        .environment(actions)
        // Once for the account, not per window; see `SessionWork`.
        .task { if !signedIn.isShuttingDown { signedIn.work.start() } }
        .task { await applyPodcastDebugFlags() }
        .reviewPrompt(app.reviewPrompt)
        .debugGridOverlay()
        // On launch and return, refresh stale content (>1h) and recheck edit permissions.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            async let permissions: Void = signedIn.library.loadPermissions()
            async let music: Void = signedIn.library.syncIfNeeded()
            async let podcasts: Void = signedIn.podcasts.refreshIfNeeded()
            _ = await (permissions, music, podcasts)
        }
        .enableInjection()
    }

    private var tabs: some View {
        TabView(selection: tabSelection) {
            Tab(value: .home) {
                HomeView(model: home, path: $homePath, reselects: reselects[.home, default: 0], userName: signedIn.session.userName, upNext: signedIn.podcasts.launchUpNext)
                    .environment(\.tabRootReporter, reporter(for: .home))
            } label: {
                tabLabel("Home", icon: Image(uiImage: WavetileMark.uiImage(color: theme.palette.accent)))
            }
            Tab(value: .music) {
                LibraryView(reselects: reselects[.music, default: 0], path: $musicPath)
                    .environment(\.tabRootReporter, reporter(for: .music))
            } label: {
                tabLabel("Music", glyph: .library)
            }
            // Opt-in from the profile drawer; music-only users never see it.
            if signedIn.podcasts.isEnabled {
                Tab(value: .podcasts) {
                    PodcastsView(reselects: reselects[.podcasts, default: 0], path: $podcastsPath)
                        .environment(\.tabRootReporter, reporter(for: .podcasts))
                } label: {
                    tabLabel("Podcasts", glyph: .podcasts)
                }
            }
            Tab(value: .downloaded) {
                DownloadedView(reselects: reselects[.downloaded, default: 0])
                    .environment(\.tabRootReporter, reporter(for: .downloaded))
            } label: {
                tabLabel("Downloads", glyph: .downloads)
            }
            Tab(value: .search, role: .search) {
                SearchView(text: $searchText, scope: $searchScope, reselects: reselects[.search, default: 0])
                    .environment(\.tabRootReporter, reporter(for: .search))
            } label: {
                tabLabel("Search", glyph: .search)
            }
        }
        // Required on iOS 27 for the detached search button (searchable lives in SearchView).
        .tabViewSearchActivation(.searchTabSelection)
        .tabBarMinimizeBehavior(.never)
        .onChange(of: signedIn.player.current?.queueID) {
            // With two windows both say so; the second call finds nothing new.
            signedIn.work.widgets?.playerChanged()
            home.albumStartedPlaying(signedIn.player.current?.albumID)
            signedIn.podcasts.playerChanged()
        }
        .onChange(of: signedIn.podcasts.isEnabled) { _, enabled in
            guard !enabled else { return }
            searchScope = .all
            if selection == .podcasts { selection = .home }
        }
        .sheet(isPresented: introBinding) {
            PodcastsIntroSheet(
                onFindShows: { openPodcastSearch() },
                onImport: { showOPMLImporter = true }
            )
            .environment(signedIn.podcasts)
        }
        .opmlImporter(isPresented: $showOPMLImporter, message: $opmlMessage)
        .onChange(of: signedIn.player.isPlaying) {
            signedIn.work.widgets?.playerChanged()
            if signedIn.player.isPlaying, scenePhase != .active { setOfflineNoticeAside() }
        }
        // Something that isn't downloaded was played offline (a row, Play, the queue, or a dropped stream).
        .onChange(of: signedIn.player.offlineNotice) { showOfflineNotice() }
        // One that came while the app was locked or behind Control Center: it says why the music
        // stopped, so it's shown on return, unless something plays again.
        .onChange(of: scenePhase) {
            if signedIn.player.isPlaying { setOfflineNoticeAside() } else { showOfflineNotice() }
        }
        .onOpenURL(perform: openLink)
        .onChange(of: signedIn.player.hasQueue) { _, hasQueue in
            if hasQueue, DebugFlags.openNowPlaying { openPlayer() }
        }
        .tabViewBottomAccessory(isEnabled: signedIn.player.hasQueue) {
            miniPlayer
        }
        .sheet(isPresented: playerBinding(fullScreen: false)) { nowPlaying }
        .fullScreenCover(isPresented: playerBinding(fullScreen: true)) { nowPlaying }
    }

    private var nowPlaying: some View {
        NowPlayingView()
            .presentationBackground(theme.palette.background)
            .navigationTransition(.zoom(sourceID: "miniPlayer", in: playerZoom))
    }

    /// Shown once, by a window that's active.
    private func showOfflineNotice() {
        guard scenePhase == .active, let notice = signedIn.player.offlineNotice, signedIn.work.claim(notice) else { return }
        actions.showOffline()
    }

    /// Music playing again answers a notice nobody saw, so it's claimed unshown: otherwise some
    /// later, unrelated return to the app (a pause, then Control Center) would show it.
    private func setOfflineNoticeAside() {
        if let notice = signedIn.player.offlineNotice { _ = signedIn.work.claim(notice) }
    }

    private func openPlayer() {
        if !showNowPlaying { playerIsFullScreen = theme.grid.isWide(gridContentWidth) }
        showNowPlaying = true
    }

    private func playerBinding(fullScreen: Bool) -> Binding<Bool> {
        Binding(
            get: { showNowPlaying && playerIsFullScreen == fullScreen },
            set: { if !$0, playerIsFullScreen == fullScreen { showNowPlaying = false } }
        )
    }
}

extension MainTabView {
    /// Widget deep links: `wavetile://album/<id>` pushes the album on Home; `now-playing` opens the player.
    fileprivate func openLink(_ url: URL) {
        guard url.scheme == "wavetile" else { return }
        showSettings = false
        switch url.host() {
        case "now-playing":
            if signedIn.player.hasQueue { openPlayer() }
        case "album":
            let id = url.lastPathComponent
            guard let record = try? signedIn.library.database.album(id: id) else { return }
            selection = .home
            homePath = NavigationPath([LibraryRoute.album(AlbumRoute(album: record.summary, sourceID: "link-\(id)"))])
        default:
            break
        }
    }

    /// The tab selection; TabView sets it again when the selected tab is tapped, which
    /// means back to the root and, where the tab refreshes, a refresh.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { selection },
            set: { tab in
                if tab == selection { reselects[tab, default: 0] += 1 }
                selection = tab
            }
        )
    }

    /// The first time podcasts are turned on (once the drawer has closed), explain them.
    private var introBinding: Binding<Bool> {
        Binding(
            get: { signedIn.podcasts.isEnabled && !signedIn.podcasts.hasSeenIntro && !showSettings },
            set: { if !$0 { signedIn.podcasts.hasSeenIntro = true } }
        )
    }

    /// `-enablePodcasts`, `-followFeed <url>` and `-playLatestEpisode` (debug builds only).
    private func applyPodcastDebugFlags() async {
        let podcasts = signedIn.podcasts
        if DebugFlags.enablePodcasts {
            podcasts.hasSeenIntro = true
            podcasts.isEnabled = true
        }
        if let feed = DebugFlags.followFeed, let show = try? await podcasts.follow(feedURL: feed) {
            if DebugFlags.playLatestEpisode, let latest = try? await podcasts.database.pool.read({ db in
                try EpisodeRecord.filter(Column("showID") == show.id).order(Column("publishedAt").desc).fetchOne(db)
            }), let item = try? podcasts.database.episodeNow(id: latest.id) {
                podcasts.play(item)
                if DebugFlags.openNowPlaying { openPlayer() }
            }
        }
    }

    /// From the player: closes it and opens the route on the Podcasts tab's stack (Home's when
    /// podcasts are off), on top of whatever is open there.
    fileprivate func openPodcastRoute(_ route: PodcastRoute) {
        showNowPlaying = false
        showSettings = false
        let tab: AppTab = signedIn.podcasts.isEnabled ? .podcasts : .home
        openFromPlayer(route, on: tab, path: tab == .podcasts ? $podcastsPath : $homePath)
    }

    /// From the player: closes it and opens an artist or album on the Music tab's stack, on top
    /// of whatever is open there.
    fileprivate func openLibraryRoute(_ route: LibraryRoute) {
        showNowPlaying = false
        showSettings = false
        // Transition sources and refreshed display metadata do not change the destination.
        let identity: AnyHashable
        switch route {
        case let .album(album): identity = AnyHashable("album:\(album.album.id)")
        case let .artist(id, _): identity = AnyHashable("artist:\(id)")
        default: identity = AnyHashable(route)
        }
        openFromPlayer(route, on: .music, path: $musicPath, identity: identity)
    }

    private func openFromPlayer<Route: Hashable>(
        _ route: Route, on tab: AppTab, path: Binding<NavigationPath>, identity: AnyHashable? = nil
    ) {
        let identity = identity ?? AnyHashable(route)
        selection = tab
        if let last = playerRoute, last.route == identity, last.tab == tab, last.path == path.wrappedValue { return }
        path.wrappedValue.append(route)
        playerRoute = (identity, tab, path.wrappedValue)
    }

    fileprivate func openPodcastSearch() {
        showSettings = false
        searchScope = .podcasts
        selection = .search
    }

    @ViewBuilder fileprivate var miniPlayer: some View {
        let player = signedIn.player
        if let track = player.current {
            MiniPlayerBar(
                title: track.title,
                // Episodes show their show; songs their artist.
                subtitle: track.isEpisode ? track.albumTitle : track.artist,
                artwork: signedIn.library.artwork(for: track, maxPixelWidth: 144),
                isPlaying: player.isPlaying,
                nextGlyph: track.isEpisode ? .skipForward : .next,
                nextTitle: track.isEpisode ? "Skip Forward \(Int(player.skipForwardInterval)) Seconds" : "Next",
                onPlayPause: { player.togglePlayPause() },
                onNext: { track.isEpisode ? player.skip(by: player.skipForwardInterval) : player.next() }
            )
            .contentShape(.rect)
            .onTapGesture { openPlayer() }
            .matchedTransitionSource(id: "miniPlayer", in: playerZoom)
            .accessibilityAction(named: "Open Now Playing") { openPlayer() }
        }
    }

    /// Icon only; the title is VoiceOver's name for the tab.
    private func tabLabel(_ title: String, glyph: Glyph) -> some View {
        tabLabel(title, icon: glyph.image(color: theme.palette.accent))
    }

    private func tabLabel(_ title: String, icon: Image) -> some View {
        // The glass tab bar forces template colors, so icons come with the accent baked in.
        icon.accessibilityLabel(title)
    }

    private func reporter(for tab: AppTab) -> TabRootReporter {
        TabRootReporter { isRoot in atRoot[tab] = isRoot }
    }
}

/// Lets a tab's root screen report whether it's visible, i.e. nothing is pushed on top of it.
struct TabRootReporter {
    var report: (Bool) -> Void = { _ in }
}

extension EnvironmentValues {
    @Entry var tabRootReporter = TabRootReporter()
    /// Opens the profile and settings drawer.
    @Entry var openProfile: () -> Void = {}
    /// Presents the Now Playing sheet.
    @Entry var openNowPlaying: () -> Void = {}
}

extension View {
    /// A tap on the already-selected tab (`reselects` counts them), one step per tap, never two
    /// at once: from a pushed screen, back to the tab's root; at the root but scrolled down, to
    /// the top; at the top, `refresh`. Binds `scrollPosition` to the tab's scroll view and tracks
    /// whether it is at the top. Attach it to the scroll view (Search: to the container of its
    /// lists). A tab with no `refresh` scrolls on every tap, so a stale at-top value (a scroll
    /// view swapped out) can't swallow one.
    func onTabReselect(_ reselects: Int, path: Binding<NavigationPath>, scrollPosition: Binding<ScrollPosition>, refresh: (() -> Void)? = nil) -> some View {
        modifier(TabReselect(reselects: reselects, path: path, scrollPosition: scrollPosition, refresh: refresh))
    }
}

enum DebugFlags {
    #if DEBUG
    static let openSettings = ProcessInfo.processInfo.arguments.contains("-openSettings")
    static let openFirstAlbum = ProcessInfo.processInfo.arguments.contains("-openFirstAlbum")
    /// With `-openFirstAlbum`, `-albumIndex 2` opens the third album on the first shelf (on Recently Played, only the six in its grid).
    static let albumIndex = UserDefaults.standard.integer(forKey: "albumIndex")
    /// `-autoplay` starts the album opened by `-openFirstAlbum`; `-openNowPlaying` then shows the player.
    static let autoplay = ProcessInfo.processInfo.arguments.contains("-autoplay")
    static let openNowPlaying = ProcessInfo.processInfo.arguments.contains("-openNowPlaying")
    /// `-autodownload` downloads the album opened by `-openFirstAlbum`.
    static let autodownload = ProcessInfo.processInfo.arguments.contains("-autodownload")
    /// `-tab music` starts on that tab.
    static let initialTab: MainTabView.AppTab = UserDefaults.standard.string(forKey: "tab").flatMap(MainTabView.AppTab.init) ?? .home
    static let enablePodcasts = ProcessInfo.processInfo.arguments.contains("-enablePodcasts")
    /// `-followFeed https://…` follows that feed at launch; `-playLatestEpisode` then plays its newest episode.
    static let followFeed = UserDefaults.standard.string(forKey: "followFeed").flatMap(URL.init(string:))
    static let playLatestEpisode = ProcessInfo.processInfo.arguments.contains("-playLatestEpisode")
    /// `-openLatestEpisode` opens the newest followed episode's page on the Podcasts tab.
    static let openLatestEpisode = ProcessInfo.processInfo.arguments.contains("-openLatestEpisode")
    /// `-freshHome` shows Home as a new listener sees it: no play history or podcast Up Next.
    static let freshHome = ProcessInfo.processInfo.arguments.contains("-freshHome")
    /// `-openArtist` (with `-openFirstAlbum`) goes on to that album's artist page.
    static let openArtist = ProcessInfo.processInfo.arguments.contains("-openArtist")
    /// `-openSection albums` (with `-tab music`) opens that Music section.
    static let openSection = UserDefaults.standard.string(forKey: "openSection").flatMap(LibrarySection.init)
    /// `-askForReview` skips `ReviewPrompt`'s waits: the next finished song asks for a rating.
    static let askForReview = ProcessInfo.processInfo.arguments.contains("-askForReview")
    /// `-gridOverlay` draws the layout grid (14 columns, more in a wider window; 20pt module lines) over the app and Now Playing.
    static let gridOverlay = ProcessInfo.processInfo.arguments.contains("-gridOverlay")
    /// `-instantRefresh` makes a Podcasts refresh finish at once without the network, and counts them
    /// in the page's accessibility identifier (`podcasts-refreshed-2`) for the UI test.
    static let instantRefresh = ProcessInfo.processInfo.arguments.contains("-instantRefresh")
    /// `-showSignIn` opens the sign-in screen without signing the real account out. For looking only:
    /// it runs on a stand-in app, so signing in there doesn't open the main UI.
    static let showSignIn = ProcessInfo.processInfo.arguments.contains("-showSignIn")
    #else
    static let freshHome = false
    static let openSettings = false
    static let openFirstAlbum = false
    static let initialTab: MainTabView.AppTab = .home
    static let albumIndex = 0
    static let autoplay = false
    static let openNowPlaying = false
    static let autodownload = false
    static let enablePodcasts = false
    static let followFeed: URL? = nil
    static let playLatestEpisode = false
    static let openLatestEpisode = false
    static let openArtist = false
    static let openSection: LibrarySection? = nil
    static let askForReview = false
    static let gridOverlay = false
    static let instantRefresh = false
    #endif
}

extension View {
    /// Draws `GridOverlay` on top with the `-gridOverlay` debug flag. Sheets cover the app's overlay,
    /// so a full-screen sheet (Now Playing) applies this itself.
    func debugGridOverlay() -> some View {
        overlay { if DebugFlags.gridOverlay { GridOverlay().overlay(alignment: .bottomLeading) { GridOverlayCaption() } } }
    }
}

/// What the layout was told, over the drawn grid: columns, content width and where the bars are.
private struct GridOverlayCaption: View {
    @Environment(\.theme) private var theme
    @Environment(\.gridContentWidth) private var contentWidth
    @Environment(\.hasSideBar) private var hasSideBar

    var body: some View {
        Text("\(Int(theme.grid.columns(in: contentWidth))) columns in \(Int(contentWidth)) · \(hasSideBar ? "side" : "top") bar")
            .textStyle(.monoCaption)
            .foregroundStyle(theme.palette.accent)
            .background(theme.palette.background)
    }
}

/// See `View.onTabReselect`.
private struct TabReselect: ViewModifier {
    @Environment(\.theme) private var theme
    let reselects: Int
    @Binding var path: NavigationPath
    @Binding var scrollPosition: ScrollPosition
    let refresh: (() -> Void)?
    @State private var isAtTop = true

    func body(content: Content) -> some View {
        content
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                // Pulled past the top (a refresh in progress) counts as the top.
                geometry.contentOffset.y + geometry.contentInsets.top <= 2
            } action: { _, atTop in
                isAtTop = atTop
            }
            .onChange(of: reselects) {
                if !path.isEmpty {
                    path = NavigationPath()
                } else if let refresh, isAtTop {
                    refresh()
                } else {
                    withAnimation(theme.motion.smooth) { scrollPosition.scrollTo(edge: .top) }
                }
            }
    }
}
