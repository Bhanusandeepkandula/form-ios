import XCTest

/// Logs dinner from Today with demo data, both ways: the planned "Ate as planned" tap and
/// search, portion, "Log dinner". Each step keeps a "logmeal-<step>" screenshot.
@MainActor
final class LogMealFlowTests: XCTestCase {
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
        shot.name = "logmeal-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func label(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Demo data plans "Pesarattu and palak dal" for dinner. One tap logs it.
    func test01_AtePlannedDinner() {
        let app = launch()
        let next = element(app, "today.nextMeal")
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(label(app, containing: "Pesarattu").exists)
        snap("today-before", app)

        next.tap()
        let asPlanned = element(app, "meal.status.eaten")
        XCTAssertTrue(asPlanned.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["logMeal.slot.dinner"].isSelected)
        sleep(1)
        snap("planned", app)

        asPlanned.tap()
        XCTAssertTrue(element(app, "logToast").waitForExistence(timeout: 5))
        XCTAssertTrue(label(app, containing: "Dinner logged").exists)
        snap("planned-logged", app)
        // The planned dinner is eaten, so nothing is left as next.
        XCTAssertTrue(label(app, containing: "All meals done").waitForExistence(timeout: 5))
    }

    /// Something else: search a recipe, set the portion, log it as dinner.
    func test02_SearchPortionLogDinner() {
        let app = launch()
        let add = app.buttons["today.addMeal"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()

        let dinner = app.buttons["logMeal.slot.dinner"]
        XCTAssertTrue(dinner.waitForExistence(timeout: 5))
        dinner.tap()
        XCTAssertTrue(element(app, "meal.status.eaten").waitForExistence(timeout: 3))
        sleep(1)
        snap("sheet", app)

        let somethingElse = app.buttons["logMeal.somethingElse"]
        if somethingElse.exists { somethingElse.tap() } else { app.searchFields.firstMatch.tap() }
        app.segmentedControls.buttons["Recipes"].tap()
        app.searchFields.firstMatch.typeText("pepper")
        let recipe = element(app, "foodLog.recipe.pepper-chicken")
        XCTAssertTrue(recipe.waitForExistence(timeout: 5))
        snap("search", app)
        recipe.tap()

        let more = app.buttons["portion.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        XCTAssertTrue(element(app, "portion.quantity").exists)
        sleep(1)
        snap("portion", app)

        let save = app.buttons["portion.save"]
        XCTAssertTrue(save.exists)
        XCTAssertTrue(save.label.contains("Log dinner"))
        save.tap()

        XCTAssertTrue(element(app, "logToast").waitForExistence(timeout: 5))
        snap("logged", app)
        // Today shows the new dinner in place of the plan.
        app.swipeUp()
        XCTAssertTrue(label(app, containing: "Pepper chicken").waitForExistence(timeout: 5))
        snap("today-after", app)
    }

    /// Undo puts the plan back.
    func test03_UndoRestoresPlan() {
        let app = launch()
        let next = element(app, "today.nextMeal")
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
        let asPlanned = element(app, "meal.status.eaten")
        XCTAssertTrue(asPlanned.waitForExistence(timeout: 5))
        asPlanned.tap()
        let undo = app.buttons["logToast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(label(app, containing: "Pesarattu").waitForExistence(timeout: 5))
        snap("undo", app)
    }
}
