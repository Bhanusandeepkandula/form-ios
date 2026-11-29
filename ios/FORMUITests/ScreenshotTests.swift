import XCTest

/// Drives the real app on a simulator and keeps screenshots as test attachments.
/// CI exports them with `xcresulttool export attachments`.
@MainActor
final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .light
    }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args + ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func snap(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tapContinue(_ app: XCUIApplication) {
        let button = app.buttons["onboarding.continue"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
    }

    /// v4 onboarding with sample data: Welcome, Health, About you, Goal and pace, Reminders,
    /// Theme, then the plan reveal.
    func test01_OnboardingFlow() {
        let app = launch(["-demo", "-showOnboarding"])
        XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: 10))
        sleep(2) // let the welcome scene settle
        snap("01-onboarding-welcome", app)

        app.buttons["onboarding.demo"].tap()
        XCTAssertTrue(app.buttons["onboarding.continue"].waitForExistence(timeout: 5))
        for name in ["02-onboarding-health", "03-onboarding-about-you", "04-onboarding-goal",
                     "05-onboarding-reminders", "06-onboarding-theme"] {
            sleep(1)
            snap(name, app)
            tapContinue(app)
        }

        let reveal = app.buttons["onboarding.reveal.continue"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 10))
        sleep(4) // full reveal sequence
        snap("07-plan-reveal", app)
        app.swipeUp()
        sleep(1)
        snap("08-plan-reveal-details", app)
        reveal.tap()

        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 10))
        sleep(2)
        snap("09-today-after-onboarding", app)
    }

    func test02_MainTabsLight() {
        captureTabs(prefix: "light")
    }

    func test03_MainTabsDark() {
        XCUIDevice.shared.appearance = .dark
        captureTabs(prefix: "dark")
    }

    /// Today's five tracker pages (swiped in order), then Coach and You.
    private func captureTabs(prefix: String) {
        let app = launch(["-demo"])
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 10))
        let pager = app.descendants(matching: .any)["today.pager"].firstMatch
        XCTAssertTrue(pager.waitForExistence(timeout: 10))
        for (i, page) in ["steps", "water", "food", "exercise", "sleep"].enumerated() {
            if i > 0 { pager.swipeLeft() }
            sleep(2)
            snap("\(prefix)-\(i + 1)-today-\(page)", app)
        }
        for (i, tab) in ["Recipes", "Coach", "You"].enumerated() {
            app.buttons["tab.\(tab.lowercased())"].tap()
            sleep(2)
            snap("\(prefix)-\(i + 6)-\(tab.lowercased())", app)
        }
        app.swipeUp(); sleep(1)
        snap("\(prefix)-9-you-settings", app)
    }

    /// Records Apple's accessibility audit findings as attachments without failing the run,
    /// so contrast / label / hit-target issues are visible in CI output.
    func test04_AccessibilityAudit() throws {
        let app = launch(["-demo"])
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 10))
        var findings: [String] = []
        for tab in ["Today", "Overview", "Recipes", "Coach", "You"] {
            app.buttons["tab.\(tab.lowercased())"].tap()
            sleep(1)
            try app.performAccessibilityAudit { issue in
                findings.append("[\(tab)] \(issue.auditType), \(issue.compactDescription), \(issue.element?.debugDescription.prefix(160) ?? "")")
                return true
            }
        }
        let report = XCTAttachment(string: findings.isEmpty ? "no issues found" : findings.joined(separator: "\n"))
        report.name = "accessibility-audit"
        report.lifetime = .keepAlways
        add(report)
    }
}
