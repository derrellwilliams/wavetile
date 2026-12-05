import Foundation
import Observation
import StoreKit
import SwiftUI

/// When to ask for an App Store rating: only someone who has clearly settled in, and only at a
/// quiet moment. Conservative on purpose, so it never greets a new listener or interrupts a task:
/// - at least 21 days since Wavetile first opened on this device (an update starts that clock
///   for people who installed before this existed);
/// - something listened to (`AudioPlayer.countsAsPlay`) on at least 7 different days;
/// - never twice for the same version, and at least 180 days since the last ask;
/// - the moment: a song or episode just finished (or was skipped past halfway) while Wavetile
///   has been open on screen for 2 minutes or more. Listening with the phone locked never asks.
/// iOS decides whether the sheet actually shows (at most three times a year, never in TestFlight,
/// and not at all when the person has turned In-App Ratings & Reviews off).
/// Device-only, and kept across sign-out: it's about the app, not the account.
@Observable
final class ReviewPrompt {
    static let minimumDaysSinceFirstUse = 21
    static let minimumListeningDays = 7
    static let minimumDaysBetweenAsks = 180
    static let minimumTimeOnScreen: TimeInterval = 120
    /// The pause after the moment before asking, so the sheet doesn't land on a tap.
    static let delay: Duration = .seconds(3)

    /// Set at the moment to ask; the view asks after `delay` if it's still set.
    private(set) var isDue = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let version: String
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var onScreenSince: Date?

    private enum Key {
        static let firstUse = "reviewPrompt.firstUse"
        static let listeningDays = "reviewPrompt.listeningDays"
        static let askedVersion = "reviewPrompt.askedVersion"
        static let askedAt = "reviewPrompt.askedAt"
    }

    init(
        defaults: UserDefaults = .standard,
        version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
        calendar: Calendar = .current,
        now: @escaping () -> Date = Date.init
    ) {
        self.defaults = defaults
        self.version = version
        self.calendar = calendar
        self.now = now
        if defaults.object(forKey: Key.firstUse) == nil { defaults.set(now(), forKey: Key.firstUse) }
    }

    func sceneBecameActive() {
        if onScreenSince == nil { onScreenSince = now() }
    }

    /// Inactive (Control Center, a call, the app switcher) counts as leaving: the clock restarts.
    func sceneLeftForeground() {
        onScreenSince = nil
        isDue = false
    }

    /// A song or episode counted as a play.
    func didListen() {
        recordListeningDay()
        guard !isDue, let onScreenSince,
              DebugFlags.askForReview || now().timeIntervalSince(onScreenSince) >= Self.minimumTimeOnScreen,
              isEligible else { return }
        isDue = true
    }

    func didAsk() {
        isDue = false
        defaults.set(version, forKey: Key.askedVersion)
        defaults.set(now(), forKey: Key.askedAt)
    }

    var isEligible: Bool {
        if DebugFlags.askForReview { return true }
        guard let firstUse = defaults.object(forKey: Key.firstUse) as? Date,
              days(from: firstUse) >= Self.minimumDaysSinceFirstUse,
              listeningDays.count >= Self.minimumListeningDays,
              defaults.string(forKey: Key.askedVersion) != version else { return false }
        if let askedAt = defaults.object(forKey: Key.askedAt) as? Date {
            return days(from: askedAt) >= Self.minimumDaysBetweenAsks
        }
        return true
    }

    /// Start-of-day dates with a play, most recent last; only enough are kept to pass the bar.
    private var listeningDays: [Date] {
        (defaults.array(forKey: Key.listeningDays) as? [Date]) ?? []
    }

    private func recordListeningDay() {
        let today = calendar.startOfDay(for: now())
        var listened = listeningDays
        guard !listened.contains(today) else { return }
        listened.append(today)
        defaults.set(Array(listened.suffix(Self.minimumListeningDays * 2)), forKey: Key.listeningDays)
    }

    private func days(from date: Date) -> Int {
        calendar.dateComponents([.day], from: date, to: now()).day ?? 0
    }
}

extension View {
    /// Asks for a rating when `prompt` says it's time (see `ReviewPrompt`), and tells it when the
    /// app is on screen. Attach once, to the signed-in root.
    func reviewPrompt(_ prompt: ReviewPrompt) -> some View {
        modifier(ReviewPromptModifier(prompt: prompt))
    }
}

private struct ReviewPromptModifier: ViewModifier {
    let prompt: ReviewPrompt
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { prompt.sceneBecameActive() } else { prompt.sceneLeftForeground() }
            }
            .task(id: prompt.isDue) {
                guard prompt.isDue, (try? await Task.sleep(for: ReviewPrompt.delay)) != nil,
                      prompt.isDue, scenePhase == .active else { return }
                prompt.didAsk()
                requestReview()
            }
    }
}
