import XCTest

/// Podcasts tab checks. Requires a signed-in session.
final class PodcastsTests: XCTestCase {
    /// Tapping the Podcasts tab at the top pulls the content down and refreshes; once the refresh
    /// is done the content must settle back, however quickly it finished.
    @MainActor func testTabTapRefreshSettles() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-tab", "podcasts", "-enablePodcasts"]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 10)

        let title = app.navigationBars.staticTexts["Podcasts"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8), "No Podcasts title")
        Thread.sleep(forTimeInterval: 3)
        let top = title.frame.minY

        for round in 1...6 {
            app.tabBars.buttons["Podcasts"].tap()
            let start = Date()
            var settled = 0
            while Date().timeIntervalSince(start) < 25, settled < 6 {
                let y = title.frame.minY
                settled = abs(y - top) <= 2 ? settled + 1 : 0
                Thread.sleep(forTimeInterval: 0.25)
            }
            if settled < 6 {
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.lifetime = .keepAlways
                add(shot)
            }
            XCTAssertGreaterThanOrEqual(settled, 6, "Round \(round): the content stayed pulled down")
        }
    }
}
