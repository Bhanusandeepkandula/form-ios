import XCTest

/// History and day detail with demo data. Screenshots are kept as attachments.
@MainActor
final class HistoryScreensTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .light
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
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

    /// Opens History from Today (or Journey) via whichever entry point the app wires.
    private func openHistory(_ app: XCUIApplication) throws {
        let entries = ["action.history", "today.history", "journey.history"]
        for tab in ["Today", "Journey"] {
            if app.tabBars.buttons[tab].exists { app.tabBars.buttons[tab].tap() }
            for id in entries {
                let entry = element(app, id)
                if entry.waitForExistence(timeout: 2) {
                    if !entry.isHittable { app.swipeUp() }
                    entry.tap()
                    XCTAssertTrue(element(app, "history.metric.energy").waitForExistence(timeout: 5))
                    return
                }
            }
        }
        throw XCTSkip("No History entry point found")
    }

    func testHistoryMetricsAndRanges() throws {
        let app = launch()
        try openHistory(app)
        sleep(1)
        snap("history-energy-week", app)

        element(app, "history.range.month").tap(); sleep(1)
        snap("history-energy-month", app)

        element(app, "history.metric.water").tap()
        element(app, "history.range.week").tap(); sleep(1)
        snap("history-water-week", app)

        element(app, "history.metric.weight").tap()
        element(app, "history.range.month").tap(); sleep(1)
        snap("history-weight-month", app)

        let steps = element(app, "history.metric.steps")
        if steps.exists, steps.isHittable {
            steps.tap(); sleep(1)
            snap("history-steps-month", app)
        }

        app.swipeUp(); sleep(1)
        XCTAssertTrue(element(app, "history.calendar").waitForExistence(timeout: 3))
        snap("history-calendar", app)
    }

    func testDayDetailFromCalendar() throws {
        let app = launch()
        try openHistory(app)
        app.swipeUp(); app.swipeUp()
        XCTAssertTrue(element(app, "history.calendar").waitForExistence(timeout: 3))

        // Yesterday has demo meals and water; fall back to today early in a month.
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let target = calendar.isDate(yesterday, equalTo: today, toGranularity: .month) ? yesterday : today
        let c = calendar.dateComponents([.year, .month, .day], from: target)
        let key = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        let cell = element(app, "history.day.\(key)")
        XCTAssertTrue(cell.waitForExistence(timeout: 3))
        cell.tap()

        XCTAssertTrue(element(app, "day.detail").waitForExistence(timeout: 5))
        sleep(1)
        snap("history-day-medium", app)

        element(app, "day.title").swipeUp(); sleep(1)
        snap("history-day-large", app)

        let previous = element(app, "day.prev")
        if previous.exists, previous.isHittable {
            previous.tap(); sleep(1)
            snap("history-day-previous", app)
        }
    }
}
