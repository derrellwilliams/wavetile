import Foundation
import Testing
@testable import Features

/// The rating prompt waits for a settled listener and a quiet moment, and asks once per version.
@Suite struct ReviewPromptTests {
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

    private func freshDefaults() -> UserDefaults {
        let name = "ReviewPromptTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// Listens once a day for `days` days, with the app in the background.
    private func listenDaily(_ prompt: ReviewPrompt, _ clock: Clock, days: Int) {
        for _ in 0..<days {
            prompt.didListen()
            clock.advance(days: 1)
        }
    }

    @Test func newListenerIsNeverAsked() {
        let clock = Clock(), prompt = makePrompt(clock, defaults: freshDefaults())
        prompt.sceneBecameActive()
        clock.advance(seconds: 600)
        prompt.didListen()
        #expect(!prompt.isDue)
    }

    @Test func settledListenerIsAskedAtAQuietMomentOnScreen() {
        let clock = Clock(), prompt = makePrompt(clock, defaults: freshDefaults())
        listenDaily(prompt, clock, days: 21)
        #expect(prompt.isEligible)
        // In the background (phone locked): no ask.
        prompt.didListen()
        #expect(!prompt.isDue)
        // Just opened: too soon.
        prompt.sceneBecameActive()
        clock.advance(seconds: 30)
        prompt.didListen()
        #expect(!prompt.isDue)
        // Two minutes on screen, then a song ends.
        clock.advance(seconds: 120)
        prompt.didListen()
        #expect(prompt.isDue)
        // Leaving the app cancels it.
        prompt.sceneLeftForeground()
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
}
