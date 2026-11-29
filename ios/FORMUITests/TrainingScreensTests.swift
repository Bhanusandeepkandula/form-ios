import XCTest

/// Walks the Training tab with sample data and keeps a screenshot of each screen
/// ("training-<screen>"). Steps that depend on the day's plan are skipped when not available.
@MainActor
final class TrainingScreensTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .light
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func snap(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "training-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func openTraining(_ app: XCUIApplication) {
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        app.tabBars.buttons["Training"].tap()
        XCTAssertTrue(app.buttons["action.start"].waitForExistence(timeout: 10))
        sleep(2) // rings and capsules settle
    }

    private func closeSheet(_ app: XCUIApplication) {
        let close = app.buttons["sheet.close"].firstMatch
        if close.waitForExistence(timeout: 3) {
            close.tap()
        } else {
            app.swipeDown(velocity: .fast)
        }
        sleep(1)
    }

    func test01_LandingAndSheets() {
        let app = launch()
        openTraining(app)
        snap("home", app)
        app.swipeUp(); sleep(1)
        snap("home-week", app)
        app.swipeDown(); sleep(1)

        app.buttons["action.recovery"].tap()
        XCTAssertTrue(app.navigationBars["Recovery"].waitForExistence(timeout: 5))
        sleep(1)
        snap("recovery", app)
        let checkIn = app.buttons["action.check-in"]
        if checkIn.waitForExistence(timeout: 3) {
            checkIn.tap()
            sleep(1)
            snap("checkin", app)
            app.buttons["Cancel"].firstMatch.tap()
            sleep(1)
        }
        app.swipeUp(); sleep(1)
        snap("recovery-sleep", app)
        closeSheet(app)

        app.buttons["action.history"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 5))
        sleep(1)
        snap("history", app)
        closeSheet(app)

        app.buttons["action.library"].tap()
        XCTAssertTrue(app.navigationBars["Exercises"].waitForExistence(timeout: 5))
        sleep(1)
        snap("library", app)
        closeSheet(app)

        app.buttons["training.settings"].tap()
        sleep(1)
        snap("settings", app)
        app.buttons["Done"].firstMatch.tap()
    }

    func test02_WorkoutFlow() {
        let app = launch()
        openTraining(app)

        let next = app.buttons["training.next"]
        guard next.waitForExistence(timeout: 3) else { return } // nothing left this week
        next.tap()
        sleep(1)
        snap("preview", app)

        let start = app.buttons["session.start"]
        guard start.waitForExistence(timeout: 3), start.isEnabled else { return }
        start.tap()

        let logSet = app.buttons["workout.logSet"]
        XCTAssertTrue(logSet.waitForExistence(timeout: 10))
        sleep(1)
        snap("workout", app)
        logSet.tap()
        if app.buttons["workout.skipRest"].waitForExistence(timeout: 3) {
            sleep(1)
            snap("rest", app)
        }

        app.buttons["workout.finish"].tap()
        let finish = app.buttons["Finish, skip the rest"]
        if finish.waitForExistence(timeout: 3) { finish.tap() }
        let done = app.buttons["summary.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        sleep(1)
        snap("summary", app)
        done.tap()
    }
}
