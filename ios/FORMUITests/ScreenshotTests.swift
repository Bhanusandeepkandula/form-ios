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

    func test01_OnboardingFlow() {
        let app = launch(["-demo", "-showOnboarding"])
        XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: 10))
        sleep(2) // let the welcome capsules settle
        snap("01-onboarding-welcome", app)

        app.buttons["onboarding.demo"].tap()
        XCTAssertTrue(app.buttons["onboarding.continue"].waitForExistence(timeout: 5))
        sleep(1)
        snap("02-onboarding-about-you", app)
        tapContinue(app)

        sleep(1); snap("03-onboarding-activity", app)
        tapContinue(app)
        sleep(1); snap("04-onboarding-safety", app)
        tapContinue(app)
        sleep(1); snap("05-onboarding-kitchen", app)
        tapContinue(app)
        sleep(1); snap("06-onboarding-sleep", app)
        tapContinue(app)
        sleep(1); snap("07-onboarding-health", app)
        tapContinue(app)

        let reveal = app.buttons["onboarding.reveal.continue"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 10))
        sleep(4) // full reveal sequence
        snap("08-plan-reveal", app)
        app.swipeUp()
        sleep(1)
        snap("09-plan-reveal-details", app)
        reveal.tap()

        sleep(1); snap("10-onboarding-start", app)
        tapContinue(app)

        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        sleep(2)
        snap("11-today-after-onboarding", app)
    }

    func test02_MainTabsLight() {
        captureTabs(prefix: "light")
    }

    func test03_MainTabsDark() {
        XCUIDevice.shared.appearance = .dark
        captureTabs(prefix: "dark")
    }

    private func captureTabs(prefix: String) {
        let app = launch(["-demo"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        sleep(2)
        snap("\(prefix)-1-today", app)
        app.swipeUp(); sleep(1)
        snap("\(prefix)-2-today-movement", app)

        for (i, tab) in ["Journey", "Nutrition", "Training", "Coach"].enumerated() {
            app.tabBars.buttons[tab].tap()
            sleep(2)
            snap("\(prefix)-\(i + 3)-\(tab.lowercased())", app)
        }
        app.tabBars.buttons["Journey"].tap()
        app.swipeUp(); sleep(1)
        snap("\(prefix)-7-journey-energy", app)
    }

    /// Records Apple's accessibility audit findings as attachments without failing the run,
    /// so contrast / label / hit-target issues are visible in CI output.
    func test04_AccessibilityAudit() throws {
        let app = launch(["-demo"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        var findings: [String] = []
        for tab in ["Today", "Journey"] {
            app.tabBars.buttons[tab].tap()
            sleep(1)
            try app.performAccessibilityAudit { issue in
                findings.append("[\(tab)] \(issue.auditType) — \(issue.compactDescription) — \(issue.element?.debugDescription.prefix(160) ?? "")")
                return true
            }
        }
        let report = XCTAttachment(string: findings.isEmpty ? "no issues found" : findings.joined(separator: "\n"))
        report.name = "accessibility-audit"
        report.lifetime = .keepAlways
        add(report)
    }
}
