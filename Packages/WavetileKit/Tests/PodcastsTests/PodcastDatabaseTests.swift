import Foundation
import GRDB
import Testing
@testable import Podcasts

struct PodcastDatabaseTests {
    let feedURL = URL(string: "https://example.com/feed.xml")!

    func episode(_ guid: String, daysAgo: Double, duration: Double = 3600) -> ParsedEpisode {
        ParsedEpisode(
            guid: guid, title: "Episode \(guid)", summary: "", notesHTML: "",
            publishedAt: Date().addingTimeInterval(-daysAgo * 86400), duration: duration,
            audioURL: URL(string: "https://cdn.example.com/\(guid).mp3")!, mimeType: "audio/mpeg", byteLength: nil,
            artworkURL: nil, season: nil, number: nil, episodeType: nil, chaptersURL: nil
        )
    }

    func feed(_ episodes: [ParsedEpisode]) -> ParsedFeed {
        ParsedFeed(title: "Show", author: "Host", summary: "", artworkURL: nil, websiteURL: nil, isSerial: false, episodes: episodes)
    }

    func id(_ guid: String) -> String { PodcastID.episode(feedURL: feedURL, guid: guid) }

    /// The current value of an observation.
    func first<T: Sendable>(_ observation: ValueObservation<ValueReducers.Fetch<T>>, in db: PodcastDatabase) async throws -> T {
        for try await value in observation.values(in: db.pool) { return value }
        throw CancellationError()
    }

    @Test func upsertKeepsListeningStateAndReportsNewEpisodes() async throws {
        let db = try PodcastDatabase.temporary()
        let first = try await db.upsert(feed: feed([episode("a", daysAgo: 2)]), feedURL: feedURL, validators: nil, follow: true)
        #expect(first.newEpisodeIDs == [id("a")])
        #expect(first.show.isFollowed)
        try await db.savePosition(episodeID: id("a"), position: 600, duration: 3600)

        let second = try await db.upsert(feed: feed([episode("b", daysAgo: 0), episode("a", daysAgo: 2)]), feedURL: feedURL, validators: nil, follow: false)
        #expect(second.newEpisodeIDs == [id("b")])
        #expect(second.show.isFollowed, "refreshing never unfollows")
        let a = try #require(try db.episodeNow(id: id("a")))
        #expect(a.episode.position == 600)
    }

