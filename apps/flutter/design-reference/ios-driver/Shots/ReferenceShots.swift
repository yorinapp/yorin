import XCTest

/// Reference screenshots of the native iPhone app for the Flutter rewrite (apps/flutter/design-reference/README.md).
///
/// Drives the installed app by bundle id (`SHOT_APP`, default app.yorin.ios) on its debug-only seeds (`-uitest-*`
/// launch arguments, no personal data) and writes `<SHOT_DIR>/<name>-<SHOT_SUFFIX>.png`. With `SHOT_DUMP` set, also
/// writes each screen's accessibility tree next to it (`<name>.txt` in that folder), for fixing the taps.
/// Pass the variables to xcodebuild with the `TEST_RUNNER_` prefix. Steps that can't find their element are skipped,
/// so one missing screen never stops the rest.
final class ReferenceShots: XCTestCase {
    private var env: [String: String] {
        ProcessInfo.processInfo.environment
    }

    private var directory: URL {
        URL(fileURLWithPath: env["SHOT_DIR"] ?? NSTemporaryDirectory())
    }

    private var suffix: String {
        env["SHOT_SUFFIX"] ?? "light"
    }

    private var bundleID: String {
        env["SHOT_APP"] ?? "app.yorin.ios"
    }

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: - Scenarios

    /// Manga mode on the library seed and the Pepper&Carrot demo sources: every tab root, the mode switch, Browse, a
    /// source listing, a title's page, and Settings with its sub-pages.
    @MainActor
    func test1Manga() {
        let app = launch(["-uitest-libnav-seed", "-uitest-browse"])
        // The Browse seed switches to Browse once its sources are installed.
        _ = app.tabBars.buttons["Browse"].waitForExistence(timeout: 30)
        sleep(8)
        tab(app, "Browse")
        sleep(4)
        shot(app, "browse")

        tab(app, "Library")
        sleep(4)
        shot(app, "library-manga")

        tab(app, "Recents")
        sleep(3)
        shot(app, "recents")

        tab(app, "Search")
        sleep(3)
        shot(app, "search")

        // The mode menu last: a menu still closing swallows the next tab tap.
        tab(app, "Library")
        sleep(2)
        if tapFirst(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mode,'"))) {
            sleep(2)
            shot(app, "mode-switch")
            dismissMenu(app)
        }

        tab(app, "Settings")
        sleep(3)
        shot(app, "settings")
        for (label, name) in [
            ("Appearance", "settings-appearance"), ("Library", "settings-library"), ("Reader", "settings-reader"),
            ("Backup and restore", "settings-backup"), ("Sources", "settings-sources"), ("Modes", "settings-modes"),
        ] {
            if openSetting(app, label) {
                sleep(2)
                shot(app, name)
                back(app)
                sleep(1)
            }
        }

        // A source's listing and a title's page.
        tab(app, "Browse")
        sleep(2)
        let source = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Pepper'")).firstMatch
        if source.waitForExistence(timeout: 10) {
            source.tap()
            sleep(8)
            shot(app, "browse-source")
            let cover = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS[c] 'Potion'")).firstMatch
            if cover.waitForExistence(timeout: 10) {
                cover.tap()
                sleep(6)
                shot(app, "manga-details")
            }
        }
    }

    /// The library in Anime mode on the bundled demo source, and an anime's page.
    @MainActor
    func test2Anime() {
        let app = launch(["-uitest-media"])
        // Long enough for the launch refresh's "new episodes" banners to go away.
        sleep(20)
        tab(app, "Library")
        sleep(3)
        shot(app, "library-anime")
        tab(app, "Browse")
        sleep(4)
        shot(app, "browse-anime")
    }

    @MainActor
    func test3AnimeDetail() {
        let app = launch(["-uitest-media-detail"])
        sleep(22)
        shot(app, "anime-details")
    }

