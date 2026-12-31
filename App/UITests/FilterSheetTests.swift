import XCTest

final class FilterSheetTests: XCTestCase {
  @MainActor func testFrequencyKeyboardCanBeDismissed() {
    let app = launchFilters()
    let frequency = frequencyField(in: app)
    guard frequency.isHittable else {
      XCTFail("The frequency field is not reachable")
      return
    }
    frequency.tap()
    let keyboard = app.keyboards.firstMatch
    XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
    let hide = app.buttons["Hide keyboard"]
    guard hide.waitForExistence(timeout: 5) else {
      XCTFail("No Hide keyboard button on the frequency editor")
      return
    }
    hide.tap()
    XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Apply"].isHittable)
  }

  @MainActor func testInvalidFrequencyExplainsWhyItCannotApply() {
    let app = launchFilters()
    let frequency = frequencyField(in: app)
    guard frequency.isHittable else {
      XCTFail("The frequency field is not reachable")
      return
    }
    frequency.tap()
    frequency.typeText("999999999999999")
    let problem = app.staticTexts.matching(
      NSPredicate(format: "label BEGINSWITH %@", "Enter a frequency in MHz")
    ).firstMatch
    XCTAssertTrue(problem.isHittable, "Invalid frequency is explained next to its fields")
  }

  @MainActor private func launchFilters(_ style: String = "light") -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-fixture-\(style)", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    let filters = app.buttons["Filters"]
    XCTAssertTrue(filters.waitForExistence(timeout: 30))
    filters.tap()
    return app
  }

  @MainActor private func frequencyField(in app: XCUIApplication) -> XCUIElement {
    let field = app.textFields.matching(
      NSPredicate(format: "label IN %@", ["Frequency in MHz", "Frequency in Hz"])
    ).firstMatch
    for _ in 0..<4 where !field.isHittable { app.swipeUp() }
    return field
  }
}
