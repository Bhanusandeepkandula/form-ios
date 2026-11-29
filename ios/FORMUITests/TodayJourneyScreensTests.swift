import XCTest

/// Today and Journey landing pages with demo data. Screenshots are kept as attachments.
@MainActor
final class TodayJourneyScreensTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .light
    }

    private func launch(_ args: [String] = ["-demo"]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args + ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func snap(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func dismissSheet(_ app: XCUIApplication) {
        for title in ["Cancel", "Done"] where app.buttons[title].exists {
            app.buttons[title].firstMatch.tap()
            return
        }
        app.swipeDown(velocity: .fast)
    }

    func testTodayLanding() {
        let app = launch()
        XCTAssertTrue(element(app, "today.energy").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["today.scan"].exists)
        XCTAssertTrue(app.buttons["today.addMeal"].exists)
        XCTAssertTrue(element(app, "action.log").exists)
        sleep(1) // rings fill
        snap("today-landing", app)

        app.swipeUp(); sleep(1)
        snap("today-sections", app)
        app.swipeDown(); sleep(1)

        let next = element(app, "today.nextMeal")
        if next.waitForExistence(timeout: 3), next.isHittable {
            next.tap()
            if element(app, "meal.status.eaten").waitForExistence(timeout: 3) {
                sleep(1)
                snap("today-meal-sheet", app)
                dismissSheet(app)
            }
        }

        let weigh = element(app, "action.weigh")
        XCTAssertTrue(weigh.waitForExistence(timeout: 3))
        weigh.tap()
        XCTAssertTrue(app.buttons["weight.save"].waitForExistence(timeout: 5))
        sleep(1)
        snap("today-weigh-sheet", app)
        dismissSheet(app)
    }

    func testJourneyLanding() {
        let app = launch()
        app.tabBars.buttons["Journey"].tap()
        XCTAssertTrue(element(app, "journey.hero").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["journey.addWeight"].exists)
        sleep(1)
        snap("journey-landing", app)

        app.swipeUp(); sleep(1)
        snap("journey-chart", app)
        app.swipeUp(); sleep(1)
        snap("journey-tiles", app)
        app.swipeDown(); app.swipeDown(); sleep(1)

        let measure = element(app, "action.measure")
        XCTAssertTrue(measure.waitForExistence(timeout: 3))
        measure.tap()
        sleep(1)
        snap("journey-measure-sheet", app)
        dismissSheet(app)

        let review = element(app, "action.review")
        XCTAssertTrue(review.waitForExistence(timeout: 3))
        review.tap()
        XCTAssertTrue(app.navigationBars["Weekly review"].waitForExistence(timeout: 5))
        sleep(1)
        snap("journey-review", app)
    }
}
