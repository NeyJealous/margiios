import XCTest

final class JourneySmoke: XCTestCase {
    func testRoadBookMapAndSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitest-demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Charon"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Banked at the gate:")).firstMatch.exists)
        app.tabBars.buttons["Book"].tap()
        XCTAssertTrue(app.navigationBars["Book"].exists)
        app.tabBars.buttons["Map"].tap()
        XCTAssertTrue(app.navigationBars["Map"].exists)
        app.tabBars.buttons["Satchel"].tap()
        XCTAssertTrue(app.navigationBars["Satchel"].exists)
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Export progress"].exists)
    }
}
