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

    /// Swipes up until the element can be tapped.
    @discardableResult
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 6) -> Bool {
        _ = element.waitForExistence(timeout: 3)
        var tries = 0
        while !(element.exists && element.isHittable) && tries < swipes {
            app.swipeUp()
            tries += 1
        }
        return element.exists && element.isHittable
    }

    func testTodayLanding() {
        let app = launch()
        XCTAssertTrue(element(app, "today.energy").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "today.greeting").exists)
        XCTAssertTrue(element(app, "today.nextMeal").exists)
        XCTAssertTrue(element(app, "today.date").exists)
        XCTAssertTrue(app.buttons["today.scan"].exists)
        XCTAssertTrue(app.buttons["today.addMeal"].exists)
        XCTAssertTrue(app.buttons["today.history"].exists)
        sleep(1) // bars fill
        snap("today-landing", app)

        // The paged hero: energy, water, training.
        let pages = ["today.energy", "today.waterPage", "today.trainingPage"]
        for (index, id) in pages.enumerated().dropFirst() {
            let previous = element(app, pages[index - 1])
            guard previous.waitForExistence(timeout: 3) else { break }
            previous.swipeLeft()
            if element(app, id).waitForExistence(timeout: 3) {
                sleep(1)
                snap("today-card-\(id.replacingOccurrences(of: "today.", with: ""))", app)
            }
        }

        XCTAssertTrue(reveal(element(app, "today.goal"), in: app))
        sleep(1)
        snap("today-goal-week", app)
        app.swipeUp(); sleep(1)
        snap("today-sections", app)

        // One insight on the landing; the rest open on a sheet.
        let more = element(app, "insights.more")
        if reveal(more, in: app, swipes: 3) {
            more.tap()
            if app.buttons["sheet.close"].waitForExistence(timeout: 3) {
                sleep(1)
                snap("today-insights-sheet", app)
                app.buttons["sheet.close"].tap()
                sleep(1)
            }
        }
        app.swipeDown(); app.swipeDown(); app.swipeDown(); sleep(1)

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
        XCTAssertTrue(reveal(weigh, in: app))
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
        snap("journey-body", app)

        // Energy and logging moved off the landing to their own page.
        let energy = element(app, "journey.body.energy")
        if reveal(energy, in: app, swipes: 3) {
            energy.tap()
            if app.navigationBars["Energy"].waitForExistence(timeout: 5) {
                sleep(1)
                snap("journey-energy", app)
                app.navigationBars["Energy"].buttons.firstMatch.tap()
                sleep(1)
            }
        }
        app.swipeDown(); app.swipeDown(); app.swipeDown(); sleep(1)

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
