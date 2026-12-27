import XCTest

/// iPhone Duo: every main screen on whichever display is in use, for looking through after a layout
/// change. Skipped on iPhones without a hinge. Signs in to Jellyfin's public demo server when the
/// simulator has no session, so it runs on a fresh Duo.
///
/// Tests can't fold the iOS 27.1 simulator ("Setting hinge angle is unsupported on this device"):
/// pick the pose with Device Hub's buttons first; it stays that way between runs. Setting
/// `XCUIDevice.orientation` doesn't rotate the inner display either, so rotate it there too.
///
/// XCTest's screenshots of the inner display are black: while a test runs, take them with
/// `simctl io <device> screenshot --display=3`.
final class DuoTests: XCTestCase {
    private static let screens: [(name: String, arguments: [String])] = [
        ("home", ["-enablePodcasts"]),
        ("music", ["-tab", "music"]),
        ("albums", ["-tab", "music", "-openSection", "albums"]),
        ("songs", ["-tab", "music", "-openSection", "songs"]),
        ("podcasts", ["-tab", "podcasts", "-enablePodcasts"]),
        ("downloaded", ["-tab", "downloaded"]),
        ("search", ["-tab", "search"]),
        ("album", ["-openFirstAlbum"]),
        ("artist", ["-openFirstAlbum", "-openArtist"]),
        ("settings", ["-openSettings"]),
        ("signin", ["-showSignIn"]),
        ("player", ["-openFirstAlbum", "-autoplay", "-openNowPlaying"]),
        ("miniplayer", ["-openFirstAlbum", "-autoplay"]),
    ]

    /// Follows a show, which is saved to the account: only ever on the demo server's.
    private static let episode = ["-tab", "podcasts", "-enablePodcasts", "-followFeed", "https://feeds.npr.org/510289/podcast.xml", "-openLatestEpisode"]

    @MainActor override func setUp() async throws {
        guard #available(iOS 27.1, *), XCUIDevice.shared.hinge != nil else { throw XCTSkip("Needs iPhone Duo") }
    }

    @MainActor private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        if !arguments.contains("-showSignIn") { signInIfNeeded(app) }
        Thread.sleep(forTimeInterval: 4)
        return app
    }

    @MainActor private func signInIfNeeded(_ app: XCUIApplication) {
        guard app.buttons["Continue"].waitForExistence(timeout: 2) else { return }
        app.textFields.firstMatch.tap()
        app.typeText("https://demo.jellyfin.org/stable\n")
        let password = app.buttons["Sign in with password instead"].firstMatch
        if password.waitForExistence(timeout: 20) { password.tap() }
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 10))
        app.textFields.firstMatch.tap()
        app.typeText("demo")
        app.buttons["Sign In"].firstMatch.tap()
        // The first library sync.
        Thread.sleep(forTimeInterval: 25)
    }

    /// Named for the window it was taken in, so runs in different poses don't mix.
    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let size = app.windows.firstMatch.frame.size
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "\(Int(size.width))x\(Int(size.height))-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor private func tour(only names: Set<String>? = nil, grid: Bool = false) {
        for screen in Self.screens where names?.contains(screen.name) ?? true {
            let app = launch(screen.arguments + (grid ? ["-gridOverlay"] : []))
            capture(app, screen.name + (grid ? "-grid" : ""))
            app.terminate()
        }
    }

    @MainActor func testEpisodePage() throws {
        let settings = launch(["-openSettings"])
        try XCTSkipUnless(settings.staticTexts["demo.jellyfin.org"].exists, "Only on the demo account")
        settings.terminate()
        capture(launch(Self.episode), "episode")
    }

    /// The layout grid, its column count and the bar's side, drawn over the screens that use it most.
    @MainActor func testGridOverlay() {
        tour(only: ["home", "albums", "album", "player"], grid: true)
    }

    /// Holds a pull to refresh on Home and Music so the mark's place under the bar can be seen: take
    /// screenshots with `simctl io` while it runs.
    @MainActor func testPullToRefresh() {
        for tab in ["home", "music"] {
            let app = launch(["-tab", tab])
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)),
                       withVelocity: .slow, thenHoldForDuration: 12)
            app.terminate()
        }
    }

    /// Opens and closes the drawer, then goes through the tabs: record it with `simctl io … recordVideo`
    /// and step through the frames, for bar buttons that flash or change sides.
    /// The mini player is up, because it shares the bottom edge with Search's field.
    @MainActor func testDrawerAndTabs() {
        let app = launch(["-enablePodcasts", "-openFirstAlbum", "-autoplay"])
        capture(app, "drawer-and-tabs")
        app.buttons["Home"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        for _ in 0..<2 {
            app.buttons["Profile and Settings"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 1)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 1)
        }
        for tab in ["Search", "Home", "Podcasts", "Downloads", "Music", "Search", "Music"] {
            app.buttons[tab].firstMatch.tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
    }

    @MainActor func testTour() {
        tour()
    }
}
