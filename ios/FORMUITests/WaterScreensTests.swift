import XCTest

/// The Water page of Today with demo data; keeps a screenshot of each state.
@MainActor
final class WaterScreensTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .light
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-tab", "water", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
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

    /// `-tab water` lands on Today's Water page.
    private func openWaterPage(_ app: XCUIApplication) {
        XCTAssertTrue(app.tab("Today").waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["water.screen"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
    }

    /// The round top-right button opens Today's summary: drinks with Undo, Reminders and Trends.
    private func openSummary(_ app: XCUIApplication) {
        let trends = app.buttons["tracker.trends"].firstMatch
        XCTAssertTrue(trends.waitForExistence(timeout: 5), "Summary button not found")
        trends.tap()
        XCTAssertTrue(app.descendants(matching: .any)["water.summary"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
    }

    private func entryCount(_ app: XCUIApplication) -> Int {
        app.descendants(matching: .any).matching(identifier: "water.summary.entry").count
    }

    private func closeSheet(_ app: XCUIApplication) {
        app.swipeDown(velocity: .fast)
        sleep(1)
    }

    /// Add logs the slider amount straight from the page; the drink shows in the summary.
    func test01_WaterPage() throws {
        let app = launch()
        openWaterPage(app)
        XCTAssertTrue(app.descendants(matching: .any)["water.amount"].firstMatch.exists, "Slider missing on the page")
        snap("water-page", app)

        openSummary(app)
        let before = entryCount(app)
        closeSheet(app)

        let add = app.buttons["water.add"].firstMatch
        XCTAssertTrue(reveal(add, in: app), "Water Add action not found")
        add.tap()
        sleep(1)
        snap("water-page-added", app)

        openSummary(app)
        XCTAssertGreaterThan(entryCount(app), before, "Add did not log a drink")
        snap("water-summary", app)
        let undo = app.buttons["action.undo"].firstMatch
        if undo.exists, undo.isHittable {
            undo.tap()
            sleep(1)
            snap("water-undo", app)
        }
    }

    /// The bottle menu, the goal sheet from the Daily goal chip, and the summary rows.
    func test02_BottleGoalAndSummary() throws {
        let app = launch()
        openWaterPage(app)
        let bottle = app.descendants(matching: .any)["water.bottle"].firstMatch
        XCTAssertTrue(bottle.waitForExistence(timeout: 5))
        bottle.tap()
        XCTAssertTrue(app.buttons["water.add.bottle"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["water.bottle.change"].exists)
        snap("water-bottle-menu", app)
        // Dismiss the menu without picking an item.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        sleep(1)

        let goal = app.buttons["action.goal"].firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        goal.tap()
        XCTAssertTrue(app.buttons["water.goal.save"].waitForExistence(timeout: 5))
        sleep(1)
        snap("water-goal", app)
        closeSheet(app)

        openSummary(app)
        XCTAssertTrue(app.buttons["water.reminders"].firstMatch.exists)
        XCTAssertTrue(app.buttons["water.trends"].firstMatch.exists)
        snap("water-summary-rows", app)
    }
}
