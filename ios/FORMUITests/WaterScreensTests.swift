import XCTest

/// Opens water from Today's quick action with demo data and keeps a screenshot of each state.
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

    /// Today's Water quick action → water sheet.
    private func openWater(_ app: XCUIApplication) throws {
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        let open = app.buttons["action.water"].firstMatch
        XCTAssertTrue(reveal(open, in: app), "Water quick action not found")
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

    /// The water page of Today's hero carousel adds 250 ml without opening the sheet.
    func test03_TodayPageQuickAdd() throws {
        let app = launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        let energy = app.descendants(matching: .any)["today.energy"].firstMatch
        XCTAssertTrue(energy.waitForExistence(timeout: 5))
        energy.swipeLeft()
        let add = app.buttons["today.water.add"].firstMatch
        try XCTSkipUnless(add.waitForExistence(timeout: 3) && add.isHittable, "Water page not reached")
        snap("water-today-page", app)
        add.tap()
        sleep(1)
        snap("water-today-page-added", app)
    }
}
