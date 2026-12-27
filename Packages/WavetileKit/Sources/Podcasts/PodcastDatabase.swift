import Foundation
import GRDB

/// Podcast subscriptions, episodes, listening progress, Up Next and downloads, in a database of
/// their own (one per Jellyfin user), so a music resync or a corrupt library cache never touches them.
///
/// Unlike the music library this is the source of truth for listening state (Jellyfin only
/// holds a mirror; see `PodcastSync`), so it's protected but included in device backups.
public final class PodcastDatabase: Sendable {
    public let pool: DatabasePool
    /// A throwaway database (previews, tests, or the fallback when the real one can't open).
    /// Downloads are switched off while it stands in, so no file is saved or deleted against it.
    public let isTemporary: Bool

    public static func open(serverID: String, userID: String) throws -> PodcastDatabase {
        let url = try directory().appending(path: "\(safe(serverID))-\(safe(userID)).sqlite")
        return try PodcastDatabase(path: url.path(percentEncoded: false))
    }

    public static func temporary() throws -> PodcastDatabase {
        let url = FileManager.default.temporaryDirectory.appending(path: "podcasts-\(UUID().uuidString).sqlite")
        return try PodcastDatabase(path: url.path(percentEncoded: false), isTemporary: true)
    }

    /// Removes the database for a session (sign out, or "Remove All Podcast Data").
    public static func delete(serverID: String, userID: String) {
        guard let directory = try? directory() else { return }
        let base = "\(safe(serverID))-\(safe(userID)).sqlite"
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(at: directory.appending(path: base + suffix))
        }
    }

    /// Deletes a stand-in database's files (sign out); does nothing for the real one.
    public func deleteStandInFiles() {
        guard isTemporary else { return }
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: pool.path + suffix)
        }
    }

    public init(path: String, isTemporary: Bool = false) throws {
        self.isTemporary = isTemporary
        var config = Configuration()
        config.foreignKeysEnabled = true
        pool = try DatabasePool(path: path, configuration: config)
        try Self.migrator.migrate(pool)
    }

    private static func directory() throws -> URL {
        let directory = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Podcasts", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        return directory
    }

    private static func safe(_ id: String) -> String {
        id.filter { $0.isLetter || $0.isNumber || $0 == "-" }
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        // No erase-on-change here: this database holds user data that can't be re-synced.
        migrator.registerMigration("v1") { db in
            try db.create(table: "show") { t in
                t.primaryKey("id", .text)
                t.column("feedURL", .text).notNull()
                t.column("title", .text).notNull()
                t.column("author", .text).notNull()
                t.column("summary", .text).notNull()
                t.column("artworkURL", .text)
                t.column("websiteURL", .text)
                t.column("isSerial", .boolean).notNull()
                t.column("followedAt", .datetime).indexed()
                t.column("lastRefreshed", .datetime)
                t.column("lastOpened", .datetime)
                t.column("etag", .text)
                t.column("lastModified", .text)
                t.column("playbackRate", .double)
                t.column("autoDownload", .boolean).notNull().defaults(to: false)
                t.column("oldestFirst", .boolean)
                t.column("hidePlayed", .boolean).notNull().defaults(to: false)
            }
            try db.create(table: "episode") { t in
                t.primaryKey("id", .text)
                t.column("showID", .text).notNull().indexed().references("show", onDelete: .cascade)
                t.column("guid", .text).notNull()
                t.column("title", .text).notNull()
                t.column("summary", .text).notNull()
                t.column("notesHTML", .text).notNull()
                t.column("publishedAt", .datetime).indexed()
                t.column("duration", .double)
                t.column("audioURL", .text).notNull()
                t.column("mimeType", .text)
                t.column("byteLength", .integer)
                t.column("artworkURL", .text)
                t.column("season", .integer)
                t.column("number", .integer)
                t.column("episodeType", .text)
                t.column("chaptersURL", .text)
                t.column("position", .double).notNull().defaults(to: 0)
                t.column("playedAt", .datetime)
                t.column("lastPlayedAt", .datetime)
                t.column("savedAt", .datetime)
                t.column("firstSeenAt", .datetime).notNull()
                t.column("generation", .integer).notNull().defaults(to: 0)
            }
            try db.create(table: "upNext") { t in
                t.primaryKey("episodeID", .text).references("episode", onDelete: .cascade)
                t.column("sortOrder", .double).notNull()
            }
            try db.create(table: "episodeDownload") { t in
                t.primaryKey("episodeID", .text).references("episode", onDelete: .cascade)
                t.column("state", .text).notNull().indexed()
                t.column("fileName", .text)
                t.column("bytes", .integer).notNull().defaults(to: 0)
                t.column("progress", .double).notNull().defaults(to: 0)
                t.column("error", .text)
                t.column("requestedAt", .datetime).notNull()
                t.column("isAutomatic", .boolean).notNull().defaults(to: false)
            }
        }
        // Up Next's "newest episode per show" lookup scanned every episode of the show for every
        // episode row; with this index it's a single seek (launch hung for seconds on big feeds).
        migrator.registerMigration("v2-episode-show-published") { db in
            try db.create(index: "episode_on_showID_publishedAt", on: "episode", columns: ["showID", "publishedAt"])
        }
        migrator.registerMigration("v3-transcripts-people") { db in
            try db.alter(table: "episode") { t in
                t.add(column: "transcriptURL", .text)
                t.add(column: "transcriptType", .text)
                t.add(column: "people", .jsonText).notNull().defaults(to: "[]")
            }
            try db.alter(table: "show") { t in
                t.add(column: "people", .jsonText).notNull().defaults(to: "[]")
            }
            // Unchanged feeds answer 304 and are never re-read; drop the validators so the next
            // refresh fills the new fields in.
            try db.execute(sql: "UPDATE show SET etag = NULL, lastModified = NULL")
        }
        migrator.registerMigration("v4-listening-indexes") { db in
            // Continue Listening, History and Saved re-run on every progress save while playing.
            try db.create(index: "episode_lastPlayedAt", on: "episode", columns: ["lastPlayedAt"], condition: Column("lastPlayedAt") != nil)
            try db.create(index: "episode_savedAt", on: "episode", columns: ["savedAt"], condition: Column("savedAt") != nil)
        }
        migrator.registerMigration("v5-feed-body-hash") { db in
            try db.alter(table: "show") { t in t.add(column: "bodyHash", .text) }
        }
        // Recommended for You: Apple genres of the shows the user's taste is read from (looked up
        // once, a few per run), the cached picks, and the picks the user waved away.
        migrator.registerMigration("v6-recommendations") { db in
            try db.create(table: "showGenre") { t in
                t.primaryKey("showID", .text).references("show", onDelete: .cascade)
                t.column("genreIDs", .text).notNull()
                t.column("resolvedAt", .datetime).notNull()
            }
            try db.create(table: "recommendation") { t in
                t.primaryKey("directoryID", .integer)
                t.column("sortOrder", .integer).notNull()
                t.column("title", .text).notNull()
                t.column("author", .text).notNull()
                t.column("artworkURL", .text)
                t.column("feedURL", .text).notNull()
                t.column("genre", .text)
                t.column("reason", .text).notNull()
                t.column("signature", .text).notNull()
                t.column("fetchedAt", .datetime).notNull()
            }
            try db.create(table: "dismissedShow") { t in
                t.primaryKey("showID", .text)
                t.column("dismissedAt", .datetime).notNull()
            }
        }
        // Titles from doubly escaped feeds were stored as "&amp;": decode them now, and drop the
        // validators so the next refresh re-reads every feed with the fixed parser.
        migrator.registerMigration("v7-decode-title-entities") { db in
            for table in ["show", "episode"] {
                let columns = table == "show" ? ["title", "author"] : ["title"]
                for column in columns {
                    let rows = try Row.fetchAll(db, sql: "SELECT id, \(column) AS text FROM \(table) WHERE \(column) LIKE '%&%;%'")
                    for row in rows {
                        let text: String = row["text"]
                        try db.execute(sql: "UPDATE \(table) SET \(column) = ? WHERE id = ?", arguments: [ShowNotes.decodeEntities(text), row["id"] as String])
                    }
                }
            }
            try db.execute(sql: "UPDATE show SET etag = NULL, lastModified = NULL, bodyHash = NULL")
        }
        return migrator
    }
}

