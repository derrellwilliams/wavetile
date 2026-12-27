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
/// - the moment: a song or episode just played to its end on its own (not skipped, replaced or
///   stopped) while Wavetile has been open on screen for 2 minutes or more, with no sheet or
///   cover up and no CarPlay connected. Listening with the phone locked never asks.
/// iOS decides whether the sheet actually shows (at most three times a year, never in TestFlight,
/// and not at all when the person has turned In-App Ratings & Reviews off). An ask iOS didn't
/// show still counts as asked: deliberately, so a silent ask never turns into asking again soon.
/// Device-only, and kept across sign-out: it's about the app, not the account (sign-out only
/// cancels a pending ask).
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
    /// The windows on screen now (iPhone Duo can show two): the clock stops when the last one leaves.
    @ObservationIgnored private var activeWindows: Set<UUID> = []

    private enum Key {
        static let firstUse = "reviewPrompt.firstUse"
        static let listeningDays = "reviewPrompt.listeningDayKeys"
        static let askedVersion = "reviewPrompt.askedVersion"
        static let askedAt = "reviewPrompt.askedAt"
    }

    init(
        defaults: UserDefaults = .standard,
        version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = Date.init
    ) {
        self.defaults = defaults
        self.version = version
        self.calendar = calendar
        self.now = now
        if defaults.object(forKey: Key.firstUse) == nil { defaults.set(now(), forKey: Key.firstUse) }
    }

    func windowBecameActive(_ window: UUID) {
        activeWindows.insert(window)
        if onScreenSince == nil { onScreenSince = now() }
    }

    /// Inactive (Control Center, a call, the app switcher) counts as leaving: with no other window
    /// on screen, the clock restarts.
    func windowLeft(_ window: UUID) {
        activeWindows.remove(window)
        if activeWindows.isEmpty { restartClock() }
    }

    /// Signed out: the next account's time on screen starts at its own sign-in.
    func signedOut() {
        activeWindows = []
        restartClock()
    }

    private func restartClock() {
        onScreenSince = nil
        isDue = false
    }

    /// A song or episode counted as a play (`AudioPlayer.countsAsPlay`); any counted play marks a
    /// listening day, but only one that `finished` on its own is a moment to ask.
    func didListen(finished: Bool) {
        recordListeningDay()
        guard finished, !isDue, let onScreenSince,
              DebugFlags.askForReview || now().timeIntervalSince(onScreenSince) >= Self.minimumTimeOnScreen,
              isEligible else { return }
        isDue = true
    }

    /// Drops a pending ask without asking (sign-out, or the moment turned out to be busy).
    func cancel() {
        isDue = false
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

    /// Calendar days with a play ("2026-12-05", in the local calendar), most recent last; only
    /// enough are kept to pass the bar. Day keys, not dates: after a time-zone change the same
    /// day starts at a different instant and would count twice.
    private var listeningDays: [String] {
        (defaults.array(forKey: Key.listeningDays) as? [String]) ?? []
    }

    private func recordListeningDay() {
        let day = calendar.dateComponents([.year, .month, .day], from: now())
        let today = String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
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
    /// Names this window to `prompt`.
    @State private var window = UUID()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { prompt.windowBecameActive(window) } else { prompt.windowLeft(window) }
            }
            // The window closed: its scene changes stop arriving. (Sign-out restarts the clock itself.)
            .onDisappear { prompt.windowLeft(window) }
            .task(id: prompt.isDue) {
                guard prompt.isDue, (try? await Task.sleep(for: ReviewPrompt.delay)) != nil,
                      prompt.isDue, scenePhase == .active else { return }
                // Busy after all (a sheet or cover is up, or the phone is driving CarPlay):
                // wait for the next moment rather than interrupt.
                guard !ReviewPromptModifier.isBusy else { return prompt.cancel() }
                prompt.didAsk()
                requestReview()
            }
    }

    /// A CarPlay scene is connected, or something is presented over the app's root.
    static var isBusy: Bool {
        let scenes = UIApplication.shared.connectedScenes
        if scenes.contains(where: { $0.session.role == .carTemplateApplication }) { return true }
        return scenes.lazy.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .contains { $0.isKeyWindow && $0.rootViewController?.presentedViewController != nil }
    }
}
