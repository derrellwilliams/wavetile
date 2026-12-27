import Testing
@testable import Features

/// Two windows (iPhone Duo) share one account: its work runs once, and sign-out can stop and restart it.
@MainActor
struct SessionWorkTests {
    private final class Counter {
        var started = 0
        var cancelled = 0
    }

    private func makeWork(_ counter: Counter) -> SessionWork {
        SessionWork(jobs: [{
            counter.started += 1
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)) }
            counter.cancelled += 1
        }], widgets: { fatalError("Not used here") })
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