extension EpisodeRecord {
    static let show = belongsTo(ShowRecord.self)
    static let download = hasOne(EpisodeDownloadRecord.self, using: ForeignKey(["episodeID"]))
}

extension ShowRecord {
    static let episodes = hasMany(EpisodeRecord.self)
}

extension ShowSummary {
    public init(row: Row) throws {
        show = try ShowRecord(row: row)
        newCount = row["newCount"] ?? 0
        latestAt = row["latestAt"]
    }
}

// MARK: - Reads

public extension PodcastDatabase {
    /// Every episode column but the show notes, which lists never draw and can be 100 KB each.
    static let listColumnNames = [
        "id", "showID", "guid", "title", "summary", "publishedAt", "duration", "audioURL", "mimeType",
        "byteLength", "artworkURL", "season", "number", "episodeType", "chaptersURL", "transcriptURL",
        "transcriptType", "people", "position", "playedAt", "lastPlayedAt", "savedAt", "firstSeenAt", "generation",
    ]
    private static var listColumns: [any SQLSelectable] {
        // A typed expression, not an SQL literal: GRDB must know the column count to join shows.
        listColumnNames.map { Column($0) } + ["".sqlExpression.forKey("notesHTML")]
    }

    /// Episodes joined with their show and download. Lists leave out the show notes; pass
    /// `notes: true` for a single episode's page.
    private static func items(_ request: QueryInterfaceRequest<EpisodeRecord>, notes: Bool = false) -> QueryInterfaceRequest<EpisodeItem> {
        (notes ? request : request.select(listColumns))
            .including(required: EpisodeRecord.show)
            .including(optional: EpisodeRecord.download)
            .asRequest(of: EpisodeItem.self)
    }

