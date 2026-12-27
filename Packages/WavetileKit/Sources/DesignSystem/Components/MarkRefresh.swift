import SwiftUI
import UIKit

public extension View {
    /// Pull to refresh with the Wavetile mark instead of the system spinner.
    ///
    /// Keeps the system's pull mechanics (threshold, haptic, holding content down while
    /// refreshing) and only replaces what's drawn: the mark fades in and its edges slide around
    /// the frame as you pull, then it turns briskly until `action` finishes.
    ///
    /// Bumping `trigger` pulls the content down and refreshes as if the user had pulled, with the
    /// same mark (a tap on the selected tab uses this). It does nothing while a refresh is running.
    func markRefreshable(trigger: Int = 0, action: @escaping @Sendable () async -> Void) -> some View {
        modifier(MarkRefreshModifier(trigger: trigger, action: action))
    }
}

/// How far a `markRefreshable` screen is pulled and whether it's refreshing, for views that move
/// with the pull (Home's wave). The screen's content finds it in the environment.
@MainActor @Observable public final class RefreshPulse {
    /// The pull as a fraction of the distance that starts a refresh; past 1 when pulled further.
    public fileprivate(set) var progress: CGFloat = 0
    public fileprivate(set) var isRefreshing = false
}

public extension EnvironmentValues {
    /// The pull to refresh of the screen this view is on, if it has one.
    @Entry var refreshPulse: RefreshPulse? = nil
}

