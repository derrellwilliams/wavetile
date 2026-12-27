import Testing
@testable import Features
@testable import Playback

/// Two windows (iPhone Duo) share one account: its work runs once, and sign-out can stop and restart it.
@MainActor
struct SessionWorkTests {
    private final class Counter {
        var started = 0
        var cancelled = 0
        var widgetsMade = 0
    }

    private func makeWork(_ counter: Counter) -> SessionWork {
        SessionWork(jobs: [{
            counter.started += 1
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)) }
            counter.cancelled += 1
        }], widgets: { counter.widgetsMade += 1; return nil })
    }

    private func settle(until done: () -> Bool) async {
        for _ in 0 ..< 200 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func aSecondWindowStartsNothing() async {
        let counter = Counter()
        let work = makeWork(counter)
        work.start()
        work.start()
        await settle { counter.started > 0 }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(counter.started == 1)
        work.stop()
    }

    /// Making them is what resets a widget left on "playing" by a killed app, so it can't wait for
    /// the first song.
    @Test func startingMakesTheWidgetsOnce() {
        let counter = Counter()
        let work = makeWork(counter)
        #expect(counter.widgetsMade == 0)
        work.start()
        work.start()
        _ = work.widgets
        #expect(counter.widgetsMade == 1)
        work.stop()
    }

    @Test func oneWindowShowsEachOfflineNotice() {
        let work = makeWork(Counter())
        let first = AudioPlayer.OfflineNotice(), second = AudioPlayer.OfflineNotice()
        #expect(work.claim(first))
        #expect(!work.claim(first))
        #expect(work.claim(second))
    }

    @Test func stoppingCancelsAndAFailedSignOutStartsAgain() async {
        let counter = Counter()
        let work = makeWork(counter)
        work.start()
        await settle { counter.started == 1 }
        work.stop()
        #expect(!work.isRunning)
        await settle { counter.cancelled == 1 }
        #expect(counter.cancelled == 1)
        work.start()
        await settle { counter.started == 2 }
        #expect(counter.started == 2)
        #expect(work.isRunning)
        work.stop()
    }
}