    /// Followed shows, most recently updated first, with their new-episode counts.
    func followedShows() -> ValueObservation<ValueReducers.Fetch<[ShowSummary]>> {
        ValueObservation.tracking { db in
            try ShowSummary.fetchAll(db, sql: """
                SELECT show.*,
                  (SELECT COUNT(*) FROM episode e
                     WHERE e.showID = show.id AND e.playedAt IS NULL AND e.position = 0
                       AND e.firstSeenAt > COALESCE(show.lastOpened, show.followedAt)) AS newCount,
                  (SELECT MAX(e.publishedAt) FROM episode e WHERE e.showID = show.id) AS latestAt
                FROM show
                WHERE show.followedAt IS NOT NULL
                ORDER BY latestAt DESC
                """)
        }
    }

    /// The Podcasts tab's Your Top Shows: followed shows with the most episodes actually listened to,
    /// then the most recently listened to. A listen is a `lastPlayedAt` (set by playback here and by
    /// listens synced from other devices) on an episode that is still in progress or finished: Mark
    /// Played and Mark All as Played set only `playedAt`, so clearing a backlog doesn't count, and a
    /// start under 5 s that was reset to 0 doesn't either. Shows never listened to are left out.
    ///
    /// `latestAt` is left nil: the playing episode's `lastPlayedAt` changes every few seconds, and a
    /// result that only differs in it would redraw the shelf on every progress save.
    func topShows(limit: Int = 15) -> ValueObservation<ValueReducers.Fetch<[ShowSummary]>> {
        ValueObservation.tracking { db in
            try ShowSummary.fetchAll(db, sql: """
                SELECT show.*,
                  (SELECT COUNT(*) FROM episode e
                     WHERE e.showID = show.id AND e.playedAt IS NULL AND e.position = 0
                       AND e.firstSeenAt > COALESCE(show.lastOpened, show.followedAt)) AS newCount,
                  NULL AS latestAt
                FROM show
                JOIN (SELECT showID, COUNT(*) AS plays, MAX(lastPlayedAt) AS lastListen
                        FROM episode
                       WHERE lastPlayedAt IS NOT NULL AND (position > 0 OR playedAt IS NOT NULL)
                       GROUP BY showID) AS listened ON listened.showID = show.id
                WHERE show.followedAt IS NOT NULL
                ORDER BY listened.plays DESC, listened.lastListen DESC
                LIMIT ?
                """, arguments: [limit])
        }
    }

    func show(id: String) -> ValueObservation<ValueReducers.Fetch<ShowRecord?>> {
        ValueObservation.tracking { db in try ShowRecord.fetchOne(db, key: id) }
    }

    func showNow(id: String) throws -> ShowRecord? {
        try pool.read { db in try ShowRecord.fetchOne(db, key: id) }
    }

    func followedShowsNow() throws -> [ShowRecord] {
        try pool.read { db in try ShowRecord.filter(Column("followedAt") != nil).fetchAll(db) }
    }

    /// One show's episodes in its display order.
    func episodes(showID: String, oldestFirst: Bool, hidePlayed: Bool) -> ValueObservation<ValueReducers.Fetch<[EpisodeItem]>> {
        ValueObservation.tracking { db in
            var request = EpisodeRecord.filter(Column("showID") == showID)
            if hidePlayed { request = request.filter(Column("playedAt") == nil) }
            let order = oldestFirst ? Column("publishedAt").ascNullsLast : Column("publishedAt").desc
            return try Self.items(request.order(order)).fetchAll(db)
        }
    }

    func episode(id: String) -> ValueObservation<ValueReducers.Fetch<EpisodeItem?>> {
        ValueObservation.tracking { db in try Self.items(EpisodeRecord.filter(key: id), notes: true).fetchOne(db) }
    }

    func episodeNow(id: String) throws -> EpisodeItem? {
        try pool.read { db in try Self.items(EpisodeRecord.filter(key: id), notes: true).fetchOne(db) }
    }

    func episodesNow(ids: [String]) throws -> [EpisodeItem] {
        let byID = try pool.read { db in
            try Self.items(EpisodeRecord.filter(keys: ids)).fetchAll(db)
        }
        .reduce(into: [String: EpisodeItem]()) { $0[$1.id] = $1 }
        return ids.compactMap { byID[$0] }
    }

    /// Newest unplayed episodes across followed shows.
    func latestEpisodes(limit: Int = 50) -> ValueObservation<ValueReducers.Fetch<[EpisodeItem]>> {
        ValueObservation.tracking { db in try Self.latestItems(db, limit: limit) }
    }

    /// Unstarted Latest episodes published before `date`, newest first: what follows an episode
    /// played from the Latest list.
    func latestEpisodesNow(before date: Date, limit: Int) throws -> [EpisodeItem] {
        try pool.read { db in
            try Self.items(Self.latestRequest()
                .filter(Column("publishedAt") < date && Column("position") == 0)
                .limit(limit)).fetchAll(db)
        }
    }

