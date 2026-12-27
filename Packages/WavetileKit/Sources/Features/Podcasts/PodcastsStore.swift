import DesignSystem
import Foundation
import GRDB
import JellyfinKit
import Observation
import os
import Playback
import Podcasts
import SwiftUI

/// The signed-in user's podcasts: settings, subscriptions, listening progress, Up Next,
/// downloads and sync. Present for every user; the Podcasts tab, search scope and downloads
/// filter only appear when `isEnabled` (off by default; turned on from the profile drawer).
@Observable
final class PodcastsStore {
    let database: PodcastDatabase
    let fetcher: FeedFetcher
    let directory: DirectoryClient
    let downloads: EpisodeDownloadManager?
    @ObservationIgnored private let library: LibraryClient
    @ObservationIgnored private let player: AudioPlayer
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keyPrefix: String
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var recommendTask: Task<Void, Never>?
    @ObservationIgnored private var isSyncing = false
    /// Set at sign-out; nothing may start after it.
    @ObservationIgnored private(set) var isShutDown = false
    @ObservationIgnored private var syncAgain = false
    @ObservationIgnored private let log = Logger(subsystem: "com.derrellwilliams.wavetile", category: "podcasts")
    @ObservationIgnored private var cachedLaunchUpNext: [EpisodeItem]?

    /// Home's podcast shelf as it was at launch (empty with podcasts off), read once per session
    /// so the first frame isn't empty. Views re-init often; never re-query per init.
    var launchUpNext: [EpisodeItem] {
        if let cachedLaunchUpNext { return cachedLaunchUpNext }
        let items = isEnabled ? ((try? database.upNextShelfNow()) ?? []) : []
        cachedLaunchUpNext = items
        return items
    }

    // MARK: Settings (per user)

