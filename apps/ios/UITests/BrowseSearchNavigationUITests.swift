import XCTest

/// Modern Browse's own search (Movies & TV, Anime): opening a result pushes its detail page once, and Back returns to
/// the results. Needs the network (Cinemeta, AniList), like the other Live UI tests.
final class BrowseSearchNavigationUITests: XCTestCase {
    @MainActor
    func testMoviesTVResultOpensDetailOnce() {
        run(mode: "moviesTV", query: "Batman")
    }

    @MainActor
    func testAnimeResultOpensDetailOnce() {
        run(mode: "anime", query: "Frieren")
    }

    @MainActor
    private func run(mode: String, query: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-uitest-media", "-uitest-media-mode", mode, "-uitest-browse-style", "modern",
            "-onboarding_completed", "YES", "-whats_new_last_seen", "2026-12-mpv",
        ]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.buttons["Allow"].waitForExistence(timeout: 5) {
            springboard.buttons["Allow"].tap()
        }
        let browse = app.tabBars.buttons["Browse"]
        XCTAssertTrue(browse.waitForExistence(timeout: 40))
        sleep(8)
        browse.tap()
        let field = app.descendants(matching: .any)["browse.modern.search"]
        if !field.waitForExistence(timeout: 10) {
            browse.tap()
        }
        _ = field.waitForExistence(timeout: 20)
        XCTAssertTrue(field.exists, "Modern Browse has no search field")
        field.tap()
        field.typeText(query + "\n")
        let searchBar = app.navigationBars["Search"]
        XCTAssertTrue(searchBar.waitForExistence(timeout: 15), "The search page didn't open")
        let result = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@ AND NOT (label BEGINSWITH 'Search')", query))
            .matching(NSPredicate(
                format: "elementType == %d OR elementType == %d",
                XCUIElement.ElementType.button.rawValue,
                XCUIElement.ElementType.cell.rawValue
            ))
            .firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 40), "No result for \(query)")
        result.tap()
        // The detail page must replace the search page right away (the bug left the search page up, reloaded).
        let left = NSPredicate(format: "exists == false")
        let gone = XCTNSPredicateExpectation(predicate: left, object: searchBar)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, "The result didn't open its page")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(searchBar.waitForExistence(timeout: 10), "Back didn't return to the results")
    }
}