    private static func latestItems(_ db: Database, limit: Int) throws -> [EpisodeItem] {
        try items(latestRequest().limit(limit)).fetchAll(db)
    }

    private static func latestRequest() -> QueryInterfaceRequest<EpisodeRecord> {
        let followed = ShowRecord.filter(Column("followedAt") != nil).select(Column("id"))
        return EpisodeRecord
            .filter(followed.contains(Column("showID")))
            .filter(Column("playedAt") == nil)
            .order(Column("publishedAt").desc)
    }

    /// Home's Continue Listening: episodes started but not finished, most recent first.
    func continueListening(limit: Int = 12) -> ValueObservation<ValueReducers.Fetch<[EpisodeItem]>> {
        ValueObservation.tracking { db in
            try Self.items(
                EpisodeRecord
                    .filter(Column("position") > 0 && Column("playedAt") == nil)
                    .order(Column("lastPlayedAt").desc)
                    .limit(limit)
            ).fetchAll(db)
        }
    }

    /// Home's Latest Podcast Episodes, like Apple Podcasts: the user's queue, then the newest
    /// unplayed episode of each followed show. Episodes in progress are left out (they're in
    /// Continue Listening).
    func upNextShelf(limit: Int = 20) -> ValueObservation<ValueReducers.Fetch<[EpisodeItem]>> {
        ValueObservation.tracking { db in try Self.upNextShelfItems(db, limit: limit) }
    }

    /// Up Next right now, synchronously, so Home can draw it on the first frame with its other
    /// shelves; `upNextShelf()` keeps it current after that.
    func upNextShelfNow(limit: Int = 20) throws -> [EpisodeItem] {
        try pool.read { db in try Self.upNextShelfItems(db, limit: limit) }
    }

    private static func upNextShelfItems(_ db: Database, limit: Int) throws -> [EpisodeItem] {
        let queued = try Self.queueItems(db)
        let newest = try Self.items(EpisodeRecord.filter(sql: """
            episode.id IN (
              SELECT e.id FROM episode e JOIN show s ON s.id = e.showID
              WHERE s.followedAt IS NOT NULL AND e.playedAt IS NULL AND e.position = 0
                AND e.publishedAt = (SELECT MAX(publishedAt) FROM episode x WHERE x.showID = e.showID)
            )
            """)).order(Column("publishedAt").desc).limit(limit).fetchAll(db)
        var seen = Set<String>()
        return (queued + newest)
            .filter { !$0.episode.isInProgress && seen.insert($0.id).inserted }
            .prefix(limit)
            .map(\.self)
    }

    /// The manual Up Next queue, in order.
    func queue() -> ValueObservation<ValueReducers.Fetch<[EpisodeItem]>> {
        ValueObservation.tracking { db in try Self.queueItems(db) }
    }

    func queueNow() throws -> [EpisodeItem] {
        try pool.read { db in try Self.queueItems(db) }
    }

    private static func queueItems(_ db: Database) throws -> [EpisodeItem] {
        let ids = try String.fetchAll(db, sql: "SELECT episodeID FROM upNext ORDER BY sortOrder")
        let byID = try items(EpisodeRecord.filter(keys: ids)).fetchAll(db).reduce(into: [String: EpisodeItem]()) { $0[$1.id] = $1 }
        return ids.compactMap { byID[$0] }
    }

    func saved() -> ValueObservation<ValueReducers.Fetch<[EpisodeItem]>> {
        ValueObservation.tracking { db in
            try Self.items(EpisodeRecord.filter(Column("savedAt") != nil).order(Column("savedAt").desc)).fetchAll(db)
        }
    }

    func history(limit: Int = 200) -> ValueObservation<ValueReducers.Fetch<[EpisodeItem]>> {
        ValueObservation.tracking { db in
            try Self.items(
                EpisodeRecord.filter(Column("lastPlayedAt") != nil).order(Column("lastPlayedAt").desc).limit(limit)
            ).fetchAll(db)
        }
    }

    /// Downloaded and downloading episodes, newest request first.
    func downloads() -> ValueObservation<ValueReducers.Fetch<[EpisodeItem]>> {
        ValueObservation.tracking { db in
            try EpisodeRecord
                .including(required: EpisodeRecord.show)
                .including(required: EpisodeRecord.download)
                .asRequest(of: EpisodeItem.self)
                .fetchAll(db)
                .sorted { ($0.download?.requestedAt ?? .distantPast) > ($1.download?.requestedAt ?? .distantPast) }
        }
    }

    /// Download state per episode, for badges in any list.
    func downloadStates() -> ValueObservation<ValueReducers.Fetch<[String: EpisodeDownloadRecord]>> {
        ValueObservation.tracking { db in
            try EpisodeDownloadRecord.fetchAll(db).reduce(into: [:]) { $0[$1.episodeID] = $1 }
        }
    }

