import Foundation
import os
import Testing
@testable import Features
@testable import JellyfinKit
@testable import Persistence
@testable import Playback
@testable import Podcasts

/// Records each request's host. Hosts in `held` never answer (work in flight); every other host
/// answers with one song on an album.
nonisolated private final class RecordingProtocol: URLProtocol, @unchecked Sendable {
    static let hosts = OSAllocatedUnfairLock(initialState: [String]())
    static let held = OSAllocatedUnfairLock(initialState: Set<String>())
    static func count(_ host: String) -> Int { hosts.withLock { $0.filter { $0 == host }.count } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let host = request.url?.host() ?? ""
        Self.hosts.withLock { $0.append(host) }
        guard !Self.held.withLock({ $0.contains(host) }) else { return }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"Items":[{"Id":"a1","Name":"Album","Type":"Audio","AlbumId":"al1","Album":"Album"}],"TotalRecordCount":1}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Signing out while a pull to refresh is running: the refresh resumes when sign-out cancels its
/// work, and must not start anything new.
@Suite(.serialized) @MainActor
struct SignOutDuringRefreshTests {
    private let session: ServerSession
    private let library: LibraryClient
    private let config: URLSessionConfiguration

    init() {
        RecordingProtocol.hosts.withLock { $0 = [] }
        RecordingProtocol.held.withLock { $0 = ["feeds.invalid"] }
        config = .ephemeral
        config.protocolClasses = [RecordingProtocol.self]
        let id = UUID().uuidString
        session = ServerSession(serverURL: URL(string: "https://music.invalid")!, serverID: id, serverName: "Test", userID: id, userName: "Test")
        let auth = AuthService(identity: .init(clientName: "Test", version: "1", deviceName: "Test", deviceID: id), sessionConfiguration: config)
        library = LibraryClient(session: session, token: "synthetic", auth: auth)
    }

    private func makePodcasts() async throws -> PodcastsStore {
        let database = try PodcastDatabase.temporary()
        let feed = try FeedParser.parse(Data("""
            <rss version="2.0"><channel><title>Show</title><item><title>One</title><guid>1</guid>\
            <enclosure url="https://feeds.invalid/1.mp3" type="audio/mpeg" length="1"/></item></channel></rss>
            """.utf8))
        _ = try await database.upsert(feed: feed, feedURL: URL(string: "https://feeds.invalid/show.xml")!, validators: FeedValidators(etag: nil, lastModified: nil), follow: true)
        return PodcastsStore(
            session: session, library: library, player: AudioPlayer(library: library), database: database,
            defaults: UserDefaults(suiteName: session.userID)!, network: URLSession(configuration: config)
        )
    }

    @Test func recommendationsAskTheDirectoryWhileSignedIn() async throws {
        let podcasts = try await makePodcasts()
        await podcasts.refreshRecommendations()
        #expect(RecordingProtocol.count("itunes.apple.com") > 0)
        _ = await podcasts.shutdown()
    }

    /// A podcast sync still talking to the server keeps sign-out waiting with the database open,
    /// which is when the resumed refresh could read show titles and look them up.
    @Test func noShowTitlesGoToAppleOnceSignOutBegins() async throws {
        let podcasts = try await makePodcasts()
        RecordingProtocol.held.withLock { _ = $0.insert("music.invalid") }
        let sync = Task { await podcasts.sync() }
        for _ in 0 ..< 200 where RecordingProtocol.count("music.invalid") == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(RecordingProtocol.count("music.invalid") == 1)
        let refresh = Task {
            await podcasts.refreshAll()
            await podcasts.refreshRecommendations()
        }
        for _ in 0 ..< 200 where RecordingProtocol.count("feeds.invalid") == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(RecordingProtocol.count("feeds.invalid") == 1)
        _ = await podcasts.shutdown()
        await refresh.value
        sync.cancel()
        await sync.value
        #expect(RecordingProtocol.count("itunes.apple.com") == 0)
    }

    @Test func homeLoadsWhileSignedIn() async throws {
        let home = HomeModel(library: library, database: try .temporary(), userID: session.userID)
        var widgetUpdates = 0
        home.onRecentlyPlayed = { _ in widgetUpdates += 1 }
        await home.load()
        #expect(RecordingProtocol.count("music.invalid") == 3)
        #expect(widgetUpdates == 1)
    }

    /// Two windows, each with its own Home: neither undoes what the other removed.
    @Test func albumsRemovedInTwoWindowsBothStayHidden() throws {
        let userID = "two-windows-\(UUID().uuidString)", key = "hiddenRecentlyPlayed.\(userID)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let first = HomeModel(library: library, database: try .temporary(), userID: userID)
        let second = HomeModel(library: library, database: try .temporary(), userID: userID)
        first.removeFromRecentlyPlayed("x")
        second.removeFromRecentlyPlayed("y")
        #expect(Set(UserDefaults.standard.stringArray(forKey: key) ?? []) == ["x", "y"])
        first.albumStartedPlaying("y")
        #expect(UserDefaults.standard.stringArray(forKey: key) == ["x"])
    }

    @Test func homeSendsNothingOnceSignOutBegins() async throws {
        let home = HomeModel(library: library, database: try .temporary(), userID: session.userID)
        home.isSigningOut = { true }
        await home.librarySynced()
        #expect(RecordingProtocol.count("music.invalid") == 0)
        #expect(home.errorMessage == nil)
    }

    @Test func aHomeLoadInFlightAtSignOutIsDropped() async throws {
        let home = HomeModel(library: library, database: try .temporary(), userID: session.userID)
        var widgetUpdates = 0
        home.onRecentlyPlayed = { _ in widgetUpdates += 1 }
        home.isSigningOut = { RecordingProtocol.count("music.invalid") > 0 }
        await home.load()
        #expect(RecordingProtocol.count("music.invalid") == 3)
        #expect(widgetUpdates == 0)
        #expect(home.shelves.isEmpty)
    }
}
