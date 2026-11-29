import XCTest

extension XCUIApplication {
    /// A tab by its title ("Today", "Coach"). The bar is drawn by the app (four tabs plus the
    /// separate Coach button), so tabs are plain buttons found by their label.
    func tab(_ title: String) -> XCUIElement {
        buttons[title].firstMatch
    }
}