    func totalDownloadedBytes() -> ValueObservation<ValueReducers.Fetch<Int64>> {
        ValueObservation.tracking { db in
            try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(bytes), 0) FROM episodeDownload WHERE state = 'done'") ?? 0
        }
    }

    struct SearchResults: Sendable, Equatable {
        public var shows: [ShowRecord] = []
        public var episodes: [EpisodeItem] = []
        public var isEmpty: Bool { shows.isEmpty && episodes.isEmpty }
        public init() {}
    }

    /// Followed shows and their episodes whose titles (or show author) match.
    func search(_ text: String) throws -> SearchResults {
        try pool.read { db in try Self.search(text, in: db) }
    }

    /// The same search, read off the caller's actor (search-as-you-type).
    func search(_ text: String) async throws -> SearchResults {
        try await pool.read { db in try Self.search(text, in: db) }
    }

    private static func search(_ text: String, in db: Database) throws -> SearchResults {
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return SearchResults() }
        let pattern = "%\(term.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "_", with: ""))%"
        do {
            var results = SearchResults()
            results.shows = try ShowRecord
                .filter(Column("followedAt") != nil)
                .filter(Column("title").like(pattern) || Column("author").like(pattern))
                .order(Column("title"))
                .limit(20)
                .fetchAll(db)
            let followed = ShowRecord.filter(Column("followedAt") != nil).select(Column("id"))
            results.episodes = try Self.items(
                EpisodeRecord
                    .filter(followed.contains(Column("showID")))
                    .filter(Column("title").like(pattern))
                    .order(Column("publishedAt").desc)
                    .limit(30)
            ).fetchAll(db)
            return results
        }
    }

    func downloadedFileName(episodeID: String) -> String? {
        try? pool.read { db in
            try String.fetchOne(db, sql: "SELECT fileName FROM episodeDownload WHERE episodeID = ? AND state = 'done'", arguments: [episodeID])
        }
    }

    func pendingDownloads() throws -> [EpisodeItem] {
        try pool.read { db in
            try EpisodeRecord
                .including(required: EpisodeRecord.show)
                .including(required: EpisodeRecord.download.filter(["queued", "downloading"].contains(Column("state"))))
                .asRequest(of: EpisodeItem.self)
                .fetchAll(db)
        }
    }

    /// One episode's listening state, without the rest of the row (show notes can be 100 KB).
    struct ListeningState: Codable, Sendable, FetchableRecord {
        public var id: String
        public var position: Double
        public var playedAt: Date?
        public var lastPlayedAt: Date?
    }

    /// Positions and played dates for every episode with listening state (sync). Async so the
    /// read runs off the caller's actor.
    func listeningState() async throws -> [ListeningState] {
        try await pool.read { db in
            try ListeningState.fetchAll(db, EpisodeRecord
                .select(Column("id"), Column("position"), Column("playedAt"), Column("lastPlayedAt"))
                .filter(Column("position") > 0 || Column("playedAt") != nil))
        }
    }
}

// MARK: - Writes

public extension PodcastDatabase {
    struct UpsertResult: Sendable {
        public var show: ShowRecord
        /// Episodes that weren't in the database before this fetch.
        public var newEpisodeIDs: [String]
    }

