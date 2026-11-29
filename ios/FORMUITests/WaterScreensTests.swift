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

    /// `-tab water` lands on Today's Water page; its Add action opens the add sheet.
    private func openAddSheet(_ app: XCUIApplication) {
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["water.screen"].firstMatch.waitForExistence(timeout: 5))
        let add = app.buttons["water.add"].firstMatch
        XCTAssertTrue(reveal(add, in: app), "Water Add action not found")
        add.tap()
        XCTAssertTrue(app.buttons["water.add.250"].waitForExistence(timeout: 5))
        sleep(1)
    }

    func test01_WaterPage() throws {
        let app = launch()
        XCTAssertTrue(app.descendants(matching: .any)["water.screen"].firstMatch.waitForExistence(timeout: 10))
        sleep(1)
        snap("water-page", app)

        openAddSheet(app)
        snap("water-add-sheet", app)
        app.buttons["water.add.250"].tap()
        sleep(1)
        snap("water-page-added", app)

        let entry = app.descendants(matching: .any)["water.entry"].firstMatch
        if reveal(entry, in: app) {
            sleep(1)
            snap("water-entries", app)
        }
        let undo = app.buttons["action.undo"].firstMatch
        if undo.exists, undo.isHittable {
            undo.tap()
            sleep(1)
            snap("water-undo", app)
        }
    }

    func test02_CustomAndGoalSheets() throws {
        let app = launch()
        openAddSheet(app)
        let field = app.descendants(matching: .any)["water.custom.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["water.custom.add"].exists)
        snap("water-custom", app)
        let close = app.buttons["sheet.close"].firstMatch
        if close.exists { close.tap() } else { app.swipeDown(velocity: .fast) }
        sleep(1)

        app.swipeDown(); app.swipeDown()
        let goal = app.buttons["action.goal"].firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        goal.tap()
        XCTAssertTrue(app.buttons["water.goal.save"].waitForExistence(timeout: 5))
        sleep(1)
        snap("water-goal", app)
    }
}
