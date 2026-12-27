import Foundation

/// The signed-in account's work that runs once however many windows are open (iPhone Duo can show
/// two): the stores' long-running loops and the widgets. The first window starts it; sign-out stops
/// it before the databases close, and starts it again when the sign-out fails.
///
/// What each window may ask for again on its own (a sync or refresh when stale) isn't here: the
/// stores share a run already in flight.
@MainActor
final class SessionWork {
    private let jobs: [@MainActor () async -> Void]
    private let makeWidgets: @MainActor () -> WidgetBridge
    private var tasks: [Task<Void, Never>] = []

    /// Made with the first window, not at launch: iOS also launches the app in the background,
    /// where there's nothing to tell the widgets.
    private(set) lazy var widgets = makeWidgets()

    init(jobs: [@MainActor () async -> Void], widgets: @escaping @MainActor () -> WidgetBridge) {
        self.jobs = jobs
        self.makeWidgets = widgets
    }

    var isRunning: Bool { !tasks.isEmpty }

    /// Does nothing while it's already running.
    func start() {
        guard !isRunning else { return }
        tasks = jobs.map { job in Task { await job() } }
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
    }
}