    @Test func episodesLeavingTheFeedAreKeptOnlyWithUserState() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 3), episode("b", daysAgo: 2), episode("c", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        try await db.setSaved(episodeID: id("a"), true)
        try await db.enqueue(episodeID: id("b"), atFront: false)
        _ = try await db.upsert(feed: feed([episode("d", daysAgo: 0)]), feedURL: feedURL, validators: nil, follow: false)
        #expect(try db.episodeNow(id: id("a")) != nil)
        #expect(try db.episodeNow(id: id("b")) != nil)
        #expect(try db.episodeNow(id: id("c")) == nil)
    }

    @Test func aFetchThatSawNoEpisodesPrunesNothing() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 2), episode("b", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        _ = try await db.upsert(feed: feed([]), feedURL: feedURL, validators: nil, follow: false)
        #expect(try db.episodeNow(id: id("a")) != nil)
        #expect(try db.episodeNow(id: id("b")) != nil)
    }

    @Test func aFeedThatBrokePartwayPrunesNothingAndKeepsTheShowDetails() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 3), episode("b", daysAgo: 2), episode("c", daysAgo: 1)]), feedURL: feedURL, validators: FeedValidators(etag: "good", lastModified: nil), follow: true)
        try await db.savePosition(episodeID: id("a"), position: 3590, duration: 3600)

        var broken = ParsedFeed(title: "Untitled Podcast", author: "", summary: "", artworkURL: nil, websiteURL: nil, isSerial: false, episodes: [episode("c", daysAgo: 1)])
        broken.isComplete = false
        let result = try await db.upsert(feed: broken, feedURL: feedURL, validators: FeedValidators(etag: "bad", lastModified: nil), follow: false)

        // The older episodes, including the one marked played, are still there.
        #expect(try db.episodeNow(id: id("a"))?.episode.isPlayed == true)
        #expect(try db.episodeNow(id: id("b")) != nil)
        #expect(result.show.title == "Show")
        #expect(result.show.etag == "good", "the next refresh must fetch the feed again")
        // Once the feed parses fully, episodes that really left are pruned as before.
        _ = try await db.upsert(feed: feed([episode("c", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: false)
        #expect(try db.episodeNow(id: id("b")) == nil)
    }

    @Test func onlyTheStandInDatabaseIsMarkedTemporary() throws {
        #expect(try PodcastDatabase.temporary().isTemporary)
        let path = FileManager.default.temporaryDirectory.appending(path: "real-\(UUID().uuidString).sqlite").path(percentEncoded: false)
        #expect(try PodcastDatabase(path: path).isTemporary == false)
    }

    @Test func updatingARemovedDownloadReportsItIsNoLongerWanted() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        #expect(try await db.requestDownload(episodeID: id("a"), automatic: false))
        #expect(try await db.updateDownload(episodeID: id("a")) { $0.state = .done; $0.fileName = "a.mp3" })
        _ = try await db.removeDownload(episodeID: id("a"))
        #expect(try await db.updateDownload(episodeID: id("a")) { $0.state = .done } == false)
    }

    @Test func finishedEpisodeDownloadsWithoutAFileGoBackInTheQueue() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 2), episode("b", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        for guid in ["a", "b"] {
            _ = try await db.requestDownload(episodeID: id(guid), automatic: false)
            try await db.updateDownload(episodeID: id(guid)) { $0.state = .done; $0.fileName = "x.mp3" }
        }
        try await db.requeueDownloads(episodeIDs: [id("a")])
        #expect(db.downloadedFileName(episodeID: id("a")) == nil)
        #expect(db.downloadedFileName(episodeID: id("b")) == "x.mp3")
        #expect(try db.pendingDownloads().map(\.episode.id) == [id("a")])
        #expect(try db.finishedDownloads().map(\.episodeID) == [id("b")])
    }

    @Test func finishingNearTheEndMarksPlayedAndLeavesUpNext() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        try await db.enqueue(episodeID: id("a"), atFront: false)
        let midway = try await db.savePosition(episodeID: id("a"), position: 1800, duration: 3600)
        #expect(!midway)
        let finished = try await db.savePosition(episodeID: id("a"), position: 3590, duration: 3600)
        #expect(finished)
        let a = try #require(try db.episodeNow(id: id("a")))
        #expect(a.episode.isPlayed)
        #expect(a.episode.position == 0)
        #expect(try db.queueNow().isEmpty)
    }

    @Test func tinyPositionsDontCountAsInProgress() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        try await db.savePosition(episodeID: id("a"), position: 3, duration: 3600)
        #expect(try db.episodeNow(id: id("a"))?.episode.isInProgress == false)
    }

    @Test func listsLeaveOutShowNotesButEpisodePagesHaveThem() async throws {
        let db = try PodcastDatabase.temporary()
        var withNotes = episode("a", daysAgo: 1)
        withNotes.notesHTML = "<p>Notes</p>"
        _ = try await db.upsert(feed: feed([withNotes]), feedURL: feedURL, validators: nil, follow: true)
        let listed = try await first(db.latestEpisodes(), in: db)
        #expect(listed.map(\.id) == [id("a")])
        #expect(listed.first?.episode.notesHTML == "")
        #expect(try db.episodeNow(id: id("a"))?.episode.notesHTML == "<p>Notes</p>")
        // The list projection names every episode column, so a new column can't be silently dropped.
        let columns = try await db.pool.read { try $0.columns(in: "episode").map(\.name) }
        #expect(Set(columns) == Set(PodcastDatabase.listColumnNames + ["notesHTML"]))
    }

    @Test func upNextOrdersFrontAndBack() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 3), episode("b", daysAgo: 2), episode("c", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        try await db.enqueue(episodeID: id("a"), atFront: false)
        try await db.enqueue(episodeID: id("b"), atFront: false)
        try await db.enqueue(episodeID: id("c"), atFront: true)
        #expect(try db.queueNow().map(\.episode.guid) == ["c", "a", "b"])
        try await db.setQueue([id("b"), id("c")])
        #expect(try db.queueNow().map(\.episode.guid) == ["b", "c"])
    }

    @Test func continueListeningAndUpNextDontOverlap() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 3), episode("b", daysAgo: 2), episode("c", daysAgo: 0)]), feedURL: feedURL, validators: nil, follow: true)
        try await db.savePosition(episodeID: id("c"), position: 600, duration: 3600)
        try await db.enqueue(episodeID: id("a"), atFront: false)
        let resume = try await first(db.continueListening(), in: db)
        let upNext = try await first(db.upNextShelf(), in: db)
        #expect(resume.map(\.episode.guid) == ["c"])
        // Queue first; the newest episode is in progress, so it's only under Continue Listening.
        #expect(upNext.map(\.episode.guid) == ["a"])
    }

    @Test func topShowsRankFollowedShowsByEpisodesListenedTo() async throws {
        let db = try PodcastDatabase.temporary()
        let other = URL(string: "https://example.com/other.xml")!
        let quiet = URL(string: "https://example.com/quiet.xml")!
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 2), episode("b", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        _ = try await db.upsert(feed: feed([episode("x", daysAgo: 1)]), feedURL: other, validators: nil, follow: true)
        _ = try await db.upsert(feed: feed([episode("q", daysAgo: 1)]), feedURL: quiet, validators: nil, follow: true)
        try await db.savePosition(episodeID: PodcastID.episode(feedURL: other, guid: "x"), position: 600, duration: 3600)
        try await db.savePosition(episodeID: id("a"), position: 3590, duration: 3600)
        try await db.savePosition(episodeID: id("b"), position: 600, duration: 3600)

        let top = try await first(db.topShows(), in: db).map(\.show.feedURL)
        #expect(top == [feedURL, other], "two episodes beat one; a show never listened to is left out")
    }

    @Test func topShowsBreakTiesByTheMostRecentListen() async throws {
        let db = try PodcastDatabase.temporary()
        let other = URL(string: "https://example.com/other.xml")!
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        _ = try await db.upsert(feed: feed([episode("x", daysAgo: 1)]), feedURL: other, validators: nil, follow: true)
        try await db.savePosition(episodeID: id("a"), position: 600, duration: 3600)
        try await Task.sleep(for: .milliseconds(10))
        try await db.savePosition(episodeID: PodcastID.episode(feedURL: other, guid: "x"), position: 600, duration: 3600)

        let top = try await first(db.topShows(), in: db).map(\.show.feedURL)
        #expect(top == [other, feedURL])
    }

    @Test func topShowsCountOnlyRealListensOnFollowedShows() async throws {
        let db = try PodcastDatabase.temporary()
        let preview = URL(string: "https://example.com/preview.xml")!
        let backlog = URL(string: "https://example.com/backlog.xml")!
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 1), episode("b", daysAgo: 2)]), feedURL: feedURL, validators: nil, follow: true)
        _ = try await db.upsert(feed: feed([episode("p", daysAgo: 1)]), feedURL: preview, validators: nil, follow: false)
        let old = (0 ..< 20).map { episode("old\($0)", daysAgo: Double($0 + 1)) }
        let backlogShow = try await db.upsert(feed: feed(old), feedURL: backlog, validators: nil, follow: true).show
        // A listen on a show that's only previewed, a cleared backlog, and a start under 5 s.
        try await db.savePosition(episodeID: PodcastID.episode(feedURL: preview, guid: "p"), position: 600, duration: 3600)
        try await db.markAllPlayed(showID: backlogShow.id)
        try await db.savePosition(episodeID: id("b"), position: 3, duration: 3600)
        #expect(try await first(db.topShows(), in: db).isEmpty)

        try await db.savePosition(episodeID: id("a"), position: 600, duration: 3600)
        let top = try await first(db.topShows(), in: db).map(\.show.feedURL)
        #expect(top == [feedURL])
    }

    @Test func unfollowedPreviewsAreCleanedUp() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: false)
        let other = URL(string: "https://example.com/other.xml")!
        _ = try await db.upsert(feed: feed([episode("x", daysAgo: 1)]), feedURL: other, validators: nil, follow: false)
        try await db.savePosition(episodeID: PodcastID.episode(feedURL: other, guid: "x"), position: 120, duration: 3600)
        _ = try await db.removeUnfollowedShows()
        #expect(try db.showNow(id: PodcastID.show(feedURL: feedURL)) == nil)
        #expect(try db.showNow(id: PodcastID.show(feedURL: other)) != nil, "kept: it has a resume point")
    }

    @Test func autoDownloadPicksNewestUnplayedPerShow() async throws {
        let db = try PodcastDatabase.temporary()
        let result = try await db.upsert(feed: feed([episode("a", daysAgo: 3), episode("b", daysAgo: 2), episode("c", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        #expect(try db.autoDownloadCandidates(perShow: 2).isEmpty, "off by default")
        try await db.updateShow(id: result.show.id) { $0.autoDownload = true }
        try await db.setPlayed(episodeIDs: [id("c")], true)
        #expect(Set(try db.autoDownloadCandidates(perShow: 2)) == [id("b")])
    }

    @Test func stoppedEpisodesAreFinishedAfterAnHourNearTheEndOrFourDaysAnywhere() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed(["near", "mid", "saved", "queued", "playing"].map { episode($0, daysAgo: 1) }), feedURL: feedURL, validators: nil, follow: true)
        try await db.savePosition(episodeID: id("near"), position: 3545, duration: 3600)
        try await db.savePosition(episodeID: id("mid"), position: 1800, duration: 3600)
        try await db.savePosition(episodeID: id("saved"), position: 1800, duration: 3600)
        try await db.setSaved(episodeID: id("saved"), true)
        try await db.savePosition(episodeID: id("playing"), position: 3545, duration: 3600)
        try await db.savePosition(episodeID: id("queued"), position: 3545, duration: 3600)
        try await db.enqueue(episodeID: id("queued"), atFront: false)

        #expect(try await db.finishAbandoned(except: id("playing"), now: Date().addingTimeInterval(30 * 60)).isEmpty, "too soon")
        #expect(try await db.finishAbandoned(except: id("playing"), now: Date().addingTimeInterval(2 * 3600)) == [id("near")])
        let near = try #require(try db.episodeNow(id: id("near"))).episode
        #expect(near.isPlayed && near.position == 0)
        #expect(near.playedAt == near.lastPlayedAt, "played as of the last listen, so sync keeps a later listen elsewhere")

        #expect(try await db.finishAbandoned(except: id("playing"), now: Date().addingTimeInterval(3 * 86400)).isEmpty)
        #expect(try await db.finishAbandoned(except: id("playing"), now: Date().addingTimeInterval(4 * 86400 + 60)) == [id("mid")])
        #expect(try db.episodeNow(id: id("saved"))?.episode.isInProgress == true, "saved episodes are kept")
        #expect(try db.episodeNow(id: id("playing"))?.episode.isInProgress == true, "the player's episode is kept")
        #expect(try db.episodeNow(id: id("queued"))?.episode.isInProgress == true, "Up Next is kept")
        #expect(try db.queueNow().map(\.id) == [id("queued")])
    }

    @Test func aLaterListenElsewhereReopensAnAutoFinishedEpisode() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 1), episode("b", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        try await db.savePosition(episodeID: id("a"), position: 1800, duration: 3600)
        try await db.savePosition(episodeID: id("b"), position: 1800, duration: 3600)
        _ = try await db.finishAbandoned(except: nil, now: Date().addingTimeInterval(5 * 86400))
        let finishedAt = try #require(try db.episodeNow(id: id("a"))?.episode.playedAt)

        try await db.applyRemote(positions: [
            id("a"): (position: 2400, updated: finishedAt.addingTimeInterval(86400)),
            id("b"): (position: 2400, updated: finishedAt.addingTimeInterval(-60)),
        ], played: [:])
        let a = try #require(try db.episodeNow(id: id("a"))).episode
        #expect(!a.isPlayed && a.position == 2400)
        #expect(try db.episodeNow(id: id("b"))?.episode.isPlayed == true, "an older listen elsewhere doesn't reopen it")
    }

    @Test func playedDownloadsIncludeRunningOnesButNotSaved() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 1), episode("b", daysAgo: 1), episode("c", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        for guid in ["a", "b", "c"] { _ = try await db.requestDownload(episodeID: id(guid), automatic: false) }
        try await db.setSaved(episodeID: id("c"), true)
        try await db.setPlayed(episodeIDs: [id("a"), id("c")], true)
        #expect(try db.playedDownloads() == [id("a")])
    }

    @Test func remoteStateAppliesNewerPositionsAndFinishes() async throws {
        let db = try PodcastDatabase.temporary()
        _ = try await db.upsert(feed: feed([episode("a", daysAgo: 2), episode("b", daysAgo: 1)]), feedURL: feedURL, validators: nil, follow: true)
        try await db.savePosition(episodeID: id("a"), position: 100, duration: 3600)
        try await db.applyRemote(
            positions: [id("a"): (position: 900, updated: Date().addingTimeInterval(60))],
            played: [id("b"): Date()]
        )
        #expect(try db.episodeNow(id: id("a"))?.episode.position == 900)
        #expect(try db.episodeNow(id: id("b"))?.episode.isPlayed == true)
    }
}

