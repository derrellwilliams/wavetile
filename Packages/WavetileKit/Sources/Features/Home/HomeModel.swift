import DesignSystem
import Foundation
import JellyfinKit
import Library
import Observation
import Persistence

@Observable
final class HomeModel {
    struct Shelf: Identifiable {
        /// `mostPlayed` is shown as Heavy Rotation.
        enum Kind: String { case recentlyPlayed, mostPlayed, recentlyAdded }
        let kind: Kind
        var albums: [AlbumSummary]
        var id: Kind { kind }

        var title: String {
            switch kind {
            case .recentlyPlayed: "Recently Played"
            case .mostPlayed: "Heavy Rotation"
            case .recentlyAdded: "Recently Added"
            }
        }
    }

    /// A genre's shelf of random albums (shown while there's little play history).
    struct GenreShelf: Identifiable {
        let genre: String
        let albums: [AlbumSummary]
        var id: String { genre }
    }

    struct Spotlight: Identifiable {
        let artistID: String
        let name: String
        let albums: [AlbumSummary]
        var id: String { artistID }
    }

    private(set) var shelves: [Shelf] = []
    /// The most played albums of all time (Jellyfin's play counts), before anything Recently
    /// Played shows is taken out to make the Heavy Rotation shelf.
    @ObservationIgnored private var mostPlayedAll: [AlbumSummary] = []
    // Discovery shelves come from the local library alone, so Home has something to offer
    // before there's any play history. Random picks are reshuffled on pull to refresh.
    private(set) var stats: LibraryStats?
    private(set) var genreShelves: [GenreShelf] = []
    /// Up to three artists with 3+ albums, at the bottom of Home.
    private(set) var spotlights: [Spotlight] = []
    /// Old favorites gone quiet for a month, after the first spotlight; see `rediscover`.
    private var rediscoverPicks: [AlbumSummary] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    /// Called with the Recently Played albums after each load (feeds the widget).
    @ObservationIgnored var onRecentlyPlayed: (([AlbumSummary]) -> Void)?
    /// True once sign-out has begun: a load then would read a closing database, use a token that's
    /// being revoked, and hand the account's albums to the widgets after they were cleared.
    @ObservationIgnored var isSigningOut: () -> Bool = { false }
    private let library: LibraryClient?
    private let database: LibraryDatabase?
    /// Albums the user removed from Recently Played. Local only: Jellyfin's play history and
    /// counts are untouched, and playing the album again brings it back. Always read from storage:
    /// each window has its own model, and a copy kept here would undo the other window's changes.
    private var hiddenRecents: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: hiddenRecentsKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: hiddenRecentsKey) }
    }
    @ObservationIgnored private let hiddenRecentsKey: String
    /// Visits (a minute or more on Home) that have shown the welcome card, per account.
    @ObservationIgnored private let welcomeVisitsKey: String
    /// Read once per launch, so the card never disappears in the middle of a visit.
    @ObservationIgnored private let welcomeVisits: Int
    @ObservationIgnored private var countedWelcomeVisit = false
    private static let welcomeVisitLimit = 1

    private static func hiddenRecentsKey(_ userID: String) -> String { "hiddenRecentlyPlayed.\(userID)" }
    private static func welcomeVisitsKey(_ userID: String) -> String { "welcomeVisits.\(userID)" }

    /// Sign-out: which albums the account hid and how often it saw the welcome card are its own
    /// data, so they leave the device with the rest.
    static func clearStored(userID: String) {
        UserDefaults.standard.removeObject(forKey: hiddenRecentsKey(userID))
        UserDefaults.standard.removeObject(forKey: welcomeVisitsKey(userID))
    }

    /// Shelves are computed from the local database synchronously, so Home is populated on the
    /// first frame (and offline); `load()` then refreshes them from the server.
    init(library: LibraryClient, database: LibraryDatabase? = nil, userID: String = "") {
        self.library = library
        self.database = database
        hiddenRecentsKey = Self.hiddenRecentsKey(userID)
        welcomeVisitsKey = Self.welcomeVisitsKey(userID)
        welcomeVisits = UserDefaults.standard.integer(forKey: welcomeVisitsKey)
        loadLocal()
    }

    /// Little play history yet: Home leads with the welcome card and genres.
    var isNewListener: Bool {
        (shelves.first { $0.kind == .recentlyPlayed }?.albums.count ?? 0) < 6
    }

    /// Rediscover, minus anything already on screen above it: the Recently Played tiles the grid
    /// draws, Heavy Rotation, and the first spotlight (directly above). Hidden under four.
    var rediscover: [AlbumSummary] {
        guard !DebugFlags.freshHome else { return [] }
        let recents = shelves.first { $0.kind == .recentlyPlayed }?.albums ?? []
        let others = shelves.lazy.filter { $0.kind != .recentlyAdded && $0.kind != .recentlyPlayed }.flatMap(\.albums)
        let shown = Set(recents.prefix(Self.recentsLayout(count: recents.count).count).map(\.id))
            .union(others.map(\.id))
            .union((spotlights.first?.albums ?? []).map(\.id))
        let albums = rediscoverPicks.filter { !shown.contains($0.id) }.prefix(16)
        return albums.count < 4 ? [] : Array(albums)
    }

    /// The welcome card: for a new listener's first visit. Only a minute or more on Home
    /// counts as a visit, so a quick open doesn't use it up and a long first session keeps it.
    var showsWelcome: Bool {
        isNewListener && (welcomeVisits < Self.welcomeVisitLimit || DebugFlags.freshHome)
    }

    /// Call after the card has been on screen for a minute; counts once per launch.
    func countWelcomeVisit() {
        // `-freshHome` shows the card without using up the account's real visit.
        guard showsWelcome, !countedWelcomeVisit, !DebugFlags.freshHome else { return }
        countedWelcomeVisit = true
        UserDefaults.standard.set(welcomeVisits + 1, forKey: welcomeVisitsKey)
    }

    func removeFromRecentlyPlayed(_ albumID: String) {
        hiddenRecents.insert(albumID)
        arrangeHistoryShelves()
        onRecentlyPlayed?(shelves.first { $0.kind == .recentlyPlayed }?.albums ?? [])
    }

    /// Playing an album again un-hides it; the next load shows it at the front.
    func albumStartedPlaying(_ albumID: String?) {
        guard let albumID, hiddenRecents.contains(albumID) else { return }
        hiddenRecents.remove(albumID)
    }

    /// Takes hidden albums out of Recently Played, then rebuilds Heavy Rotation from
    /// `mostPlayedAll` without anything Recently Played shows (removing a recent can bring one back).
    private func arrangeHistoryShelves() {
        if DebugFlags.freshHome {
            shelves.removeAll { $0.kind != .recentlyAdded }
            return
        }
        let hiddenRecents = hiddenRecents
        if let index = shelves.firstIndex(where: { $0.kind == .recentlyPlayed }) {
            shelves[index].albums.removeAll { hiddenRecents.contains($0.id) }
            if shelves[index].albums.isEmpty { shelves.remove(at: index) }
        }
        let recents = shelves.first { $0.kind == .recentlyPlayed }?.albums ?? []
        let shown = Set(recents.prefix(Self.recentsLayout(count: recents.count).count).map(\.id))
        // Not anything the listener removed from Recently Played either: Remove shouldn't just move
        // an album to the next shelf.
        let heavy = mostPlayedAll.filter { !shown.contains($0.id) && !hiddenRecents.contains($0.id) }
        shelves.removeAll { $0.kind == .mostPlayed }
        guard !heavy.isEmpty else { return }
        let after = shelves.firstIndex { $0.kind == .recentlyPlayed }.map { $0 + 1 } ?? 0
        shelves.insert(Shelf(kind: .mostPlayed, albums: heavy), at: after)
    }

    /// Recently Played's grid for how many recents there are: up to 14 in two rows (one row with
    /// three); fewer than three and the shelf is left out.
    static func recentsLayout(count: Int) -> (rows: Int, count: Int) {
        switch count {
        case 4...: (2, min(count, 14))
        case 3: (1, 3)
        default: (1, 0)
        }
    }

    /// Preview initializer with fixed content and no network.
    init(previewShelves: [Shelf]) {
        self.library = nil
        self.database = nil
        self.hiddenRecentsKey = ""
        self.welcomeVisitsKey = ""
        self.welcomeVisits = 0
        self.shelves = previewShelves
    }

    private func loadLocal() {
        guard let database else { return }
        let local: [(Shelf.Kind, [AlbumRecord])] = [
            (.recentlyPlayed, (try? database.recentlyPlayedAlbums()) ?? []),
            (.mostPlayed, (try? database.mostPlayedAlbums()) ?? []),
            (.recentlyAdded, (try? database.recentlyAddedAlbums()) ?? []),
        ]
        mostPlayedAll = local.first { $0.0 == .mostPlayed }?.1.map(\.summary) ?? []
        shelves = local.compactMap { kind, albums in
            albums.isEmpty || kind == .mostPlayed ? nil : Shelf(kind: kind, albums: albums.map(\.summary))
        }
        arrangeHistoryShelves()
        loadDiscovery()
    }

    /// Recomputes the discovery shelves, picking new random albums, genres and artist.
    func loadDiscovery() {
        guard let database, !isSigningOut() else { return }
        stats = try? database.libraryStats()
        let genres = ((try? database.topGenres(limit: 6)) ?? []).shuffled().prefix(2)
        genreShelves = genres.compactMap { genre in
            let albums = (try? database.randomAlbums(genre: genre.genre)) ?? []
            return albums.count < 4 ? nil : GenreShelf(genre: genre.genre, albums: albums.map(\.summary))
        }
        // A month untouched is long enough: play history is often only weeks old (a new server or
        // account), and a six-month rule left the shelf empty. Picks lean toward the most forgotten.
        let monthAgo = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
        rediscoverPicks = ((try? database.rediscoverAlbums(before: monthAgo)) ?? []).shuffled().map(\.summary)
        spotlights = ((try? database.spotlightArtists(limit: 3)) ?? []).map {
            Spotlight(artistID: $0.artist.id, name: $0.artist.name, albums: $0.albums.map(\.summary))
        }
    }

    /// After a library sync: fills discovery if it was empty (first launch) without reshuffling
    /// what's already on screen, and reloads history shelves against the updated library.
    func librarySynced() async {
        if (stats?.albums ?? 0) == 0 { loadDiscovery() }
        await load()
    }

    func load() async {
        guard let library, !isSigningOut() else { return }
        isLoading = shelves.isEmpty
        defer { isLoading = false }
        // Fetch shelves in parallel; one failing shelf shouldn't blank the screen.
        async let played = await Result { try await library.recentlyPlayed() }
        async let most = await Result { try await library.mostPlayed() }
        async let added = await Result { try await library.recentlyAdded() }
        let results: [(Shelf.Kind, Result<[AlbumSummary], any Error>)] = [
            (.recentlyPlayed, await played),
            (.mostPlayed, await most),
            (.recentlyAdded, await added),
        ]
        guard !isSigningOut() else { return }
        // Server results win; a shelf that failed keeps its local version.
        let previous = Dictionary(uniqueKeysWithValues: shelves.map { ($0.kind, $0) })
        // Play history can name albums outside the synced music library (other libraries, removed
        // albums); keep only ones here. Before the first sync there's nothing to check against.
        let serverIDs = results.flatMap { (try? $0.1.get())?.map(\.id) ?? [] }
        let synced = (try? database?.isEmpty()) == false ? try? database?.albumIDs(in: serverIDs) : nil
        shelves = results.compactMap { kind, result in
            if var albums = try? result.get() {
                if let synced { albums.removeAll { !synced.contains($0.id) } }
                // Heavy Rotation is rebuilt from the full list below; a failed fetch keeps the last one.
                if kind == .mostPlayed {
                    mostPlayedAll = albums
                    return nil
                }
                return albums.isEmpty ? nil : Shelf(kind: kind, albums: albums)
            }
            return kind == .mostPlayed ? nil : previous[kind]
        }
        arrangeHistoryShelves()
        if let recent = shelves.first(where: { $0.kind == .recentlyPlayed }) { onRecentlyPlayed?(recent.albums) }
        let allFailed = results.allSatisfy { (try? $0.1.get()) == nil }
        errorMessage = if !shelves.isEmpty {
            nil
        } else if allFailed {
            "Couldn't reach your server. Your downloads are in the Downloaded tab."
        } else {
            "Your music library is empty."
        }
    }
}

extension Result where Failure == any Error {
    init(catching body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
