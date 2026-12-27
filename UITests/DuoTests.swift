import XCTest

/// iPhone Duo: every main screen on whichever display is in use, for looking through after a layout
/// change. Also runs on iPhone 17e, for the smallest screen; skipped on other iPhones, whose simulator
/// may hold a real account. Signs in to Jellyfin's public demo server when the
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
        let device = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? ""
        try XCTSkipUnless(["iPhone Duo", "iPhone 17e"].contains(device), "Needs the iPhone Duo or iPhone 17e simulator")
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

    /// `variant` names the captures of a tour with `extra` launch arguments.
    @MainActor private func tour(only names: Set<String>? = nil, variant: String = "", extra: [String] = []) {
        for screen in Self.screens where names?.contains(screen.name) ?? true {
            let app = launch(screen.arguments + extra)
            capture(app, screen.name + variant)
            app.terminate()
        }
    }

    @MainActor func testEpisodePage() throws {
        let settings = launch(["-openSettings"])
        try XCTSkipUnless(settings.staticTexts["demo.jellyfin.org"].exists, "Only on the demo account")
        settings.terminate()
        capture(launch(Self.episode), "episode")
    }

    /// Signs out with music playing, relaunches to see that it stuck, and signs back in to a synced
    /// library, twice: sign-out stops the account's work and sign-in has to start it again.
    @MainActor func testSignOutAndBackIn() throws {
        for _ in 0..<2 {
            let app = launch(["-openFirstAlbum", "-autoplay", "-openSettings"])
            try XCTSkipUnless(app.staticTexts["demo.jellyfin.org"].exists, "Only on the demo account")
            let row = app.buttons["Sign Out"].firstMatch
            let window = app.windows.firstMatch
            for _ in 0..<8 where !row.exists || !row.isHittable {
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8))
                    .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2)))
            }
            row.tap()
            Thread.sleep(forTimeInterval: 1)
            // The dialog's button, over the row it came from.
            let buttons = app.buttons.matching(identifier: "Sign Out")
            buttons.element(boundBy: buttons.count - 1).tap()
            XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 15), "Still signed in")
            XCTAssertFalse(app.alerts.firstMatch.exists)
            app.terminate()

            let relaunched = XCUIApplication()
            relaunched.launchArguments = ["-tab", "music", "-openSection", "albums"]
            relaunched.launch()
            XCTAssertTrue(relaunched.buttons["Continue"].waitForExistence(timeout: 10), "Signed in again after a relaunch")
            signInIfNeeded(relaunched)
            relaunched.terminate()
            let signedIn = launch(["-tab", "music", "-openSection", "albums"])
            XCTAssertTrue(signedIn.staticTexts["Nemesis"].firstMatch.waitForExistence(timeout: 20), "No library after signing in")
            signedIn.terminate()
        }
    }

    /// The layout grid, its column count and the bar's side, drawn over the screens that use it most.
    @MainActor func testGridOverlay() {
        tour(only: ["home", "albums", "album", "player"], variant: "-grid", extra: ["-gridOverlay"])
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
            tapTab(app, tab)
            Thread.sleep(forTimeInterval: 1.5)
        }
    }

    /// A tab, not a same-named button on the page (Search's Music and Podcasts scopes). On an iPhone,
    /// Search focuses its field and the keyboard collapses the tab bar to one button: its Close
    /// brings the tabs back first. In a side bar there's no tab bar to query, so any button will do.
    @MainActor private func tapTab(_ app: XCUIApplication, _ name: String) {
        let close = app.buttons["Close"].firstMatch
        if app.keyboards.firstMatch.exists, close.exists {
            close.tap()
            _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 3)
        }
        let inTabBar = app.tabBars.buttons[name].firstMatch
        (inTabBar.waitForExistence(timeout: 2) ? inTabBar : app.buttons[name].firstMatch).tap()
    }

    @MainActor func testTour() {
        tour()
    }

    /// For this launch only: the saved theme and the simulator's text size stay as they are.
    @MainActor func testTourLight() {
        tour(variant: "-light", extra: ["-themeID", "light"])
    }

    @MainActor func testTourLargestText() {
        let extra = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        tour(variant: "-xxxl", extra: extra)
    }

    /// Both settings screens at the largest text size, scrolled to the end: their rows run well past one screen.
    @MainActor func testSettingsLargestText() {
        let extra = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        let drawer = launch(["-openSettings"] + extra)
        // One name each for VoiceOver: "Server, …", not "Server, Server, …".
        let doubled = NSPredicate(format: "label BEGINSWITH 'Server, Server' OR label BEGINSWITH 'Sign Out, '")
        XCTAssertFalse(drawer.descendants(matching: .any).matching(doubled).firstMatch.exists)
        page(drawer, "settings", pages: 5)
        drawer.terminate()

        let podcasts = launch(["-tab", "podcasts", "-enablePodcasts"] + extra)
        let gear = podcasts.buttons["Podcast Settings"].firstMatch
        // In a side bar that's out of room it's in the overflow menu.
        if !gear.exists || !gear.isHittable { podcasts.buttons["More"].firstMatch.tap() }
        XCTAssertTrue(gear.waitForExistence(timeout: 5))
        gear.tap()
        Thread.sleep(forTimeInterval: 2)
        page(podcasts, "podcast-settings", pages: 6)
    }

    @MainActor private func page(_ app: XCUIApplication, _ name: String, pages: Int) {
        let window = app.windows.firstMatch
        for page in 0..<pages {
            capture(app, "\(name)-xxxl-\(page)")
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.2)))
            Thread.sleep(forTimeInterval: 1)
        }
    }
}