private struct MarkRefreshModifier: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let trigger: Int
    let action: @Sendable () async -> Void

    @State private var pull: CGFloat = 0
    @State private var pulse = RefreshPulse()
    @State private var refreshStart: Date?
    @State private var startTurn: Double = 0
    /// Where the mark stopped when the refresh finished; held while it fades so it doesn't jump
    /// back to the pull-driven pose. Cleared once the content has settled.
    @State private var endTurn: Double?
    /// The top inset at rest. The refresh control adds its own inset while refreshing; measuring
    /// from this keeps the mark from jumping up when it does.
    @State private var restingInset: CGFloat?
    /// The bottom of the compact navigation bar, in the window. A large title travels down with
    /// the content, so the pull opens its gap here, above the title, not above the content.
    @State private var barBottom: CGFloat?
    /// The indicator layer's top in the window (the screen's top: it ignores the safe area).
    /// `restingInset` and `barBottom` are measured from the window's top too.
    @State private var overlayTop: CGFloat = 0
    /// The system refresh control behind `refreshable`, found by `RefreshTrigger`.
    @State private var control = RefreshControlBox()
    /// The refresh control is holding the content down. Read from the control itself, not from
    /// `refreshStart`: SwiftUI can end the control early (a redraw cancels its task) while the
    /// action carries on, and the mark mustn't hang at the top or follow a scroll then.
    @State private var isHolding = false

    private static let size: CGFloat = 28
    /// About how far the system's refresh control is pulled before it starts a refresh.
    private static let threshold: CGFloat = 100
    /// Pull distance for one quarter turn while scrubbing (about three turns by the threshold).
    private static let pullPerTurn: CGFloat = 35
    /// Faster than the loading mark's cadence, so a refresh reads as busy.
    private static let move = 0.4, hold = 0.12
    /// The least time a refresh runs, one turn of the mark. A refresh started by `trigger` pulls the
    /// content down with a 0.3s animation; ending before that lands leaves the content stuck down.
    private static let shortestRefresh = move + hold

    init(trigger: Int, action: @escaping @Sendable () async -> Void) {
        self.trigger = trigger
        self.action = action
        Self.hideSystemSpinner
    }

    /// SwiftUI's `refreshable` is backed by `UIRefreshControl`; clear its tint so only the mark shows.
    private static let hideSystemSpinner: Void = {
        UIRefreshControl.appearance().tintColor = .clear
    }()

    func body(content: Content) -> some View {
        content
            .environment(\.refreshPulse, pulse)
            .onScrollGeometryChange(for: PullGeometry.self) { geometry in
                PullGeometry(offset: geometry.contentOffset.y, inset: geometry.contentInsets.top)
            } action: { _, position in
                let holding = control.isRefreshing ?? (refreshStart != nil)
                if isHolding != holding { isHolding = holding }
                // At rest with the control not holding the content down, the inset is the resting
                // one. Measured whenever that's so, so a resting inset that changed during a refresh
                // can't leave a pull that never returns to zero.
                if !holding, position.isAtRest || restingInset == nil { restingInset = position.inset }
                pull = max(0, -(position.offset + (restingInset ?? position.inset)))
                if pull == 0 { endTurn = nil }
                let progress = pull / Self.threshold
                if pulse.progress != progress { pulse.progress = progress }
            }
            .refreshable {
                endTurn = nil
                startTurn = scrubTurn
                let start = Date.now
                refreshStart = start
                pulse.isRefreshing = true
                // In its own task: SwiftUI cancels this one as soon as the screen redraws, which would
                // cut the action (and the shortest time) off.
                let action = action
                await Task {
                    async let shortest: Void? = try? Task.sleep(for: .seconds(Self.shortestRefresh))
                    await action()
                    _ = await shortest
                }.value
                pulse.isRefreshing = false
                endTurn = reduceMotion ? 0 : startTurn + turn(since: start, at: .now)
                refreshStart = nil
            }
            .overlay(alignment: .top) {
                indicator
                    .frame(maxHeight: .infinity, alignment: .top)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { overlayTop = $0 }
                    .ignoresSafeArea(edges: .top)
            }
            .background { RefreshTrigger(value: trigger, box: control) }
            .background {
                CompactBarProbe(isMeasuring: pull == 0 && refreshStart == nil) { bottom in
                    // A late measurement once a pull has begun would catch the bar mid-stretch.
                    guard pull == 0, refreshStart == nil else { return }
                    // Keeps the last measurement if the bar can't be found for a moment.
                    if let bottom { barBottom = bottom }
                }
            }
    }

    private var scrubTurn: Double {
        reduceMotion ? 0 : Double(pull / Self.pullPerTurn)
    }

    private func turn(since start: Date, at date: Date) -> Double {
        WavetileMark.turn(at: date.timeIntervalSince(start), move: Self.move, hold: Self.hold)
    }

    /// Grows in with the pull, from 60% to full size before the refresh threshold, so there's
    /// no jump when the refresh starts.
    private var pullScale: CGFloat {
        isHolding ? 1 : 0.6 + 0.4 * min(1, pull / 50)
    }

    private var indicator: some View {
        TimelineView(.animation(paused: refreshStart == nil || !isHolding || reduceMotion)) { context in
            let turn = refreshStart.map { startTurn + turn(since: $0, at: context.date) } ?? endTurn ?? scrubTurn
            Canvas { canvas, size in
                WavetileMark.draw(in: &canvas, size: size, turn: turn, color: theme.palette.accent)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .scaleEffect(pullScale)
        // Centered in the gap the pull opens under the bar (above the large title, if any).
        .offset(y: (barBottom ?? restingInset ?? 0) - overlayTop + max(0, pull / 2 - Self.size / 2))
        .opacity(isHolding ? 1 : min(1, Double(pull / 60)))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Starts the system refresh control (which SwiftUI's `refreshable` installs on the scroll view)
/// each time `value` changes: pulls the content down by the control's height, then fires it.
/// Also keeps that control's own spinner from being drawn, so only the mark shows.
private struct RefreshTrigger: UIViewRepresentable {
    let value: Int
    let box: RefreshControlBox

    final class Coordinator {
        var last: Int
        init(last: Int) { self.last = last }
    }

    /// Looks for the refresh control whenever it lands in a window or is laid out: SwiftUI can
    /// install the control after this view appears.
    final class Anchor: UIView {
        var box: RefreshControlBox?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.hideSystemSpinner() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            hideSystemSpinner()
        }

        /// The clear tint (`MarkRefreshModifier.hideSystemSpinner`) isn't enough: a refresh
        /// started from code draws the spinner in its default color. An empty mask hides
        /// whatever the control draws, and UIKit never resets it; the control still tracks the
        /// pull and holds the content down.
        @discardableResult
        func hideSystemSpinner() -> UIScrollView? {
            guard let scroll = RefreshTrigger.scrollView(near: self), let control = scroll.refreshControl
            else { return nil }
            box?.control = control
            control.tintColor = .clear
            if control.layer.mask == nil { control.layer.mask = CALayer() }
            return scroll
        }

        /// Pulls the content down by the control's height, then fires it.
        func beginRefreshing() {
            guard let scroll = hideSystemSpinner(), let control = scroll.refreshControl, !control.isRefreshing
            else { return }
            let top = -scroll.adjustedContentInset.top
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top - control.frame.height), animated: true)
            control.beginRefreshing()
            control.sendActions(for: .valueChanged)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(last: value) }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.box = box
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) {
        view.box = box
        let fire = context.coordinator.last != value
        context.coordinator.last = value
        DispatchQueue.main.async { [weak view] in
            if fire { view?.beginRefreshing() } else { view?.hideSystemSpinner() }
        }
    }

    /// The scroll view that has a refresh control, in this screen's view controller.
    fileprivate static func scrollView(near view: UIView) -> UIScrollView? {
        var responder: UIResponder? = view
        while let next = responder, !(next is UIViewController) { responder = next.next }
        guard let root = (responder as? UIViewController)?.view else { return nil }
        var queue = [root]
        while !queue.isEmpty {
            let next = queue.removeFirst()
            if let scroll = next as? UIScrollView, scroll.refreshControl != nil { return scroll }
            queue.append(contentsOf: next.subviews)
        }
        return nil
    }
}

/// Reports the bottom of the compact navigation bar this screen is in (in the window), or nil
/// outside a navigation stack. Only while `isMeasuring` (at rest).
private struct CompactBarProbe: UIViewRepresentable {
    let isMeasuring: Bool
    let report: (CGFloat?) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        guard isMeasuring else { return }
        let report = report
        // After layout, so the bar reflects this screen, and again shortly after: a bar can
        // finish laying out a moment after the screen first appears.
        for delay in [0, 0.3, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak view] in
                guard let view else { return }
                report(Self.compactBarBottom(near: view))
            }
        }
    }

    /// The bar's frame includes its large title, so its compact part is measured from its
    /// pieces: the compact row is the shallowest of them (the background reaches up under the
    /// status bar, so it's skipped; the large title sits below the row).
    private static func compactBarBottom(near view: UIView) -> CGFloat? {
        var responder: UIResponder? = view
        while let next = responder, !(next is UIViewController) { responder = next.next }
        guard let bar = (responder as? UIViewController)?.navigationController?.navigationBar,
              !bar.isHidden, let window = bar.window
        else { return nil }
        let rowBottom = bar.subviews
            .filter { !$0.isHidden && $0.frame.minY >= 0 && $0.frame.height > 0 }
            .map(\.frame.maxY)
            .min() ?? bar.bounds.height
        return bar.convert(CGPoint(x: 0, y: rowBottom), to: window).y
    }
}

/// The refresh control `RefreshTrigger` found, for reading whether it's refreshing.
@MainActor private final class RefreshControlBox {
    weak var control: UIRefreshControl?
    /// Nil until the control is found.
    var isRefreshing: Bool? { control?.isRefreshing }
}

private struct PullGeometry: Equatable {
    var offset: CGFloat
    var inset: CGFloat

    var isAtRest: Bool { abs(offset + inset) < 0.5 }
}
