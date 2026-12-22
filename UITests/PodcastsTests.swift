import XCTest

/// Podcasts tab checks. Requires a signed-in session.
final class PodcastsTests: XCTestCase {
    /// Tapping the Podcasts tab at the top pulls the content down and refreshes; the content must
    /// settle back even when the refresh finishes before the pull-down animation does.
    /// `-instantRefresh` makes every refresh that fast, with no network.
    @MainActor func testTabTapRefreshSettles() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-tab", "podcasts", "-enablePodcasts", "-instantRefresh"]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 10)

        let title = app.navigationBars.staticTexts["Podcasts"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8), "No Podcasts title")
        Thread.sleep(forTimeInterval: 2)
        let top = title.frame.minY

        for round in 1...4 {
            app.tabBars.buttons["Podcasts"].tap()
            let refreshed = app.descendants(matching: .any)["podcasts-refreshed-\(round)"].firstMatch
            XCTAssertTrue(refreshed.waitForExistence(timeout: 5), "Round \(round): the tap didn't refresh")
            // Longer than the shortest refresh and its settling animation together.
            Thread.sleep(forTimeInterval: 2)
            XCTAssertEqual(title.frame.minY, top, accuracy: 2, "Round \(round): the content stayed pulled down")
        }
    }
}