    /// Stores a fetched feed. Listening state on existing episodes is kept; episodes that left
    /// the feed are removed unless the user has a reason to keep them (progress, saved, queued
    /// or downloaded).
    func upsert(feed: ParsedFeed, feedURL: URL, validators: FeedValidators?, follow: Bool) async throws -> UpsertResult {
        let showID = PodcastID.show(feedURL: feedURL)
        return try await pool.write { db in
            let now = Date()
            let stored = try ShowRecord.fetchOne(db, key: showID)
            var show = stored ?? ShowRecord(
                id: showID, feedURL: feedURL, title: feed.title, author: feed.author, summary: feed.summary,
                artworkURL: feed.artworkURL, websiteURL: feed.websiteURL, isSerial: feed.isSerial
            )
            // A feed that broke partway may not have reached its title yet: keep what a good fetch stored.
            if stored == nil || feed.isComplete {
                show.title = feed.title
                show.author = feed.author
                show.summary = feed.summary
                show.artworkURL = feed.artworkURL ?? show.artworkURL
                show.websiteURL = feed.websiteURL
                show.isSerial = feed.isSerial
                show.people = feed.people
            }
            show.lastRefreshed = now
            // No validators for a broken feed, so the next refresh fetches and parses it again.
            if let validators, feed.isComplete {
                show.etag = validators.etag
                show.lastModified = validators.lastModified
                show.bodyHash = validators.bodyHash
            }
            if follow, show.followedAt == nil { show.followedAt = now }
            try show.save(db)

            let generation = (try Int.fetchOne(db, sql: "SELECT MAX(generation) FROM episode WHERE showID = ?", arguments: [showID]) ?? 0) + 1
            var newIDs: [String] = []
            var seen: Set<String> = []
            for parsed in feed.episodes {
                let id = PodcastID.episode(feedURL: feedURL, guid: parsed.guid)
                seen.insert(id)
                if var existing = try EpisodeRecord.fetchOne(db, key: id) {
                    // Only changed columns are written; an unchanged episode costs no write at all.
                    let original = existing
                    existing.title = parsed.title
                    existing.summary = parsed.summary
                    existing.notesHTML = parsed.notesHTML
                    existing.publishedAt = parsed.publishedAt
                    existing.duration = parsed.duration ?? existing.duration
                    existing.audioURL = parsed.audioURL
                    existing.mimeType = parsed.mimeType
                    existing.byteLength = parsed.byteLength
                    existing.artworkURL = parsed.artworkURL
                    existing.season = parsed.season
                    existing.number = parsed.number
                    existing.episodeType = parsed.episodeType
                    existing.chaptersURL = parsed.chaptersURL
                    existing.transcriptURL = parsed.transcriptURL
                    existing.transcriptType = parsed.transcriptType
                    existing.people = parsed.people
                    try existing.updateChanges(db, from: original)
                } else {
                    newIDs.append(id)
                    var episode = EpisodeRecord(
                        id: id, showID: showID, guid: parsed.guid, title: parsed.title, summary: parsed.summary,
                        notesHTML: parsed.notesHTML, publishedAt: parsed.publishedAt, duration: parsed.duration,
                        audioURL: parsed.audioURL, mimeType: parsed.mimeType, byteLength: parsed.byteLength,
                        artworkURL: parsed.artworkURL, season: parsed.season, number: parsed.number,
                        episodeType: parsed.episodeType, chaptersURL: parsed.chaptersURL,
                        firstSeenAt: now, generation: generation
                    )
                    episode.transcriptURL = parsed.transcriptURL
                    episode.transcriptType = parsed.transcriptType
                    episode.people = parsed.people
                    try episode.insert(db)
                }
            }
            // Episodes that left the feed: everything this fetch didn't see. A fetch that saw none is
            // more likely a publisher glitch than every episode being withdrawn, and one that stopped
            // partway (an unescaped `&` in an old episode ends the parse there) never saw the rest,
            // so neither prunes anything.
            guard !seen.isEmpty, feed.isComplete else { return UpsertResult(show: show, newEpisodeIDs: newIDs) }
            try db.execute(sql: "CREATE TEMP TABLE IF NOT EXISTS seenEpisode (id TEXT PRIMARY KEY)")
            try db.execute(sql: "DELETE FROM seenEpisode")
            let insert = try db.makeStatement(sql: "INSERT OR IGNORE INTO seenEpisode (id) VALUES (?)")
            for id in seen { try insert.execute(arguments: [id]) }
            try db.execute(sql: """
                DELETE FROM episode
                WHERE showID = ? AND id NOT IN (SELECT id FROM seenEpisode)
                  AND position = 0 AND savedAt IS NULL
                  AND id NOT IN (SELECT episodeID FROM upNext)
                  AND id NOT IN (SELECT episodeID FROM episodeDownload)
                """, arguments: [showID])
            try db.execute(sql: "DELETE FROM seenEpisode")
            return UpsertResult(show: show, newEpisodeIDs: newIDs)
        }
    }

    /// Records a 304 Not Modified refresh.
    func touch(showID: String) async throws {
        try await pool.write { db in
            try db.execute(sql: "UPDATE show SET lastRefreshed = ? WHERE id = ?", arguments: [Date(), showID])
        }
    }

    func setFollowed(showID: String, _ followed: Bool) async throws {
        try await pool.write { db in
            try db.execute(sql: "UPDATE show SET followedAt = ? WHERE id = ?", arguments: [followed ? Date() : nil, showID])
            if !followed {
                try db.execute(sql: "UPDATE show SET autoDownload = 0 WHERE id = ?", arguments: [showID])
                try db.execute(sql: "DELETE FROM upNext WHERE episodeID IN (SELECT id FROM episode WHERE showID = ?)", arguments: [showID])
            }
        }
    }

    func updateShow(id: String, _ change: @escaping @Sendable (inout ShowRecord) -> Void) async throws {
        try await pool.write { db in
            guard var show = try ShowRecord.fetchOne(db, key: id) else { return }
            change(&show)
            try show.update(db)
        }
    }

    func markOpened(showID: String) async throws {
        try await updateShow(id: showID) { $0.lastOpened = Date() }
    }

    /// Saves a resume point. Within 30 s of the end counts as finished: the episode is marked
    /// played, its position reset, and it leaves Up Next. Returns true when it just finished.
    @discardableResult
    func savePosition(episodeID: String, position: Double, duration: Double) async throws -> Bool {
        try await pool.write { db in
            guard var episode = try EpisodeRecord.fetchOne(db, key: episodeID) else { return false }
            // Writes only the columns that changed, not the whole row (show notes included).
            let original = episode
            let length = duration > 0 ? duration : (episode.duration ?? 0)
            if length > 0, episode.duration == nil || abs((episode.duration ?? 0) - length) > 5 { episode.duration = length }
            let finished = length > 0 && position >= length - 30
            episode.lastPlayedAt = Date()
            if finished {
                let wasPlayed = episode.isPlayed
                episode.playedAt = episode.playedAt ?? Date()
                episode.position = 0
                try episode.updateChanges(db, from: original)
                try UpNextRecord.deleteOne(db, key: episodeID)
                return !wasPlayed
            }
            // A few seconds in isn't a listen worth resuming.
            episode.position = position < 5 ? 0 : position
            if position >= 5 { episode.playedAt = nil }
            try episode.updateChanges(db, from: original)
            return false
        }
    }

