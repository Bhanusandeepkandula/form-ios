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

    /// Metric chips sit in a horizontal scroller wider than the screen. Drag that row until the
    /// chip's hit point is on screen, then tap it (a chip past the edge has no hit point).
    private func tapMetric(_ app: XCUIApplication, _ metric: String) {
        let chip = element(app, "history.metric.\(metric)")
        XCTAssertTrue(chip.waitForExistence(timeout: 3), "Metric chip \(metric) missing")
        let width = app.frame.width
        let origin = app.coordinate(withNormalizedOffset: .zero)
        var attempts = 0
        while !chip.isHittable && attempts < 4 {
            attempts += 1
            let y = chip.frame.midY
            let towardLeft = chip.frame.midX > width / 2
            let start = origin.withOffset(CGVector(dx: width * (towardLeft ? 0.8 : 0.2), dy: y))
            let end = origin.withOffset(CGVector(dx: width * (towardLeft ? 0.2 : 0.8), dy: y))
            start.press(forDuration: 0.05, thenDragTo: end)
            sleep(1)
        }
        XCTAssertTrue(chip.isHittable, "Metric chip \(metric) never scrolled into view")
        chip.tap()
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

        tapMetric(app, "water")
        element(app, "history.range.week").tap(); sleep(1)
        snap("history-water-week", app)

        tapMetric(app, "weight")
        element(app, "history.range.month").tap(); sleep(1)
        snap("history-weight-month", app)

        if element(app, "history.metric.steps").exists {
            tapMetric(app, "steps"); sleep(1)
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
