import Foundation
import Testing
@testable import Features

/// The rating prompt waits for a settled listener and a quiet moment, and asks once per version.
@Suite final class ReviewPromptTests {
    deinit {
        for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
    }

    /// A clock the test moves by hand.
    final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        func advance(days: Int = 0, seconds: TimeInterval = 0) { now += TimeInterval(days) * 86_400 + seconds }
    }

    private func makePrompt(_ clock: Clock, defaults: UserDefaults, version: String = "1.0.3") -> ReviewPrompt {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return ReviewPrompt(defaults: defaults, version: version, calendar: calendar, now: { clock.now })
    }

    private let window = UUID()

    /// Suites made by this test, removed when it ends so runs leave nothing behind.
    private var suites: [String] = []

    private func freshDefaults() -> UserDefaults {
        let name = "ReviewPromptTests.\(UUID().uuidString)"
        suites.append(name)
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// Two minutes on screen, so only the rule under test decides.
    private func settle(_ prompt: ReviewPrompt, _ clock: Clock) {
        prompt.windowBecameActive(window)
        clock.advance(seconds: ReviewPrompt.minimumTimeOnScreen)
    }

    /// Listens once a day for `days` days, with the app in the background.
    private func listenDaily(_ prompt: ReviewPrompt, _ clock: Clock, days: Int) {
        for _ in 0..<days {
            prompt.didListen(finished: true)
            clock.advance(days: 1)
        }
    }

    @Test func newListenerIsNeverAsked() {
        let clock = Clock(), prompt = makePrompt(clock, defaults: freshDefaults())
        prompt.windowBecameActive(window)
        clock.advance(seconds: 600)
        prompt.didListen(finished: true)
        #expect(!prompt.isDue)
    }

    @Test func settledListenerIsAskedAtAQuietMomentOnScreen() {
        let clock = Clock(), prompt = makePrompt(clock, defaults: freshDefaults())
        listenDaily(prompt, clock, days: 21)
        #expect(prompt.isEligible)
        // In the background (phone locked): no ask.
        prompt.didListen(finished: true)
        #expect(!prompt.isDue)
        // Just opened: too soon.
        prompt.windowBecameActive(window)
        clock.advance(seconds: 30)
        prompt.didListen(finished: true)
        #expect(!prompt.isDue)
        // Two minutes on screen, then a song ends.
        clock.advance(seconds: 120)
        prompt.didListen(finished: true)
        #expect(prompt.isDue)
        // Leaving the app cancels it.
        prompt.windowLeft(window)
        #expect(!prompt.isDue)
    }

    /// Two windows (iPhone Duo): only the last one leaving counts as leaving the app.
    @Test func theClockRunsWhileAnyWindowIsOnScreen() {
        let clock = Clock(), prompt = makePrompt(clock, defaults: freshDefaults())
        listenDaily(prompt, clock, days: 21)
        let second = UUID()
        prompt.windowBecameActive(window)
        prompt.windowBecameActive(second)
        clock.advance(seconds: ReviewPrompt.minimumTimeOnScreen)
        prompt.windowLeft(window)
        prompt.didListen(finished: true)
        #expect(prompt.isDue)
        prompt.windowLeft(second)
        #expect(!prompt.isDue)
        // Back again: the two minutes start over.
        prompt.windowBecameActive(window)
        prompt.didListen(finished: true)
        #expect(!prompt.isDue)
    }

    @Test func fewListeningDaysAreNotEnough() {
        let clock = Clock(), prompt = makePrompt(clock, defaults: freshDefaults())
        listenDaily(prompt, clock, days: 6)
        clock.advance(days: 30)
        #expect(!prompt.isEligible)
    }

    @Test func asksOncePerVersionAndHalfAYearApart() {
        let clock = Clock(), defaults = freshDefaults()
        let prompt = makePrompt(clock, defaults: defaults)
        listenDaily(prompt, clock, days: 21)
        prompt.didAsk()
        #expect(!prompt.isEligible)
        // A new version a month later: still too soon.
        clock.advance(days: 30)
        let update = makePrompt(clock, defaults: defaults, version: "1.1")
        #expect(!update.isEligible)
        clock.advance(days: 150)
        #expect(update.isEligible)
    }

    @Test func firstUseIsKeptAcrossLaunches() {
        let clock = Clock(), defaults = freshDefaults()
        let first = makePrompt(clock, defaults: defaults)
        listenDaily(first, clock, days: 21)
        // A relaunch must not restart the 21-day clock.
        let relaunched = makePrompt(clock, defaults: defaults)
        #expect(relaunched.isEligible)
    }

    @Test func skippedOrStoppedPlaysCountTheDayButNeverAsk() {
        let clock = Clock(), prompt = makePrompt(clock, defaults: freshDefaults())
        // Seven listening days from skips alone pass the bar…
        for _ in 0..<21 {
            prompt.didListen(finished: false)
            clock.advance(days: 1)
        }
        #expect(prompt.isEligible)
        // …but a skip, a replaced queue or a stop is never the moment.
        settle(prompt, clock)
        prompt.didListen(finished: false)
        #expect(!prompt.isDue)
        prompt.didListen(finished: true)
        #expect(prompt.isDue)
    }

    @Test func cancelDropsAPendingAskWithoutUsingIt() {
        let clock = Clock(), prompt = makePrompt(clock, defaults: freshDefaults())
        listenDaily(prompt, clock, days: 21)
        settle(prompt, clock)
        prompt.didListen(finished: true)
        #expect(prompt.isDue)
        prompt.cancel() // sign-out
        #expect(!prompt.isDue)
        #expect(prompt.isEligible)
    }

    @Test func aTimeZoneChangeDoesNotCountADayTwice() {
        // The clock starts at 08:00 UTC: 03:00 in New York and 08:00 in London, the same date.
        let clock = Clock(), defaults = freshDefaults()
        func prompt(in zone: String) -> ReviewPrompt {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone)!
            return ReviewPrompt(defaults: defaults, version: "1.0.3", calendar: calendar, now: { clock.now })
        }
        let newYork = prompt(in: "America/New_York")
        for _ in 0..<5 {
            newYork.didListen(finished: false)
            clock.advance(days: 1)
        }
        // Day six: a play in New York, then one in London an hour later, still the same date.
        newYork.didListen(finished: false)
        clock.advance(seconds: 3_600)
        let london = prompt(in: "Europe/London")
        london.didListen(finished: false)
        clock.advance(days: 30)
        // Six listening days, not seven.
        #expect(!london.isEligible)
    }
}