struct PodcastSyncTests {
    let a = URL(string: "https://a.com/feed")!
    let b = URL(string: "https://b.com/feed")!
    let secret = URL(string: "https://patreon.com/rss/x?auth=TOKEN")!

    @Test func roundTripsThroughCustomPrefs() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let state = PodcastSyncState(
            enabled: true, enabledUpdated: now, subscriptions: [a, secret], subscriptionsUpdated: now,
            positions: ["e1": .init(seconds: 12.5, updated: now)], played: ["e2": Date()]
        )
        let decoded = PodcastSyncState(customPrefs: state.customPrefs)
        #expect(decoded.enabled == true)
        #expect(decoded.subscriptions == [a], "private feeds never leave the device")
        #expect(decoded.positions["e1"]?.seconds == 12.5)
        #expect(decoded.played.keys.contains("e2"))
    }

    @Test func newerRemoteSubscriptionsWinButKeepPrivateFeeds() {
        let local = PodcastSyncState(subscriptions: [a, secret], subscriptionsUpdated: Date(timeIntervalSince1970: 100))
        let remote = PodcastSyncState(subscriptions: [b], subscriptionsUpdated: Date(timeIntervalSince1970: 200))
        #expect(local.merged(withRemote: remote).subscriptions == [b, secret])
        #expect(remote.merged(withRemote: local).subscriptions == [b], "older remote list is ignored")
    }

    @Test func positionsMergePerEpisodeAndFinishesWin() {
        let t1 = Date(timeIntervalSince1970: 100), t2 = Date(timeIntervalSince1970: 200)
        let local = PodcastSyncState(positions: ["x": .init(seconds: 10, updated: t2), "y": .init(seconds: 50, updated: t1)])
        let remote = PodcastSyncState(positions: ["x": .init(seconds: 99, updated: t1), "z": .init(seconds: 5, updated: t1)], played: ["y": t2])
        let merged = local.merged(withRemote: remote)
        #expect(merged.positions["x"]?.seconds == 10)
        #expect(merged.positions["z"]?.seconds == 5)
        #expect(merged.positions["y"] == nil)
        #expect(merged.played["y"] == t2)
    }

    @Test func serverCopyIsReadWithLimits() {
        func json(_ value: some Encodable) -> String { String(decoding: (try? JSONEncoder().encode(value)) ?? Data(), as: UTF8.self) }
        let subscriptions = (0 ..< 2500).map { "https://example.com/feed/\($0)" }
        var positions = Dictionary(uniqueKeysWithValues: (0 ..< 500).map { ("e\($0)", [Double($0), Double(1000 + $0)]) })
        positions["negative"] = [-5, 9999]
        let played = Dictionary(uniqueKeysWithValues: (0 ..< 2500).map { ("p\($0)", Double($0)) })
        let state = PodcastSyncState(customPrefs: ["subs": json(subscriptions), "pos": json(positions), "played": json(played)])
        #expect(state.subscriptions.count == PodcastSyncState.maxSubscriptions)
        #expect(state.positions.count == PodcastSyncState.maxPositions)
        #expect(state.positions["negative"] == nil, "a negative position is dropped")
        #expect(state.positions["e499"] != nil && state.positions["e0"] == nil, "the newest positions are kept")
        #expect(state.played.count == PodcastSyncState.maxPlayed)
    }

    @Test func privateFeedDetection() {
        #expect(PodcastSyncState.isPrivate(secret))
        #expect(PodcastSyncState.isPrivate(URL(string: "https://user:pass@host.com/feed")!))
        #expect(!PodcastSyncState.isPrivate(a))
    }

    @Test(arguments: [
        ("https://example.supercast.com/feeds/Ab12Cd34Ef56Gh78Ij90", true),
        ("https://api.substack.com/feed/podcast/123/private/6f1c2a7e-0d3b-4c8e-9a51-2f4b7c9d1e00.rss", true),
        ("https://feeds.example.com/members/k3Jd9sLq0aZx7Wv2Pt5Y/feed.xml", true),
        ("https://www.omnycontent.com/d/playlist/e73c998e-6e60-432f-8610-ae210140c5b1/podcast.rss", false),
        ("https://feeds.simplecast.com/54nAGcIl", false),
        ("https://rss.art19.com/the-daily-podcast-from-the-times", false),
    ])
    func pathTokensArePrivate(_ url: String, isPrivate: Bool) {
        #expect(PodcastSyncState.isPrivate(URL(string: url)!) == isPrivate)
    }
}

struct PodcastSecurityTests {
    @Test func podcastRequestsCarryNoCredentials() {
        let config = PodcastNetwork.session.configuration
        let headers = config.httpAdditionalHeaders as? [String: String] ?? [:]
        #expect(headers.keys.map { $0.lowercased() }.allSatisfy { $0 != "authorization" && $0 != "x-emby-token" })
        #expect(config.httpShouldSetCookies == false)
        #expect(config.urlCredentialStorage == nil)
    }

    @Test func chaptersJSONParses() throws {
        let json = #"{"version":"1.2","chapters":[{"startTime":60,"title":"Two"},{"startTime":0,"title":"One"},{"startTime":90,"toc":false}]}"#
        let chapters = try ChapterLoader.parseJSON(Data(json.utf8))
        #expect(chapters.map(\.title) == ["One", "Two"])
    }
}
