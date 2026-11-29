import XCTest

/// Coach and account screens with the person's own OpenAI key, fully offline.
/// `-stubOpenAI` (debug builds only) swaps the OpenAI client for canned answers and keeps the key
/// in memory (CI's unsigned build can't use the Keychain), so no request leaves the simulator and
/// no real key is involved.
/// The key typed here is fake by construction.
@MainActor
final class CoachScreensTests: XCTestCase {
    private let fakeKey = "sk-test-" + String(repeating: "0", count: 40)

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

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func snap(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func test01_KeySetupThenDirectChat() {
        let app = launch(["-demo", "-tab", "coach", "-resetCoachSession", "-resetAIConsent", "-stubOpenAI"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))

        let field = app.secureTextFields["openai.key.field"]
        if !field.waitForExistence(timeout: 8) {
            // A build with FORM's server shows sign in first; the key is one tap away.
            let useKey = app.buttons["coach.useKey"]
            XCTAssertTrue(useKey.waitForExistence(timeout: 5), "No way to add an OpenAI key")
            useKey.tap()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Key field missing")
        sleep(1)
        snap("coach-key-setup", app)

        field.tap()
        field.typeText(fakeKey + "\n") // submit runs Verify (stubbed, no network)

        let done = app.buttons["Done"]
        if done.waitForExistence(timeout: 2) { done.tap() }

        let enable = app.buttons["consent.enable"]
        XCTAssertTrue(enable.waitForExistence(timeout: 10), "A new key still needs the AI sharing choice")
        snap("coach-consent", app)
        enable.tap()

        XCTAssertTrue(element(app, "coach.ready").waitForExistence(timeout: 10), "Coach should be ready with a key")
        XCTAssertTrue(element(app, "coach.ready").label.contains("Advice only"), "Direct mode says it's advice only")
        XCTAssertTrue(element(app, "coach.today").exists)
        sleep(1)
        snap("coach-landing", app)

        XCTAssertTrue(app.buttons["coach.prompt.eat"].exists, "Empty chat shows the suggestions")
        XCTAssertTrue(app.buttons["coach.prompt.sleep"].exists)

        let prompt = app.buttons["coach.prompt.eat"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.tap()
        XCTAssertTrue(app.buttons["coach.copy"].waitForExistence(timeout: 15), "Stubbed reply never completed")
        XCTAssertFalse(app.buttons["coach.prompt.eat"].exists, "Suggestions leave once the chat starts")
        snap("coach-chat", app)
    }

    /// The direct chat with a seeded key: typing in the composer, the options menu and the mode pill.
    func test03_ComposerMenuAndMode() {
        let app = launch(["-demo", "-tab", "coach", "-resetCoachSession", "-resetAIConsent", "-stubOpenAI",
                          "-seedOpenAIKey"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))

        let enable = app.buttons["consent.enable"]
        if enable.waitForExistence(timeout: 8) { enable.tap() }

        let input = element(app, "coach.input")
        XCTAssertTrue(input.waitForExistence(timeout: 10), "Composer missing")
        XCTAssertTrue(element(app, "coach.today").exists, "Empty chat shows today's numbers")
        snap("coach-empty", app)

        input.tap()
        input.typeText("Plan a light dinner")
        let send = app.buttons["coach.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 3))
        snap("coach-composer", app)
        send.tap()
        XCTAssertTrue(app.buttons["coach.copy"].waitForExistence(timeout: 15), "Stubbed reply never completed")
        snap("coach-reply", app)

        let mode = element(app, "coach.ready")
        XCTAssertTrue(mode.exists, "Mode pill missing in the chat")
        mode.tap()
        sleep(1)
        snap("coach-mode", app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() // close the popover

        let menu = app.buttons["coach.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let privacy = app.buttons["coach.privacy"].exists ? app.buttons["coach.privacy"] : app.buttons["Privacy"]
        XCTAssertTrue(privacy.waitForExistence(timeout: 3), "Options menu should hold Privacy")
        snap("coach-menu", app)
    }

    func test02_AccountAndKeySettings() {
        let app = launch(["-demo", "-tab", "today", "-stubOpenAI", "-seedOpenAIKey"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        // Today's toolbar button (label "Account and settings") opens the account page.
        let profile = app.buttons["today.account"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5), "Today is missing the account button")
        profile.tap()

        let keyRow = app.buttons["profile.openAIKey"]
        XCTAssertTrue(keyRow.waitForExistence(timeout: 5), "Account page missing the OpenAI key row")
        sleep(1)
        snap("coach-account", app)

        keyRow.tap()
        let saved = element(app, "openai.key.saved")
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "The seeded key should show as saved")
        XCTAssertFalse(saved.label.contains("seeded"), "The key must only ever show masked")
        sleep(1)
        snap("coach-key-settings", app)
    }
}
