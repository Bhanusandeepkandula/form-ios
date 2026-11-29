import XCTest

extension XCUIApplication {
    /// A tab by its title ("Today", "Coach"). Native tab bar items carry no custom identifiers,
    /// so tabs are found by label inside the system tab bar.
    func tab(_ title: String) -> XCUIElement {
        tabBars.buttons[title].firstMatch
    }
}
