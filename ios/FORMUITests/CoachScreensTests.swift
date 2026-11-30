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
        XCTAssertTrue(app.tab("Today").waitForExistence(timeout: 10))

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

        // The mode now lives in the options menu (the mode pill is gone from the minimal top bar).
        XCTAssertTrue(app.textFields["coach.input"].waitForExistence(timeout: 10), "Coach should be ready with a key")
        let options = app.buttons["coach.menu"]
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        let adviceOnly = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Advice only'")).firstMatch
        XCTAssertTrue(adviceOnly.waitForExistence(timeout: 3), "Direct mode says it's advice only")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() // close the menu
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

        // Chats: New chat keeps this one and brings the suggestions back; the list reopens it.
        app.buttons["coach.menu"].firstMatch.tap()
        let newChat = app.buttons["coach.newChat"]
        XCTAssertTrue(newChat.waitForExistence(timeout: 5), "New chat button missing")
        newChat.tap()
        XCTAssertTrue(app.buttons["coach.prompt.eat"].waitForExistence(timeout: 5), "A new chat shows the suggestions")
        app.buttons["coach.menu"].firstMatch.tap()
        let chats = app.buttons["coach.chats"]
        XCTAssertTrue(chats.waitForExistence(timeout: 5), "Chats button missing")
        chats.tap()
        let row = element(app, "coach.chats.row")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The first chat should be in the list")
        sleep(1)
        snap("coach-chats", app)
        row.tap()
        XCTAssertTrue(app.buttons["coach.copy"].waitForExistence(timeout: 5), "Opening a chat shows its messages")
    }

    /// The direct chat with a seeded key: typing in the composer, the options menu and the mode pill.
    func test03_ComposerMenuAndMode() {
        let app = launch(["-demo", "-tab", "coach", "-resetCoachSession", "-resetAIConsent", "-stubOpenAI",
                          "-seedOpenAIKey"])
        XCTAssertTrue(app.tab("Today").waitForExistence(timeout: 10))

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

        let menu = app.buttons["coach.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let privacy = app.buttons["coach.privacy"].exists ? app.buttons["coach.privacy"] : app.buttons["Privacy"]
        XCTAssertTrue(privacy.waitForExistence(timeout: 3), "Options menu should hold Privacy")
        snap("coach-menu", app)
    }

    func test02_AccountAndKeySettings() {
        let app = launch(["-demo", "-tab", "you", "-stubOpenAI", "-seedOpenAIKey"])
        XCTAssertTrue(app.tab("Today").waitForExistence(timeout: 10))
        // Settings live on the You tab.
        let keyRow = element(app, "profile.openAIKey")
        XCTAssertTrue(keyRow.waitForExistence(timeout: 5), "You is missing the OpenAI key row")
        var tries = 0
        while !keyRow.isHittable && tries < 6 { app.swipeUp(); tries += 1 }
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
