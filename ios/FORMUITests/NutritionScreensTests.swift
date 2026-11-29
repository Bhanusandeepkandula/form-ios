import XCTest

/// Walks the Nutrition tab with demo data and keeps a screenshot of each screen.
@MainActor
final class NutritionScreensTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .light
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-tab", "nutrition", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func snap(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Scrolls the landing page until the element can be tapped.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 6) -> Bool {
        _ = element.waitForExistence(timeout: 5)
        var tries = 0
        while !(element.exists && element.isHittable) && tries < swipes {
            app.swipeUp()
            tries += 1
        }
        return element.exists && element.isHittable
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

    func test01_Landing() {
        let app = launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["nutrition.addFood"].waitForExistence(timeout: 10))
        sleep(2)
        snap("nutrition-landing", app)
        app.swipeUp(); sleep(1)
        snap("nutrition-landing-insights", app)
        app.swipeUp(); sleep(1)
        snap("nutrition-landing-kitchen", app)
    }

    /// Today's log, carbs and fat moved from the landing to a sheet behind the hero.
    func test05_TodaySheet() {
        let app = launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        let today = app.buttons["nutrition.today"].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        today.tap()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
        sleep(1)
        snap("nutrition-today", app)
        closeSheet(app)
    }

    /// The recipe stack left the landing; recipes open from Kitchen, then a card opens the page.
    func test02_RecipePage() {
        let app = launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        let all = app.buttons["nutrition.recipes"].firstMatch
        XCTAssertTrue(reveal(all, in: app), "Recipes link not found")
        all.tap()
        XCTAssertTrue(app.buttons["recipes.filters"].waitForExistence(timeout: 5))
        let card = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'recipes.' AND NOT (identifier IN %@)", ["recipes.filters", "recipes.sort"])).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "Recipe card not found")
        card.tap()
        XCTAssertTrue(app.buttons["recipe.log"].waitForExistence(timeout: 5))
        sleep(1)
        snap("nutrition-recipe-top", app)
        app.swipeUp(); sleep(1)
        snap("nutrition-recipe-large", app)
        app.swipeUp(); sleep(1)
        snap("nutrition-recipe-steps", app)
        let close = app.buttons["recipe.close"].firstMatch
        if close.exists && close.isHittable { close.tap() } else { app.swipeDown(velocity: .fast) }
    }

    func test03_RecipeLibrary() {
        let app = launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        let all = app.buttons["nutrition.recipes"].firstMatch
        XCTAssertTrue(reveal(all, in: app), "Recipes link not found")
        all.tap()
        XCTAssertTrue(app.buttons["recipes.filters"].waitForExistence(timeout: 5))
        sleep(1)
        snap("nutrition-recipes", app)
        app.buttons["recipes.filters"].tap()
        sleep(1)
        snap("nutrition-recipes-filters", app)
        app.swipeDown(velocity: .fast)
        sleep(1)
        let first = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'recipes.' AND NOT (identifier IN %@)", ["recipes.filters", "recipes.sort"])).firstMatch
        if first.waitForExistence(timeout: 3), first.isHittable {
            first.press(forDuration: 1.2)
            sleep(1)
            snap("nutrition-recipe-actions", app)
        }
    }

    func test04_KitchenSheets() {
        let app = launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        // Plan and Groceries are quick actions; Pantry and Meal prep are Kitchen rows.
        for (id, name) in [("action.plan", "plan"), ("action.groceries", "groceries"),
                           ("nutrition.pantry", "pantry"), ("nutrition.prep", "prep")] {
            let row = app.buttons[id].firstMatch
            XCTAssertTrue(reveal(row, in: app), "\(id) not found")
            row.tap()
            sleep(2)
            snap("nutrition-\(name)", app)
            closeSheet(app)
        }
    }
}
