import Foundation
import Observation

/// What the person searched for, newest first, shown when the search field is empty. A query
/// counts once it's submitted or a result is opened or played, so half-typed text isn't kept.
/// Device-only (UserDefaults), and cleared on sign-out with the rest of the account's data.
@MainActor @Observable
final class RecentSearches {
    private static let key = "recentSearches"
    private static let limit = 10

    /// Posted on every change, so each open window's Search shows the same list (`reload`).
    static let didChange = Notification.Name("RecentSearchesDidChange")

    private(set) var queries: [String]

    init() {
        queries = Self.stored
    }

    /// Catches up with a change made in another window.
    func reload() {
        let stored = Self.stored
        if stored != queries { queries = stored }
    }

    private func save(_ updated: [String]) {
        queries = updated
        UserDefaults.standard.set(updated, forKey: Self.key)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// Changes start from what's stored: another window (iPhone Duo can show two) may have changed it since.
    private static var stored: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }

    /// Moves `query` to the top, replacing an earlier entry that differs only in case.
    func add(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        var updated = Self.stored.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        updated.insert(query, at: 0)
        save(Array(updated.prefix(Self.limit)))
    }

    func remove(_ query: String) {
        save(Self.stored.filter { $0 != query })
    }

    func clear() {
        save([])
    }

    static func clearStored() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
