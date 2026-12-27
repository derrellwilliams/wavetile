import XCTest

/// Search tab checks: typing, and the ⋯ song menu.
/// Requires a signed-in session with a synced library, like the accessibility audits.
final class SearchTypingTests: XCTestCase {
    @MainActor func testSearchFieldAcceptsTyping() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-tab", "search"]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 10)

        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "No search field on the Search tab")
        field.tap()
        field.typeText("moon")

        XCTAssertEqual(field.value as? String, "moon")
    }

    /// A submitted search is listed while the field is empty, and tapping it searches again and puts the
    /// keyboard away. Uses a new search each run, and removes it after.
    @MainActor func testRecentSearchFillsTheField() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-tab", "search"]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 10)

        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let query = "ben\(Int.random(in: 1000...9999))"
        field.typeText(query + "\n")
        app.terminate()

        app.launch()
        let recent = app.buttons[query].firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 10), "The search isn't listed as recent")
        XCTAssertTrue(app.staticTexts["Recent Searches"].exists)
        app.searchFields.firstMatch.tap()
        recent.tap()
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, query)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "The keyboard covers the results")
        XCTAssertTrue(app.staticTexts["Recent Searches"].waitForNonExistence(timeout: 3), "Recent searches stay up with a search typed")

        app.searchFields.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(recent.waitForExistence(timeout: 3), "Clearing the field doesn't bring recent searches back")
        recent.swipeLeft()
        app.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(recent.waitForNonExistence(timeout: 3))
    }

    @MainActor func testSongMenuGoesToAlbum() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-tab", "search"]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 10)

        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("moon")

        let more = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'More for'")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), "No ⋯ button on song results")
        more.tap()

        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Go to Album"].exists)
        XCTAssertTrue(app.buttons["Go to Artist"].exists)

        app.buttons["Go to Album"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["trackRow"].firstMatch.waitForExistence(timeout: 5), "Album page didn't open")
    }
}