    /// Movies & TV: the library (empty on a fresh install) and Browse › Discover.
    @MainActor
    func test4MoviesTV() {
        let app = launch(["-uitest-tv"])
        sleep(12)
        shot(app, "browse-moviestv")
        tab(app, "Library")
        sleep(3)
        shot(app, "library-moviestv")
    }

    /// Novels on its seed (a web novel and books).
    @MainActor
    func test5Novels() {
        let app = launch(["-uitest-novels", "-uitest-novels-seed", "-uitest-novels-tab", "library"])
        sleep(10)
        shot(app, "library-novels")
    }

    /// The reader on the generated local manga: long strip (webtoon) and paged, without and with the menu.
    @MainActor
    func test6ReaderWebtoon() {
        let app = launch(["-uitest-strip-seed"])
        sleep(10)
        shot(app, "reader-webtoon")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(2)
        shot(app, "reader-webtoon-menu")
    }

    @MainActor
    func test7ReaderPaged() {
        let app = launch(["-uitest-strip-seed", "-uitest-paged"])
        sleep(10)
        shot(app, "reader-paged")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(2)
        shot(app, "reader-paged-menu")
        // Back from the reader lands on the local manga's page.
        let close = app.buttons.matching(NSPredicate(format: "label IN {'Close', 'Back', 'Done'}")).firstMatch
        if close.waitForExistence(timeout: 3) {
            close.tap()
            sleep(3)
            shot(app, "manga-details-local")
        }
    }

    /// The video player on its bundled local fixtures (no network).
    @MainActor
    func test8Player() {
        let app = launch(["-uitest-player"])
        sleep(5)
        shot(app, "player")
        // On the video, which shows its controls.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.13)).tap()
        sleep(1)
        shot(app, "player-controls")
    }

    // MARK: - Helpers

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = arguments + [
            "-uitest-reset", "-skip-notification-prompt", "-onboarding_completed", "YES",
        ]
        app.launch()
        return app
    }

    private func tab(_ app: XCUIApplication, _ title: String) {
        let button = app.tabBars.buttons[title].firstMatch
        if button.waitForExistence(timeout: 5) {
            // Retried: a tap while a menu or sheet is closing only dismisses it.
            for _ in 0 ..< 3 {
                button.tap()
                sleep(1)
                if button.isSelected { break }
            }
        } else {
            let any = app.buttons[title].firstMatch
            if any.waitForExistence(timeout: 2) { any.tap() }
        }
    }

    @discardableResult
    private func tapFirst(_ query: XCUIElementQuery) -> Bool {
        let element = query.firstMatch
        guard element.waitForExistence(timeout: 5) else { return false }
        element.tap()
        return true
    }

    private func dismissMenu(_ app: XCUIApplication) {
        // Outside the menu, below the toolbar: the tap only closes the menu.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.22)).tap()
        sleep(2)
    }

    /// Taps a row of the Settings list by its title, scrolling down to it if needed.
    private func openSetting(_ app: XCUIApplication, _ title: String) -> Bool {
        let list = app.collectionViews.firstMatch
        let row = list.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title + ","))
            .firstMatch
        // Down the list, then back up (the previous row may have left it scrolled).
        for step in 0 ..< 14 {
            if row.exists, row.isHittable {
                row.tap()
                return true
            }
            if step < 6 { list.swipeUp(velocity: .slow) } else { list.swipeDown(velocity: .slow) }
        }
        dump(app, "missing-setting-\(title)")
        return false
    }

    private func back(_ app: XCUIApplication) {
        let button = app.navigationBars.buttons.firstMatch
        if button.exists {
            button.tap()
        }
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: directory.appendingPathComponent("\(name)-\(suffix).png"))
        dump(app, name)
    }

    private func dump(_ app: XCUIApplication, _ name: String) {
        guard let path = env["SHOT_DUMP"], !path.isEmpty else { return }
        let folder = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? app.debugDescription.write(to: folder.appendingPathComponent("\(name).txt"), atomically: true,
                                        encoding: .utf8)
    }
}