    var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: key("enabled"))
            defaults.set(Date().timeIntervalSince1970, forKey: key("enabledUpdated"))
            schedulePush()
        }
    }

    var hasSeenIntro: Bool {
        didSet { defaults.set(hasSeenIntro, forKey: key("introSeen")) }
    }

    var skipBack: Double {
        didSet {
            defaults.set(skipBack, forKey: key("skipBack"))
            player.skipBackInterval = skipBack
        }
    }

    var skipForward: Double {
        didSet {
            defaults.set(skipForward, forKey: key("skipForward"))
            player.skipForwardInterval = skipForward
        }
    }

    /// Default speed for shows without their own.
    var defaultRate: Double {
        didSet { defaults.set(defaultRate, forKey: key("rate")) }
    }

    /// Newest episodes kept downloaded for each auto-download show (0 = off).
    var autoDownloadCount: Int {
        didSet {
            defaults.set(autoDownloadCount, forKey: key("autoDownload"))
            Task { await autoDownload() }
        }
    }

    var deletePlayedDownloads: Bool {
        didSet { defaults.set(deletePlayedDownloads, forKey: key("deletePlayed")) }
    }

    /// Mirror subscriptions and progress to the user's Jellyfin account.
    var syncWithJellyfin: Bool {
        didSet {
            defaults.set(syncWithJellyfin, forKey: key("sync"))
            if syncWithJellyfin { Task { await sync() } }
        }
    }

    // MARK: Live state

    private(set) var downloadStates: [String: EpisodeDownloadRecord] = [:]
    private(set) var totalBytes: Int64 = 0
    private(set) var isRefreshing = false

    init(session: ServerSession, library: LibraryClient, player: AudioPlayer, database: PodcastDatabase, defaults: UserDefaults = .standard, network: URLSession = PodcastNetwork.session) {
        self.database = database
        self.library = library
        self.player = player
        self.defaults = defaults
        self.fetcher = FeedFetcher(database: database, session: network)
        self.directory = DirectoryClient(session: network)
        self.downloads = database.isTemporary ? nil : try? EpisodeDownloadManager(serverID: session.serverID, userID: session.userID, database: database)
        self.keyPrefix = "podcasts.\(session.userID)."
        let prefix = keyPrefix
        func value<T>(_ name: String, _ fallback: T) -> T { defaults.object(forKey: prefix + name) as? T ?? fallback }
        isEnabled = value("enabled", false)
        hasSeenIntro = value("introSeen", false)
        skipBack = value("skipBack", 15)
        skipForward = value("skipForward", 30)
        defaultRate = value("rate", 1)
        autoDownloadCount = value("autoDownload", 0)
        deletePlayedDownloads = value("deletePlayed", true)
        syncWithJellyfin = value("sync", true)
        player.skipBackInterval = skipBack
        player.skipForwardInterval = skipForward
    }

    private func key(_ name: String) -> String { keyPrefix + name }

    /// Live stream of a query's results; ends when the observing task is cancelled.
    func observe<T: Sendable>(_ observation: ValueObservation<ValueReducers.Fetch<T>>) -> AsyncValueObservation<T> {
        observation.values(in: database.pool)
    }

    /// Skips results equal to the last one (a progress save that doesn't change this list).
    func observe<T: Sendable & Equatable>(_ observation: ValueObservation<ValueReducers.Fetch<T>>) -> AsyncValueObservation<T> {
        observation.removeDuplicates().values(in: database.pool)
    }

    /// A query's results right now, read on the main thread: for a screen's first frame, which
    /// `observe` is too late for. Nil if the read fails.
    func current<T: Sendable>(_ observation: GRDBObservation<T>) -> T? {
        var result: T?
        let reading = observation.start(in: database.pool, scheduling: .immediate) { Log.observationFailed($0) } onChange: { result = $0 }
        reading.cancel()
        return result
    }

    /// Feeds a query's results to `update` until the task is cancelled: the first value as-is,
    /// later ones with `animation`. A failure is logged and the screen keeps its last values.
    func observe<T: Sendable & Equatable>(_ observation: GRDBObservation<T>, animation: Animation? = nil, update: (T) -> Void) async {
        do {
            var loaded = false
            for try await value in observe(observation) {
                withAnimation(loaded ? animation : nil) { update(value) }
                loaded = true
            }
        } catch { Log.observationFailed(error) }
    }

    /// Long-running: download badges, storage, resumed downloads, sync and a refresh when stale.
    /// Run once, by `SessionWork`.
    func run() async {
        async let states: Void = observeDownloads()
        async let bytes: Void = observeBytes()
        async let startup: Void = startup()
        _ = await (states, bytes, startup)
    }

    private func observeDownloads() async {
        do {
            for try await states in observe(database.downloadStates()) { downloadStates = states }
        } catch { Log.observationFailed(error) }
    }

    private func observeBytes() async {
        do {
            for try await bytes in observe(database.totalDownloadedBytes()) { totalBytes = bytes }
        } catch { Log.observationFailed(error) }
    }

    /// Each step checks for sign-out first: it cancels this work and then closes the database.
    private func startup() async {
        guard !isShutDown, !Task.isCancelled else { return }
        await downloads?.resumePending(allowCellular: allowCellular)
        guard !isShutDown, !Task.isCancelled else { return }
        if let names = try? await database.removeUnfollowedShows() { downloads?.deleteFiles(names) }
        // With podcasts on, the scene's launch call to `refreshIfNeeded` syncs. With them off,
        // a sync still picks up the setting from another device, and refreshes if it turned them on.
        guard !isEnabled, !isShutDown, !Task.isCancelled else { return }
        await sync()
        if isEnabled, !isShutDown, !Task.isCancelled { await refreshIfNeeded() }
    }

    /// Launch and return: syncs listening state (the sync then runs `tidyEpisodes`, so it sees
    /// listens on other devices), then checks feeds older than an hour.
    func refreshIfNeeded() async {
        guard isEnabled else { return }
        if syncWithJellyfin { await sync() } else { tidyEpisodes() }
        let stale = ((try? database.followedShowsNow()) ?? []).contains { ($0.lastRefreshed ?? .distantPast) < Date().addingTimeInterval(-3600) }
        if stale { await refreshAll() }
    }

    private var allowCellular: Bool {
        // Shares the "Use Cellular Data" download setting with music.
        defaults.object(forKey: "downloadOverCellular") as? Bool ?? false
    }

    // MARK: - Shows

    /// Rebuilds Recommended for You when the user's taste changed or the picks are a day old.
    /// Overlapping calls share the in-flight work; a failure (offline) leaves the old picks.
    func refreshRecommendations(force: Bool = false) async {
        // A pull to refresh gets here when sign-out cancels the feed refresh before it.
        guard !isShutDown else { return }
        if let recommendTask {
            await recommendTask.value
            return
        }
        let recommender = PodcastRecommender(database: database, directory: directory)
        let log = log
        let task = Task {
            do { try await recommender.refresh(force: force) } catch is CancellationError {} catch {
                log.error("Recommendations failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        recommendTask = task
        await task.value
        recommendTask = nil
    }

    /// "Not Interested" on a recommended show.
    func dismissRecommendation(_ show: RecommendedShow) {
        Task {
            do { try await database.dismissRecommendation(feedURL: show.feedURL) } catch {
                log.error("Dismiss failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Refreshes every followed show, then applies auto-download and refreshes recommendations.
    func refreshAll() async {
        guard !isShutDown else { return }
        if let refreshTask {
            await refreshTask.value
            return
        }
        let task = Task { await performRefresh() }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    private func performRefresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        _ = await fetcher.refreshAll()
        await autoDownload()
        // Keeps Recommended for You fresh in the background (it only rebuilds when the user's
        // taste changed or the picks are a day old), so its page rarely waits on the directory.
        // Not awaited: a pull to refresh (and the background refresh's short budget) shouldn't
        // wait on the directory. Shutdown still cancels and waits for it via `recommendTask`.
        Task { await refreshRecommendations() }
    }

    /// Loads a show for its page: cached when fresh, otherwise fetched (followed or as a preview).
    func loadShow(feedURL: URL) async throws -> ShowRecord {
        let id = PodcastID.show(feedURL: feedURL)
        if let show = try database.showNow(id: id), (show.lastRefreshed ?? .distantPast) > Date().addingTimeInterval(-900) {
            return show
        }
        return try await fetcher.load(feedURL: feedURL, follow: false).show
    }

    func refresh(_ show: ShowRecord) async {
        _ = try? await fetcher.refresh(show)
    }

    func follow(feedURL: URL) async throws -> ShowRecord {
        let show = try await fetcher.load(feedURL: feedURL, follow: true).show
        try await database.updateShow(id: show.id) { $0.autoDownload = true }
        subscriptionsChanged()
        await autoDownload()
        return show
    }

    func setFollowed(_ show: ShowRecord, _ followed: Bool) async {
        if followed {
            _ = try? await follow(feedURL: show.feedURL)
            return
        }
        try? await database.setFollowed(showID: show.id, false)
        subscriptionsChanged()
    }

    func updateShow(_ show: ShowRecord, _ change: @escaping @Sendable (inout ShowRecord) -> Void) {
        write { try await self.database.updateShow(id: show.id, change) }
    }

    func markOpened(_ show: ShowRecord) {
        guard show.isFollowed else { return }
        write { try await self.database.markOpened(showID: show.id) }
    }

    // MARK: - Playback

    func queuedTrack(_ item: EpisodeItem) -> QueuedTrack {
        QueuedTrack(
            trackID: item.episode.id,
            title: item.episode.title,
            artist: item.show.author.isEmpty ? item.show.title : item.show.author,
            albumTitle: item.show.title,
            albumID: nil,
            duration: item.episode.duration.map { .seconds($0) },
            podcast: PodcastMedia(audioURL: item.episode.audioURL, artworkURL: item.artworkURL)
        )
    }

    /// Plays an episode, followed by the rest of Up Next. From the Latest list or shelves
    /// (`source == .latest`), the Latest episodes after it follow Up Next, in the list's order.
    func play(_ item: EpisodeItem, from seconds: Double? = nil, source: EpisodeList? = nil) {
        if player.current?.trackID == item.id {
            if let seconds { player.seek(to: seconds) }
            if !player.isPlaying { player.resume() }
            return
        }
        var rest = ((try? database.queueNow()) ?? []).filter { $0.id != item.id }
        continuation = []
        if source == .latest {
            let queued = Set(rest.map(\.id))
            let following = latestAfter(item).filter { !queued.contains($0.id) }
            continuation = Set(following.map(\.id))
            rest += following
        }
        // The saved position is read when the item loads; a requested time wins over it.
        pendingStart = seconds.map { (item.id, $0) }
        player.play([queuedTrack(item)] + rest.map(queuedTrack))
        write { try await self.database.dequeue(episodeID: item.id) }
    }

    @ObservationIgnored private var pendingStart: (id: String, seconds: Double)?

    /// Latest episodes `play` lined up after Up Next. They're the player's, not the listener's:
    /// never saved to Up Next, and explicitly queued episodes go before them.
    @ObservationIgnored private var continuation: Set<String> = []

    /// The unstarted Latest episodes published before `item`, newest first.
    private func latestAfter(_ item: EpisodeItem) -> [EpisodeItem] {
        guard let date = item.episode.publishedAt else { return [] }
        return (try? database.latestEpisodesNow(before: date, limit: 50)) ?? []
    }

    /// Where an episode should start (the player asks when it loads one).
    func resumePosition(for track: QueuedTrack) -> Double? {
        if let pending = pendingStart, pending.id == track.trackID {
            pendingStart = nil
            return pending.seconds
        }
        guard let item = try? database.episodeNow(id: track.trackID) else { return nil }
        return item.episode.isInProgress ? item.episode.position : nil
    }

    /// Saves progress from the player; handles finishing (auto-delete) and sync.
    func episodeProgress(_ track: QueuedTrack, position: Double, duration: Double) {
        let id = track.trackID
        // The place `tidyEpisodes` kept for a reload follows the listener (the save below lands
        // later, after a reload has already read the row); within the last 30 s it's finished.
        if pendingStart?.id == id {
            pendingStart = position >= 5 && (duration <= 0 || position < duration - 30) ? (id, position) : nil
        }
        write {
            let finished = try await self.database.savePosition(episodeID: id, position: position, duration: duration)
            // The 5 s ticks while playing only need to reach the server now and then; a pause,
            // stop or finish goes out soon after.
            if finished || !self.player.isPlaying {
                self.schedulePush()
            } else {
                self.schedulePush(after: .seconds(120), restart: false)
            }
            guard finished else { return }
            // Still in the player as it finishes: its download goes when the player moves on.
            if self.player.current?.trackID == id {
                self.finishedInPlayer = id
            } else {
                await self.removePlayedDownloads(only: [id])
            }
        }
    }

    /// An episode that finished while still loaded in the player, for `playerChanged`.
    @ObservationIgnored private var finishedInPlayer: String?

    /// The player moved to a new item: an episode that starts playing leaves Up Next, and
    /// picks up its show's speed.
    func playerChanged() {
        if let finished = finishedInPlayer, player.current?.trackID != finished {
            finishedInPlayer = nil
            write { await self.removePlayedDownloads(only: [finished]) }
        }
        // A kept start belongs to the item it was set for; once the player moves on it's stale.
        if let pending = pendingStart, player.current?.trackID != pending.id { pendingStart = nil }
        guard let track = player.current, track.isEpisode else { return }
        let id = track.trackID
        player.podcastRate = Float(rate(forEpisode: id))
        write { try await self.database.dequeue(episodeID: id) }
    }

    func rate(forEpisode id: String) -> Double {
        (try? database.episodeNow(id: id))?.show.playbackRate ?? defaultRate
    }

    /// Speed chosen in the player: updates the show's own speed if it has one, else the default.
    func setRate(_ rate: Float) {
        player.podcastRate = rate
        guard let id = player.current?.trackID, let item = try? database.episodeNow(id: id) else { return }
        if item.show.playbackRate != nil {
            updateShow(item.show) { $0.playbackRate = Double(rate) }
        } else {
            defaultRate = Double(rate)
        }
    }

    func playNext(_ item: EpisodeItem) {
        continuation.remove(item.id)
        write { try await self.database.enqueue(episodeID: item.id, atFront: true) }
        if player.current?.isEpisode == true { player.playNext([queuedTrack(item)]) }
    }

    func playLast(_ item: EpisodeItem) {
        write { try await self.database.enqueue(episodeID: item.id, atFront: false) }
        continuation.remove(item.id)
        guard player.current?.isEpisode == true else { return }
        player.addToQueue([queuedTrack(item)])
        // Ahead of the Latest episodes `play` lined up, matching the stored Up Next.
        let upNext = Array(player.queue.upNext)
        if let first = upNext.dropLast().firstIndex(where: { continuation.contains($0.trackID) }) {
            player.moveUpNext(fromOffsets: [upNext.count - 1], toOffset: first)
        }
    }

    func removeFromUpNext(_ id: String) {
        write { try await self.database.dequeue(episodeID: id) }
    }

    /// Mirrors a reordered player queue (episodes only) to the stored Up Next.
    func syncQueueOrder() {
        guard player.current?.isEpisode == true else { return }
        let ids = player.queue.upNext.filter { $0.isEpisode && !continuation.contains($0.trackID) }.map(\.trackID)
        write { try await self.database.setQueue(ids) }
    }

    // MARK: - Episode state

    func setPlayed(_ ids: [String], _ played: Bool) {
        write {
            try await self.database.setPlayed(episodeIDs: ids, played)
            self.schedulePush()
            if played { await self.removePlayedDownloads(only: Set(ids)) }
        }
    }

    func markAllPlayed(_ show: ShowRecord) {
        write {
            try await self.database.markAllPlayed(showID: show.id)
            self.schedulePush()
            await self.removePlayedDownloads()
        }
    }

    /// After a sync (or on launch and return with sync off): marks played what the user stopped
    /// and didn't come back to (see `PodcastDatabase.finishAbandoned`), then removes played
    /// downloads, including ones finished on another device. Only a playing episode is spared: a
    /// paused one stays loaded in the player for as long as the app lives, so sparing it too kept
    /// the episode you stopped near the end in Continue Listening indefinitely.
    private func tidyEpisodes() {
        guard isEnabled else { return }
        write {
            let current = self.player.current
            let playing = self.player.isPlaying ? current?.trackID : nil
            let finished = try await self.database.finishAbandoned(except: playing)
            // The paused episode keeps its place in the player: if its item has to reload, it
            // starts where it was, not from the top as a played episode would. Its download goes
            // when the player moves on, like one finished in the player. Only if it's still the
            // paused one: the listener may have resumed it or played another during the write.
            if let current, current.isEpisode, playing == nil, finished.contains(current.trackID),
               self.player.current?.queueID == current.queueID, !self.player.isPlaying {
                // Read after the write, so a scrub made while it ran is kept.
                self.pendingStart = (current.trackID, self.player.currentTime)
                self.finishedInPlayer = current.trackID
            }
            if !finished.isEmpty { self.schedulePush() }
            await self.removePlayedDownloads()
        }
    }

    /// With "Delete Played Downloads" on, removes played, unsaved downloads (all, or just `ids`),
    /// finished or still running, except the episode loaded in the player. One failure is logged
    /// and doesn't stop the rest.
    private func removePlayedDownloads(only ids: Set<String>? = nil) async {
        guard deletePlayedDownloads, let downloads else { return }
        let played: [String]
        do { played = try database.playedDownloads() } catch {
            log.error("Played downloads read failed: \(String(describing: error))")
            return
        }
        for id in played where (ids?.contains(id) ?? true) && player.current?.trackID != id {
            do { try await downloads.remove(episodeID: id) } catch {
                log.error("Removing a played download failed: \(String(describing: error))")
            }
        }
    }

    func setSaved(_ id: String, _ saved: Bool) {
        write { try await self.database.setSaved(episodeID: id, saved) }
    }

    // MARK: - Downloads

    func download(_ item: EpisodeItem) {
        let cellular = allowCellular
        logged { try await self.downloads?.download(item.episode, automatic: false, allowCellular: cellular) }
        ImageCaching.prefetch([item.artworkURL].compactMap(\.self))
    }

    func removeDownload(_ id: String) {
        logged { try await self.downloads?.remove(episodeID: id) }
    }

    func removeAllDownloads() {
        logged { try await self.downloads?.removeAll() }
    }

    func localFile(episodeID: String) -> URL? {
        downloads?.localFile(episodeID: episodeID)
    }

    // MARK: - Sign out

    /// Stops background work and closes the database so sign-out can delete its files without a
    /// refresh, sync or progress save still using them (see `LibraryStore.shutdown`). False when
    /// the database wouldn't close.
    func shutdown() async -> Bool {
        isShutDown = true
        let hadPendingPush = pushTask != nil
        pushTask?.cancel()
        pushTask = nil
        refreshTask?.cancel()
        recommendTask?.cancel()
        await refreshTask?.value
        await recommendTask?.value
        await lastWrite?.value
        // A sync already talking to the server stops at its next step; give it a moment.
        for _ in 0 ..< 30 where isSyncing { try? await Task.sleep(for: .milliseconds(100)) }
        do {
            try database.pool.close()
            return true
        } catch {
            // The pool stays open when close fails, and the account stays signed in; let it work
            // again, and send the subscription or progress change that was waiting to go.
            isShutDown = false
            if hadPendingPush { schedulePush() }
            return false
        }
    }

    // MARK: - Writes

    @ObservationIgnored private var lastWrite: Task<Void, Never>?

    /// Database writes from taps and the player, run one at a time in the order they were made.
    /// Separate tasks could reach the database out of order (Play Next then Remove could leave
    /// an episode queued). Failures are logged instead of dropped.
    private func write(_ caller: String = #function, _ work: @escaping () async throws -> Void) {
        guard !isShutDown else { return }
        let previous = lastWrite
        lastWrite = Task {
            await previous?.value
            await run(caller, work)
        }
    }

    /// Unordered work (downloads can run long and shouldn't hold up the write queue), still logged.
    private func logged(_ caller: String = #function, _ work: @escaping () async throws -> Void) {
        Task { await run(caller, work) }
    }

    private func run(_ caller: String, _ work: () async throws -> Void) async {
        do { try await work() } catch is CancellationError {} catch {
            log.error("\(caller, privacy: .public) failed: \(String(describing: error))")
        }
    }

    @ObservationIgnored private var chapterLoads: [String: Task<[Chapter], Never>] = [:]

    @ObservationIgnored private var transcriptLoads: [String: Task<[TranscriptParagraph], Never>] = [:]

    /// An episode's chapters (feed JSON, embedded in the audio, or timestamps in the show
    /// notes), loaded once per launch. The load is stored before its first `await`, so the
    /// episode page and the player asking at the same moment share one fetch, not two.
    /// An episode's transcript, fetched once per launch: reopening the page doesn't download
    /// and parse it (up to 5 MB) again.
    func transcript(for episode: EpisodeRecord) async -> [TranscriptParagraph] {
        guard let url = episode.transcriptURL else { return [] }
        if let load = transcriptLoads[episode.id] { return await load.value }
        let type = episode.transcriptType
        let load = Task { (try? await Transcript.load(url: url, type: type)) ?? [] }
        transcriptLoads[episode.id] = load
        let paragraphs = await load.value
        // A failed fetch can be tried again next time the page opens.
        if paragraphs.isEmpty { transcriptLoads[episode.id] = nil }
        return paragraphs
    }

    func chapters(for episode: EpisodeRecord) async -> [Chapter] {
        if let load = chapterLoads[episode.id] { return await load.value }
        let audioURL = localFile(episodeID: episode.id) ?? episode.audioURL
        // Unstructured on purpose: a caller leaving (closing the player) shouldn't cancel the
        // fetch another screen is waiting on.
        let load = Task {
            await ChapterLoader.load(chaptersURL: episode.chaptersURL, audioURL: audioURL, notesHTML: episode.notesHTML, duration: episode.duration)
        }
        chapterLoads[episode.id] = load
        return await load.value
    }

    private func autoDownload() async {
        guard isEnabled, autoDownloadCount > 0, let ids = try? database.autoDownloadCandidates(perShow: autoDownloadCount) else { return }
        let cellular = allowCellular
        for item in (try? database.episodesNow(ids: ids)) ?? [] {
            try? await downloads?.download(item.episode, automatic: true, allowCellular: cellular)
        }
    }

    // MARK: - OPML

    /// Follows every show in an OPML file; returns how many were added.
    func importOPML(_ data: Data) async -> Int {
        let entries = OPML.parse(data)
        let existing = Set(((try? database.followedShowsNow()) ?? []).map(\.id))
        var added = 0
        await withTaskGroup(of: Bool.self) { group in
            var iterator = entries.filter { !existing.contains(PodcastID.show(feedURL: $0.feedURL)) }.makeIterator()
            for _ in 0 ..< 4 {
                guard let entry = iterator.next() else { break }
                group.addTask { (try? await self.fetcher.load(feedURL: entry.feedURL, follow: true)) != nil }
            }
            for await ok in group {
                if ok { added += 1 }
                if let entry = iterator.next() {
                    group.addTask { (try? await self.fetcher.load(feedURL: entry.feedURL, follow: true)) != nil }
                }
            }
        }
        if added > 0 { subscriptionsChanged() }
        return added
    }

    func exportOPML() -> String {
        OPML.export((try? database.followedShowsNow()) ?? [])
    }

    // MARK: - Removing data

    /// Unfollows everything and deletes progress, Up Next and downloads (keeps settings).
    func removeAllData() async {
        if player.current?.isEpisode == true { player.stop() }
        try? await downloads?.removeAll()
        _ = try? await database.pool.write { db in
            try ShowRecord.deleteAll(db)
        }
        subscriptionsChanged()
    }

    // MARK: - Background refresh

    /// For the background refresh task: refresh, auto-download and sync. Returns false on failure.
    func backgroundRefresh() async -> Bool {
        guard isEnabled else { return true }
        await refreshAll()
        await sync()
        return true
    }

    // MARK: - Sync (Jellyfin DisplayPreferences)

    private func subscriptionsChanged() {
        defaults.set(Date().timeIntervalSince1970, forKey: key("subsUpdated"))
        schedulePush()
    }

    /// Debounces a sync. With `restart: false`, an already-pending push is left to fire on time
    /// (a throttle), so steady progress ticks can't keep postponing it.
    private func schedulePush(after delay: Duration = .seconds(5), restart: Bool = true) {
        guard syncWithJellyfin, !isShutDown else { return }
        if pushTask != nil, !restart { return }
        pushTask?.cancel()
        pushTask = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            // From here on a new schedulePush starts a fresh timer instead of cancelling this sync.
            pushTask = nil
            await sync()
        }
    }

    private func localSyncState() async -> PodcastSyncState {
        func date(_ name: String) -> Date? { (defaults.object(forKey: key(name)) as? Double).map(Date.init(timeIntervalSince1970:)) }
        var state = PodcastSyncState(
            enabled: isEnabled, enabledUpdated: date("enabledUpdated"),
            subscriptions: ((try? database.followedShowsNow()) ?? []).map(\.feedURL),
            subscriptionsUpdated: date("subsUpdated")
        )
        for episode in (try? await database.listeningState()) ?? [] {
            if let played = episode.playedAt {
                state.played[episode.id] = played
            } else if episode.position > 0 {
                state.positions[episode.id] = .init(seconds: episode.position, updated: episode.lastPlayedAt ?? Date())
            }
        }
        return state
    }

    /// Pulls the server's copy, applies anything newer here, and pushes the merged result.
    func sync() async {
        guard syncWithJellyfin, !isShutDown else { return }
        // One sync at a time; a request during one runs once more after it.
        guard !isSyncing else { syncAgain = true; return }
        isSyncing = true
        defer {
            isSyncing = false
            if syncAgain { syncAgain = false; schedulePush() }
        }
        do {
            let remote = PodcastSyncState(customPrefs: try await library.customPreferences(id: PodcastSyncState.preferencesID))
            let local = await localSyncState()
            let merged = local.merged(withRemote: remote)
            try await apply(merged, over: local)
            let pushed = merged.customPrefs
            if pushed != remote.customPrefs {
                try await library.saveCustomPreferences(pushed, id: PodcastSyncState.preferencesID)
            }
            // Other devices' listens are in now; a failed sync skips this rather than guess.
            tidyEpisodes()
        } catch is CancellationError {
        } catch {
            log.error("Podcast sync failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func apply(_ merged: PodcastSyncState, over local: PodcastSyncState) async throws {
        if merged.enabledUpdated != local.enabledUpdated, let enabled = merged.enabled {
            defaults.set(merged.enabledUpdated?.timeIntervalSince1970, forKey: key("enabledUpdated"))
            defaults.set(enabled, forKey: key("enabled"))
            if isEnabled != enabled {
                // Set the stored value directly so this doesn't count as a new local change.
                withMutation(keyPath: \.isEnabled) { _isEnabled = enabled }
            }
        }
        // With podcasts off nothing here contacts a podcast host: the server's list is left for
        // the sync that follows turning them on (the stored date stays old, so it still differs).
        if isEnabled, merged.subscriptionsUpdated != local.subscriptionsUpdated {
            let have = Set(local.subscriptions.map { PodcastID.show(feedURL: $0) })
            let want = Set(merged.subscriptions.map { PodcastID.show(feedURL: $0) })
            for url in merged.subscriptions where !have.contains(PodcastID.show(feedURL: url)) {
                _ = try? await fetcher.load(feedURL: url, follow: true)
            }
            for url in local.subscriptions where !want.contains(PodcastID.show(feedURL: url)) {
                try? await database.setFollowed(showID: PodcastID.show(feedURL: url), false)
            }
            defaults.set(merged.subscriptionsUpdated?.timeIntervalSince1970, forKey: key("subsUpdated"))
        }
        let positions = merged.positions.filter { local.positions[$0.key] != $0.value }.mapValues { (position: $0.seconds, updated: $0.updated) }
        let played = merged.played.filter { local.played[$0.key] == nil }
        if !positions.isEmpty || !played.isEmpty {
            try await database.applyRemote(positions: positions, played: played)
        }
    }
}
