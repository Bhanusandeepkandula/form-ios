import XCTest

/// Opens water from the Today card with demo data and keeps a screenshot of each state.
@MainActor
final class WaterScreensTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .light
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-tab", "today", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func snap(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Scrolls until the element can be tapped.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 6) -> Bool {
        _ = element.waitForExistence(timeout: 5)
        var tries = 0
        while !(element.exists && element.isHittable) && tries < swipes {
            app.swipeUp()
            tries += 1
        }
        return element.exists && element.isHittable
    }

    /// Today card → water sheet. Skips when the card is not on Today yet.
    private func openWater(_ app: XCUIApplication) throws {
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        let open = app.buttons["water.card.open"].firstMatch
        try XCTSkipUnless(reveal(open, in: app), "Water card is not on Today")
        snap("water-today-card", app)
        open.tap()
        XCTAssertTrue(app.buttons["water.add.250"].waitForExistence(timeout: 5))
        sleep(1)
    }

    func test01_WaterScreen() throws {
        let app = launch()
        try openWater(app)
        snap("water-screen", app)

        app.buttons["water.add.250"].tap()
        sleep(1)
        snap("water-screen-added", app)

        let chart = app.descendants(matching: .any)["water.chart"].firstMatch
        _ = reveal(chart, in: app)
        snap("water-history-week", app)
        let month = app.segmentedControls["water.period"].buttons["Month"]
        if month.waitForExistence(timeout: 2) {
            month.tap()
            sleep(1)
            snap("water-history-month", app)
        }

        app.swipeUp(); sleep(1)
        snap("water-entries", app)
        let entry = app.descendants(matching: .any)["water.entry"].firstMatch
        if entry.waitForExistence(timeout: 2), entry.isHittable {
            entry.swipeLeft()
            sleep(1)
            snap("water-entry-swipe", app)
        }
    }

    func test02_CustomAndGoalSheets() throws {
        let app = launch()
        try openWater(app)

        let custom = app.buttons["action.custom"].firstMatch
        XCTAssertTrue(reveal(custom, in: app))
        custom.tap()
        XCTAssertTrue(app.buttons["water.custom.add"].waitForExistence(timeout: 5))
        sleep(1)
        snap("water-custom", app)
        app.buttons["water.custom.add"].tap()
        sleep(1)

        let goal = app.buttons["action.goal"].firstMatch
        XCTAssertTrue(reveal(goal, in: app))
        goal.tap()
        XCTAssertTrue(app.buttons["water.goal.save"].waitForExistence(timeout: 5))
        sleep(1)
        snap("water-goal", app)
    }

    func test03_TodayCardQuickAdd() throws {
        let app = launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        let add = app.buttons["water.card.add"].firstMatch
        try XCTSkipUnless(reveal(add, in: app), "Water card is not on Today")
        add.tap()
        sleep(1)
        snap("water-today-card-added", app)
    }
}
