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
    guard keyboard.waitForExistence(timeout: 5) else {
      XCTFail("Opening the frequency field did not show the keyboard")
      return
    }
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
    let names = ["Frequency in MHz", "Frequency in Hz"]
    let field = app.textFields.matching(
      NSPredicate(format: "label IN %@ OR placeholderValue IN %@", names, names)
    ).firstMatch
    guard app.navigationBars["Filters"].waitForExistence(timeout: 15) else {
      XCTFail("The Filters sheet did not open")
      return field
    }
    for _ in 0..<6 where !field.isHittable {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.74))
      let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.43))
      start.press(forDuration: 0.1, thenDragTo: end)
    }
    return field
  }
}
