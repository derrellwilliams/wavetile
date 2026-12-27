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
        var released = false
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
        await work.stop()
    }

    /// Making them is what resets a widget left on "playing" by a killed app, so it can't wait for
    /// the first song.
    @Test func startingMakesTheWidgetsOnce() async {
        let counter = Counter()
        let work = makeWork(counter)
        #expect(counter.widgetsMade == 0)
        work.start()
        work.start()
        _ = work.widgets
        #expect(counter.widgetsMade == 1)
        await work.stop()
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
        await work.stop()
        #expect(!work.isRunning)
        // Stopping waits for the jobs to return, so sign-out closes nothing still in use.
        #expect(counter.cancelled == 1)
        work.start()
        await settle { counter.started == 2 }
        #expect(counter.started == 2)
        #expect(work.isRunning)
        await work.stop()
    }

    /// A job that ignores cancellation can't hold up sign-out for long.
    @Test func stoppingGivesUpOnAStuckJob() async {
        let counter = Counter()
        let work = SessionWork(jobs: [{
            // Sleeps that end early on cancellation, until the test lets it go.
            while counter.cancelled == 0 { try? await Task.sleep(for: .milliseconds(20)) }
        }], widgets: { nil })
        work.start()
        let start = ContinuousClock.now
        await work.stop()
        let waited = ContinuousClock.now - start
        counter.cancelled = 1
        #expect(waited >= .seconds(2))
        #expect(waited < .seconds(10))
    }

    /// A failed sign-out restarts the work; a job stop gave up on mustn't then run twice.
    @Test func restartingWaitsForAStuckJob() async {
        let counter = Counter()
        let work = SessionWork(jobs: [{
            counter.started += 1
            while !counter.released { try? await Task.sleep(for: .milliseconds(20)) }
        }], widgets: { nil })
        work.start()
        await settle { counter.started == 1 }
        await work.stop()
        work.start()
        #expect(work.isRunning)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(counter.started == 1)
        counter.released = true
        await settle { counter.started == 2 }
        #expect(counter.started == 2)
        counter.released = false
        await work.stop()
        counter.released = true
    }
}
