import XCTest

/// Logs dinner from Today's Food page with demo data, both ways: the planned card's "Ate it" and
/// search, portion, review, "Log dinner". Each step keeps a "logmeal-<step>" screenshot.
@MainActor
final class LogMealFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .light
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-tab", "food", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 10))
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

    /// Food page → Log meal → the dinner slot, where the planned card waits.
    private func openDinner(_ app: XCUIApplication) {
        let add = app.buttons["nutrition.addFood"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let dinner = app.buttons["logMeal.slot.dinner"]
        XCTAssertTrue(dinner.waitForExistence(timeout: 5))
        dinner.tap()
    }

    /// Demo data plans "Pesarattu and palak dal" for dinner. "Ate it" logs it.
    func test01_AtePlannedDinner() {
        let app = launch()
        XCTAssertTrue(element(app, "nutrition.page").waitForExistence(timeout: 10))
        snap("food-before", app)

        openDinner(app)
        let ateIt = element(app, "meal.status.eaten")
        XCTAssertTrue(ateIt.waitForExistence(timeout: 5))
        XCTAssertTrue(label(app, containing: "Pesarattu").exists)
        sleep(1)
        snap("planned", app)

        ateIt.tap()
        XCTAssertTrue(element(app, "foodLog.success").waitForExistence(timeout: 5))
        XCTAssertTrue(label(app, containing: "Dinner logged").exists)
        snap("planned-logged", app)
        app.buttons["foodLog.done"].tap()
        XCTAssertTrue(element(app, "nutrition.today").waitForExistence(timeout: 5))
    }

    /// Search a recipe, pick a portion, review, log it as dinner.
    func test02_SearchPortionLogDinner() {
        let app = launch()
        openDinner(app)
        sleep(1)
        snap("sheet", app)

        let search = element(app, "foodLog.search")
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("pepper")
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
        app.buttons["portion.next"].tap()

        let save = app.buttons["portion.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertTrue(save.label.contains("Log dinner"))
        sleep(1)
        snap("review", app)
        save.tap()

        XCTAssertTrue(element(app, "foodLog.success").waitForExistence(timeout: 5))
        snap("logged", app)
        app.buttons["foodLog.done"].tap()
        // The Food page lists the new dinner.
        XCTAssertTrue(label(app, containing: "Pepper chicken").waitForExistence(timeout: 5))
        snap("food-after", app)
    }

    /// Undo on the success screen puts the plan back.
    func test03_UndoRestoresPlan() {
        let app = launch()
        openDinner(app)
        let ateIt = element(app, "meal.status.eaten")
        XCTAssertTrue(ateIt.waitForExistence(timeout: 5))
        ateIt.tap()
        let undo = app.buttons["logToast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(element(app, "meal.status.eaten").waitForExistence(timeout: 5))
        snap("undo", app)
    }
}
