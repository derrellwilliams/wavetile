import Foundation
import Testing
@testable import Features

/// Two windows (iPhone Duo) each have their own Search page over one stored list.
@MainActor
@Suite(.serialized)
struct RecentSearchesTests {
    init() { RecentSearches.clearStored() }

    @Test func aChangeInOneWindowReachesTheOther() async {
        defer { RecentSearches.clearStored() }
        let first = RecentSearches(), second = RecentSearches()
        first.add("moon")
        first.add("sun")
        second.reload()
        #expect(second.queries == ["sun", "moon"])
        second.remove("moon")
        first.reload()
        #expect(first.queries == ["sun"])
        second.clear()
        first.reload()
        #expect(first.queries.isEmpty)
    }

    @Test func eachChangeIsAnnounced() {
        defer { RecentSearches.clearStored() }
        nonisolated(unsafe) var posts = 0
        let token = NotificationCenter.default.addObserver(forName: RecentSearches.didChange, object: nil, queue: nil) { _ in posts += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        let recents = RecentSearches()
        recents.add("moon")
        recents.remove("moon")
        recents.clear()
        recents.reload()
        #expect(posts == 3)
    }
}