    func setPlayed(episodeIDs: [String], _ played: Bool) async throws {
        try await pool.write { db in
            for id in episodeIDs {
                guard var episode = try EpisodeRecord.fetchOne(db, key: id) else { continue }
                episode.playedAt = played ? (episode.playedAt ?? Date()) : nil
                episode.position = 0
                try episode.update(db)
                if played { try UpNextRecord.deleteOne(db, key: id) }
            }
        }
    }

    func markAllPlayed(showID: String) async throws {
        try await pool.write { db in
            try db.execute(sql: "UPDATE episode SET playedAt = COALESCE(playedAt, ?), position = 0 WHERE showID = ?", arguments: [Date(), showID])
            try db.execute(sql: "DELETE FROM upNext WHERE episodeID IN (SELECT id FROM episode WHERE showID = ?)", arguments: [showID])
        }
    }

    /// A stopped episode within this many seconds of the end counts as finished once left alone
    /// for `nearlyFinishedIdle`.
    static let nearlyFinishedRemaining: Double = 60
    static let nearlyFinishedIdle: TimeInterval = 3600
    /// Any started episode left alone this long counts as finished.
    static let abandonedIdle: TimeInterval = 4 * 24 * 3600

    /// Marks played the episodes the user stopped and didn't come back to: within a minute of
    /// the end and untouched for an hour, or untouched for 4 days. Saved and Up Next episodes and
    /// `exceptID` (the one loaded in the player) are left alone. Run it only after listening state
    /// from other devices is in (a sync), or a listen elsewhere looks like an abandoned one. The
    /// played date is the last listen, so a later listen on another device reopens the episode
    /// (`applyRemote`). Returns the IDs it marked.
    func finishAbandoned(except exceptID: String?, now: Date = Date()) async throws -> [String] {
        try await pool.write { db in
            let ids = try String.fetchAll(db, sql: """
                SELECT id FROM episode
                WHERE position > 0 AND playedAt IS NULL AND savedAt IS NULL AND lastPlayedAt IS NOT NULL AND id != ?
                  AND id NOT IN (SELECT episodeID FROM upNext)
                  AND (lastPlayedAt < ? OR (duration > 0 AND duration - position <= ? AND lastPlayedAt < ?))
                """, arguments: [exceptID ?? "", now.addingTimeInterval(-Self.abandonedIdle),
                                 Self.nearlyFinishedRemaining, now.addingTimeInterval(-Self.nearlyFinishedIdle)])
            for id in ids {
                try db.execute(sql: "UPDATE episode SET playedAt = lastPlayedAt, position = 0 WHERE id = ?", arguments: [id])
            }
            return ids
        }
    }

    func setSaved(episodeID: String, _ saved: Bool) async throws {
        try await pool.write { db in
            try db.execute(sql: "UPDATE episode SET savedAt = ? WHERE id = ?", arguments: [saved ? Date() : nil, episodeID])
        }
    }

    // MARK: Up Next

    /// Adds to the front (Play Next) or back (Play Last) of Up Next, moving it if already queued.
    func enqueue(episodeID: String, atFront: Bool) async throws {
        try await pool.write { db in
            let bound = try Double.fetchOne(db, sql: atFront ? "SELECT MIN(sortOrder) FROM upNext" : "SELECT MAX(sortOrder) FROM upNext") ?? 0
            try UpNextRecord(episodeID: episodeID, sortOrder: atFront ? bound - 1 : bound + 1).save(db)
        }
    }

    func dequeue(episodeID: String) async throws {
        try await pool.write { db in _ = try UpNextRecord.deleteOne(db, key: episodeID) }
    }

    /// Rewrites the queue order (after a drag to reorder).
    func setQueue(_ episodeIDs: [String]) async throws {
        try await pool.write { db in
            try UpNextRecord.deleteAll(db)
            for (index, id) in episodeIDs.enumerated() {
                try UpNextRecord(episodeID: id, sortOrder: Double(index)).insert(db)
            }
        }
    }

    // MARK: Downloads

    /// Records a download request; returns false when it's already downloaded or underway.
    func requestDownload(episodeID: String, automatic: Bool) async throws -> Bool {
        try await pool.write { db in
            if let existing = try EpisodeDownloadRecord.fetchOne(db, key: episodeID), existing.state != .failed { return false }
            try EpisodeDownloadRecord(episodeID: episodeID, state: .queued, isAutomatic: automatic).save(db)
            return true
        }
    }

