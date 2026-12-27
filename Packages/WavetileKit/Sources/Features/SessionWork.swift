import Foundation
import Playback

/// The signed-in account's work that runs once however many windows are open (iPhone Duo can show
/// two): the stores' long-running loops and the widgets. The first window starts it; sign-out stops
/// it (and waits for it) before the databases close, and starts it again when the sign-out fails.
///
/// What each window may ask for again on its own (a sync or refresh when stale) isn't here: the
/// stores share a run already in flight.
@MainActor
final class SessionWork {
    private let jobs: [@MainActor () async -> Void]
    private let makeWidgets: @MainActor () -> WidgetBridge?
    private var tasks: [Task<Void, Never>] = []
    /// How many of the current run's jobs haven't returned yet (`stop` waits for them).
    private var unfinished: Counter?

    private final class Counter {
        var count: Int
        init(_ count: Int) { self.count = count }
    }

    /// Made when the first window starts the work, not at launch: iOS also launches the app in the
    /// background, where there's nothing to tell the widgets. Making it resets a widget left on
    /// "playing" by a killed app.
    private(set) lazy var widgets = makeWidgets()

    init(jobs: [@MainActor () async -> Void], widgets: @escaping @MainActor () -> WidgetBridge?) {
        self.jobs = jobs
        self.makeWidgets = widgets
    }

    var isRunning: Bool { !tasks.isEmpty }

    /// Does nothing while it's already running.
    func start() {
        guard !isRunning else { return }
        _ = widgets
        let unfinished = Counter(jobs.count)
        self.unfinished = unfinished
        tasks = jobs.map { job in
            Task {
                await job()
                unfinished.count -= 1
            }
        }
    }

    /// The last offline notice a window showed (`claim`).
    private var shownNotice: UUID?

    /// True for the first window to ask about this notice, so two open windows don't both show it.
    func claim(_ notice: AudioPlayer.OfflineNotice) -> Bool {
        guard shownNotice != notice.id else { return false }
        shownNotice = notice.id
        return true
    }

    /// Cancels the jobs and waits for them to return, so none is still reading or writing when
    /// sign-out closes the databases and deletes their files. One that ignores cancellation gets
    /// three seconds, so sign-out can't hang on it.
    func stop() async {
        tasks.forEach { $0.cancel() }
        tasks = []
        guard let unfinished else { return }
        self.unfinished = nil
        for _ in 0 ..< 300 where unfinished.count > 0 {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}
