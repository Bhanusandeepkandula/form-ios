import XCTest

/// Today's tracker pages and the You tab with demo data. Screenshots are kept as attachments.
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

    /// Today is a pager of five tracker pages; each page has its id, headline and action.
    func testTodayPages() {
        let app = launch()
        let pager = element(app, "today.pager")
        XCTAssertTrue(pager.waitForExistence(timeout: 5))
        let pages: [(id: String, action: String)] = [("steps.page", "steps.walk"), ("water.screen", "water.add"),
                                                     ("nutrition.page", "nutrition.addFood"),
                                                     ("exercise.page", "exercise.log"), ("sleep.page", "sleep.log")]
        for (index, page) in pages.enumerated() {
            if index > 0 { pager.swipeLeft() }
            XCTAssertTrue(element(app, page.id).waitForExistence(timeout: 5), "\(page.id) not reached")
            XCTAssertTrue(element(app, "tracker.headline").exists)
            XCTAssertTrue(element(app, page.action).exists, "\(page.action) missing")
            sleep(1)
            snap("today-\(page.id.split(separator: ".")[0])", app)
        }
        XCTAssertTrue(element(app, "tracker.switcher").exists)
        XCTAssertTrue(element(app, "tracker.period").exists)
    }

    /// `-tab` names from v3 and the tracker names land on the right page.
    func testTabArgumentOpensTrackerPage() {
        for (tab, id) in [("food", "nutrition.page"), ("training", "exercise.page"), ("sleep", "sleep.page")] {
            let app = launch(["-demo", "-tab", tab])
            XCTAssertTrue(element(app, id).waitForExistence(timeout: 5), "-tab \(tab) should open \(id)")
            app.terminate()
        }
    }

    func testYouLanding() {
        let app = launch()
        app.tabBars.buttons["You"].tap()
        XCTAssertTrue(element(app, "you.screen").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "you.header").exists)
        sleep(1)
        snap("you-landing", app)

        let weight = element(app, "you.journey.weight")
        XCTAssertTrue(reveal(weight, in: app))
        snap("you-journey", app)
        weight.tap()
        XCTAssertTrue(element(app, "journey.hero").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "journey.addWeight").exists)
        sleep(1)
        snap("journey-weight", app)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)

        let review = element(app, "journey.body.review")
        XCTAssertTrue(reveal(review, in: app))
        review.tap()
        XCTAssertTrue(app.navigationBars["Weekly review"].waitForExistence(timeout: 5))
        sleep(1)
        snap("journey-review", app)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)

        let theme = element(app, "you.theme")
        XCTAssertTrue(reveal(theme, in: app))
        sleep(1)
        snap("you-settings", app)
    }
}