    /// Returns false when the download is no longer wanted (its row was removed meanwhile).
    @discardableResult
    func updateDownload(episodeID: String, _ change: @escaping @Sendable (inout EpisodeDownloadRecord) -> Void) async throws -> Bool {
        try await pool.write { db in
            guard var record = try EpisodeDownloadRecord.fetchOne(db, key: episodeID) else { return false }
            change(&record)
            try record.update(db)
            return true
        }
    }

    /// Finished downloads with their file names, to check the files are still on disk.
    func finishedDownloads() throws -> [EpisodeDownloadRecord] {
        try pool.read { try EpisodeDownloadRecord.filter(Column("state") == "done").fetchAll($0) }
    }

    /// Puts finished downloads whose file went missing back in the queue.
    func requeueDownloads(episodeIDs: [String]) async throws {
        try await pool.write { db in
            for id in episodeIDs {
                try db.execute(sql: """
                    UPDATE episodeDownload SET state = 'queued', fileName = NULL, bytes = 0, progress = 0, error = NULL
                    WHERE episodeID = ? AND state = 'done'
                    """, arguments: [id])
            }
        }
    }

    /// Forgets a download; returns its file name so the caller can delete it.
    func removeDownload(episodeID: String) async throws -> String? {
        try await pool.write { db in
            let record = try EpisodeDownloadRecord.fetchOne(db, key: episodeID)
            try EpisodeDownloadRecord.deleteOne(db, key: episodeID)
            return record?.fileName
        }
    }

    func removeAllDownloads() async throws -> [String] {
        try await pool.write { db in
            let names = try String.fetchAll(db, sql: "SELECT fileName FROM episodeDownload WHERE fileName IS NOT NULL")
            try EpisodeDownloadRecord.deleteAll(db)
            return names
        }
    }

    /// Downloads for played episodes (auto-delete), finished or still running, excluding ones
    /// the user saved.
    func playedDownloads() throws -> [String] {
        try pool.read { db in
            try String.fetchAll(db, sql: """
                SELECT d.episodeID FROM episodeDownload d JOIN episode e ON e.id = d.episodeID
                WHERE e.playedAt IS NOT NULL AND e.savedAt IS NULL
                """)
        }
    }

    /// Newest unplayed episodes per auto-download show that aren't downloaded yet.
    func autoDownloadCandidates(perShow count: Int) throws -> [String] {
        guard count > 0 else { return [] }
        return try pool.read { db in
            try String.fetchAll(db, sql: """
                SELECT id FROM (
                  SELECT e.id, e.playedAt, ROW_NUMBER() OVER (PARTITION BY e.showID ORDER BY e.publishedAt DESC) AS rank
                  FROM episode e JOIN show s ON s.id = e.showID
                  WHERE s.followedAt IS NOT NULL AND s.autoDownload = 1
                )
                WHERE rank <= ? AND playedAt IS NULL AND id NOT IN (SELECT episodeID FROM episodeDownload)
                """, arguments: [count])
        }
    }

    // MARK: Housekeeping

    /// Deletes previewed shows the user never followed, unless an episode has listening state.
    /// Returns download file names that went with them.
    func removeUnfollowedShows() async throws -> [String] {
        try await pool.write { db in
            let keep = """
                SELECT showID FROM episode
                WHERE position > 0 OR savedAt IS NOT NULL
                   OR id IN (SELECT episodeID FROM upNext) OR id IN (SELECT episodeID FROM episodeDownload)
                """
            let names = try String.fetchAll(db, sql: """
                SELECT d.fileName FROM episodeDownload d JOIN episode e ON e.id = d.episodeID JOIN show s ON s.id = e.showID
                WHERE s.followedAt IS NULL AND d.fileName IS NOT NULL AND s.id NOT IN (\(keep))
                """)
            try db.execute(sql: "DELETE FROM show WHERE followedAt IS NULL AND id NOT IN (\(keep))")
            return names
        }
    }

    /// Applies listening state from another device: newer positions win, played dates fill in.
    /// A listen elsewhere after this device marked the episode played reopens it.
    func applyRemote(positions: [String: (position: Double, updated: Date)], played: [String: Date]) async throws {
        try await pool.write { db in
            for (id, remote) in positions {
                guard var episode = try EpisodeRecord.fetchOne(db, key: id) else { continue }
                if let playedAt = episode.playedAt, playedAt >= remote.updated { continue }
                guard (episode.lastPlayedAt ?? .distantPast) < remote.updated else { continue }
                episode.playedAt = nil
                episode.position = remote.position
                episode.lastPlayedAt = remote.updated
                try episode.update(db)
            }
            for (id, date) in played {
                guard var episode = try EpisodeRecord.fetchOne(db, key: id), episode.playedAt == nil else { continue }
                // A local listen after the remote finish wins.
                if let local = episode.lastPlayedAt, local > date, episode.position > 0 { continue }
                episode.playedAt = date
                episode.position = 0
                try episode.update(db)
                try UpNextRecord.deleteOne(db, key: id)
            }
        }
    }
}
