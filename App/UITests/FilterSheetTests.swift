import UniformTypeIdentifiers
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

  @MainActor func testLightFilterChoices() throws { try visitChoices("light") }
  @MainActor func testDarkFilterChoices() throws { try visitChoices("dark") }
  @MainActor func testLargestTextFilterChoices() throws { try visitChoices("largest") }

  @MainActor func testRefusedSearchOffersSuggestedDates() {
    let app = launch("light")
    let search = app.searchFields.firstMatch
    guard search.waitForExistence(timeout: 15) else {
      XCTFail("The search field is missing")
      return
    }
    search.tap()
    search.typeText("suggest time\n")
    let offer = app.buttons["Use suggested dates"]
    guard offer.waitForExistence(timeout: 15) else {
      XCTFail("The refused search did not offer the viewer's dates")
      return
    }
    offer.tap()
    let row = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@", "Suggested day match")
    ).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 15))
    XCTAssertFalse(offer.exists)
  }

  @MainActor private func visitChoices(_ style: String) throws {
    let app = launchFilters(style)
    defer { app.terminate() }
    XCTAssertTrue(frequencyField(in: app).isHittable)
    capture(app, "\(style)-filter-sheet")
    if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit()) }

    let link = app.descendants(matching: .any)["filter-choices-Signal types"].firstMatch
    for _ in 0..<6 where !link.isHittable { app.swipeUp() }
    guard link.isHittable else {
      XCTFail("The signal type picker is not reachable")
      return
    }
    link.tap()
    let digital = app.buttons["filter-choice-value-example"]
    let tone = app.buttons["filter-choice-value-demo"]
    guard digital.waitForExistence(timeout: 15), tone.waitForExistence(timeout: 15) else {
      XCTFail("The type picker did not show both viewer choices")
      return
    }
    capture(app, "\(style)-filter-choices")
    if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit()) }
    digital.tap()
    for _ in 0..<3 where !tone.isHittable { app.swipeUp() }
    tone.tap()
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons["Apply"].tap()
    let first = app.buttons["Remove Type: Example digital"]
    let second = app.buttons["Remove Type: Demo tone"]
    guard first.waitForExistence(timeout: 15), second.waitForExistence(timeout: 15) else {
      XCTFail("Each selected signal type should have a separate removal chip")
      return
    }
    capture(app, "\(style)-filter-chips")
    first.tap()
    XCTAssertTrue(first.waitForNonExistence(timeout: 10))
    XCTAssertTrue(second.exists)
    app.buttons["Clear all filters"].tap()
    XCTAssertTrue(second.waitForNonExistence(timeout: 10))
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let image = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    image.name = "\(name).png"
    image.lifetime = .keepAlways
    add(image)
  }

  @MainActor private func launch(_ style: String) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-fixture-filters", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    return app
  }

  @MainActor private func launchFilters(_ style: String = "light") -> XCUIApplication {
    let app = launch(style)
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
