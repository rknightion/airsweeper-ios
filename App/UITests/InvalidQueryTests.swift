import XCTest

final class InvalidQueryTests: XCTestCase {
  @MainActor func testRejectedDraftExplainsHowToRecover() {
    let app = XCUIApplication()
    app.launchArguments = ["-fixture-light", "-invalid-search-draft", "-AppleLanguages", "(en)"]
    app.launch()
    defer { app.terminate() }
    XCTAssertTrue(app.buttons["Saved"].appears(within: 30))
    XCTAssertTrue(
      app.buttons["Reset invalid filters"].appears(within: 5),
      "Invalid search left Results empty without a recovery action")
    app.buttons["Reset invalid filters"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Test call'"))
        .firstMatch.appears(within: 10))
  }
}
