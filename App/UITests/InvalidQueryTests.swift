import XCTest

final class InvalidQueryTests: XCTestCase {
  @MainActor func testRejectedDraftExplainsHowToRecover() {
    let app = XCUIApplication()
    app.launchArguments = ["-fixture-light", "-invalid-search-draft", "-AppleLanguages", "(en)"]
    app.launch()
    defer { app.terminate() }
    XCTAssertTrue(app.buttons["Saved"].waitForExistence(timeout: 30))
    XCTAssertTrue(
      app.buttons["Reset invalid filters"].waitForExistence(timeout: 5),
      "Invalid search left Results empty without a recovery action")
    app.buttons["Reset invalid filters"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Test call'"))
        .firstMatch.waitForExistence(timeout: 10))
  }
}
