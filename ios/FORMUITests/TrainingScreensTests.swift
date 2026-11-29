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
        app.launchArguments = ["-demo", "-tab", "exercise", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func snap(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "training-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// `-tab exercise` lands on Today's Exercise page.
    private func openExercise(_ app: XCUIApplication) {
        XCTAssertTrue(app.tab("Today").waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["exercise.page"].firstMatch.waitForExistence(timeout: 10))
        sleep(2) // capsules settle
    }

    /// Scrolls the page until the element can be tapped.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 6) -> Bool {
        _ = element.waitForExistence(timeout: 5)
        var tries = 0
        while !(element.exists && element.isHittable) && tries < swipes {
            app.swipeUp()
            tries += 1
        }
        return element.exists && element.isHittable
    }

    /// The Program sheet from the Exercise page.
    private func openProgram(_ app: XCUIApplication) {
        let program = app.buttons["exercise.program"].firstMatch
        XCTAssertTrue(reveal(program, in: app), "Program row not found")
        program.tap()
        XCTAssertTrue(app.navigationBars["Program"].waitForExistence(timeout: 5))
        sleep(1)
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

    func test01_PageAndSheets() {
        let app = launch()
        openExercise(app)
        snap("page", app)

        app.buttons["exercise.log"].tap()
        XCTAssertTrue(app.buttons["exerciseLog.save"].waitForExistence(timeout: 5))
        sleep(1)
        snap("log", app)
        app.swipeDown(velocity: .fast)
        sleep(1)

        for (id, title, name) in [("exercise.history", "History", "history"), ("exercise.library", "Exercises", "library")] {
            let row = app.buttons[id].firstMatch
            XCTAssertTrue(reveal(row, in: app), "\(id) not found")
            row.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            sleep(1)
            snap(name, app)
            closeSheet(app)
        }

        openProgram(app)
        snap("program", app)
        app.buttons["training.settings"].tap()
        sleep(1)
        snap("settings", app)
        app.buttons["Done"].firstMatch.tap()
        sleep(1)
        closeSheet(app)
    }

    /// Sleep page, then Recovery and the check-in behind it.
    func test03_SleepAndRecovery() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-tab", "sleep", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["sleep.page"].firstMatch.waitForExistence(timeout: 10))
        sleep(2)
        snap("sleep", app)

        // "Log a night by hand" sits below the fold now that the pill starts night tracking.
        let log = app.buttons["sleep.log"]
        for _ in 0..<4 where !log.isHittable { app.swipeUp() }
        log.tap()
        XCTAssertTrue(app.buttons["sleep.save"].waitForExistence(timeout: 5))
        sleep(1)
        snap("sleep-log", app)
        app.swipeDown(velocity: .fast)
        sleep(1)

        let recovery = app.buttons["sleep.recovery"].firstMatch
        XCTAssertTrue(reveal(recovery, in: app), "Recovery row not found")
        recovery.tap()
        XCTAssertTrue(app.navigationBars["Recovery"].waitForExistence(timeout: 5))
        sleep(1)
        snap("recovery", app)
        let checkIn = app.buttons["recovery.checkIn"]
        if checkIn.waitForExistence(timeout: 3) {
            checkIn.tap()
            sleep(1)
            snap("checkin", app)
            app.buttons["Cancel"].firstMatch.tap()
            sleep(1)
        }
        closeSheet(app)
    }

    func test02_WorkoutFlow() {
        let app = launch()
        openExercise(app)
        openProgram(app)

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
