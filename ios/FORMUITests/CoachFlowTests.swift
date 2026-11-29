import XCTest

/// Coach, consent and deletion flows that run with no backend. `-resetCoachSession` clears
/// Keychain tokens, the OpenAI key, the offline queue and both coach caches; `-resetAIConsent`
/// restores the default (everything off). Both are debug-only launch arguments.
@MainActor
final class CoachFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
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

    /// Waits until any of the elements exists.
    private func waitForAny(_ elements: [XCUIElement], timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if elements.contains(where: \.exists) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return elements.contains(where: \.exists)
    }

    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "value == %@", value)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// SwiftUI toggles in a Form only respond to taps on the switch itself.
    private func flip(_ toggle: XCUIElement) {
        let inner = toggle.switches.firstMatch
        if inner.exists, inner != toggle {
            inner.tap()
        } else {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        }
    }

    /// Privacy lives in the coach's options menu.
    private func openPrivacy(_ app: XCUIApplication) {
        let menu = app.buttons["coach.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "Coach options menu missing")
        menu.tap()
        var privacy = app.buttons["coach.privacy"]
        if !privacy.waitForExistence(timeout: 3) { privacy = app.buttons["Privacy"] }
        XCTAssertTrue(privacy.waitForExistence(timeout: 3), "Privacy missing from the coach menu")
        privacy.tap()
    }

    private func openAISharing(_ app: XCUIApplication) {
        openPrivacy(app)
        let link = app.buttons["privacy.aiSharing"]
        XCTAssertTrue(link.waitForExistence(timeout: 5), "AI sharing link missing")
        link.tap()
    }

    func test01_CoachShowsSignedOutOrOfflineState() {
        let app = launch(["-demo", "-tab", "coach", "-resetCoachSession", "-resetAIConsent"])
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 10))
        let signedOut = element(app, "coach.signedOut")
        let fallback = element(app, "coach.fallback")
        let keySetup = element(app, "coach.keySetup")
        XCTAssertTrue(waitForAny([signedOut, fallback, keySetup], timeout: 10),
                      "Without a backend session or a key the coach must show key setup, sign in or the offline fallback")
        // Never the chat: there is no session and no consent.
        XCTAssertFalse(element(app, "coach.ready").exists)
        XCTAssertFalse(app.textFields["coach.input"].exists)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "coach-no-backend"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func test02_ConsentTogglesAreOffByDefaultAndPersist() {
        var app = launch(["-demo", "-tab", "coach", "-resetCoachSession", "-resetAIConsent"])
        openAISharing(app)

        let master = app.switches["privacy.consent.coach"]
        let nutrition = app.switches["privacy.consent.nutrition"]
        let health = app.switches["privacy.consent.health"]
        XCTAssertTrue(nutrition.waitForExistence(timeout: 5))
        XCTAssertEqual(master.value as? String, "0", "AI sharing must be off by default")
        XCTAssertEqual(nutrition.value as? String, "0")
        XCTAssertEqual(health.value as? String, "0")

        flip(nutrition)
        XCTAssertTrue(waitForValue(nutrition, "1"), "Nutrition toggle didn't turn on")
        sleep(1) // let UserDefaults reach cfprefsd before the process is killed
        app.terminate()

        app = launch(["-demo", "-tab", "coach"])
        openAISharing(app)
        let reopened = app.switches["privacy.consent.nutrition"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 5))
        XCTAssertEqual(reopened.value as? String, "1", "Consent choice didn't survive a relaunch")
        XCTAssertEqual(app.switches["privacy.consent.health"].value as? String, "0")
        XCTAssertEqual(app.switches["privacy.consent.coach"].value as? String, "0",
                       "Turning on a category must not turn on AI sharing")

        // Revoke again so later runs start clean.
        flip(reopened)
        XCTAssertTrue(waitForValue(reopened, "0"))
    }

    func test03_DeletionAsksForConfirmation() {
        let app = launch(["-demo", "-tab", "coach", "-resetCoachSession"])
        openPrivacy(app)

        let delete = app.buttons["privacy.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "Delete link missing from privacy screen")
        delete.tap()

        let start = app.buttons["privacy.delete.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()

        let confirm = app.buttons["Delete everything"]
        XCTAssertTrue(waitForAny([confirm, app.buttons["deletion.confirm"]], timeout: 5),
                      "Deleting must ask for confirmation first")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "deletion-confirmation"
        shot.lifetime = .keepAlways
        add(shot)

        // Back out: nothing is deleted without the second tap.
        let cancel = app.buttons["Cancel"]
        if cancel.exists {
            cancel.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        }
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Delete everything"].exists)
    }

    func test04_PrivacySummaryExplainsWhereDataGoes() {
        let app = launch(["-demo", "-tab", "coach", "-resetCoachSession", "-resetAIConsent"])
        openPrivacy(app)
        let local = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "On this iPhone")).firstMatch
        XCTAssertTrue(local.waitForExistence(timeout: 5))
        let openAI = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "OpenAI")).firstMatch
        XCTAssertTrue(openAI.exists)
        XCTAssertTrue(openAI.label.contains("Nothing"), "With sharing off, nothing goes to OpenAI")
        XCTAssertTrue(app.buttons["privacy.export"].exists)
    }
}
