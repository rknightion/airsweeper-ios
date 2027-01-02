import UniformTypeIdentifiers
import XCTest

final class FilterSheetTests: XCTestCase {
  private let frequencyHints = [
    "One frequency: leave Below empty.",
    "Range: fill in both fields.",
  ]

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

  @MainActor func testFiltersButtonAnnouncesNoFiltersOnLaunch() {
    let app = launch("light")
    defer { app.terminate() }
    let filters = app.buttons["Filters"]
    guard filters.waitForExistence(timeout: 30) else {
      return XCTFail("The Filters button is missing")
    }
    XCTAssertEqual(
      filters.value as? String, "None", "Filters should announce when none are applied")
  }

  @MainActor func testLightFilterChoices() throws { try visitChoices("light") }
  @MainActor func testDarkFilterChoices() throws { try visitChoices("dark") }
  @MainActor func testLargestTextFilterChoices() throws {
    let standard = launchFilters()
    XCTAssertTrue(frequencyField(in: standard).isHittable)
    let standardHeights = frequencyHintHeights(in: standard)
    standard.terminate()
    try visitChoices("largest", standardHeights: standardHeights)
  }

  @MainActor func testLatestDayBlocksApplyWhilePending() {
    let app = launchFilters(arguments: ["-fixture-day-pending"])
    defer { app.terminate() }
    let form = app.collectionViews.firstMatch
    let latest = form.buttons["Latest recorded day"].firstMatch
    guard revealInForm(latest, in: form, attempts: 6) else {
      return XCTFail("The latest recorded day button is not reachable")
    }
    latest.tap()
    let pending = form.descendants(matching: .any)["Finding the latest recorded day"].firstMatch
    guard pending.waitForExistence(timeout: 10) else {
      return XCTFail("Missing latest-day progress")
    }
    let apply = app.buttons["Apply"]
    XCTAssertFalse(apply.isEnabled, "Apply must wait for the latest recorded day")
    XCTAssertTrue(app.buttons["Cancel"].isEnabled)

    let from = form.switches["From"].firstMatch
    // SwiftUI exposes a full-width accessibility row and the actual switch inside it.
    let toggle = from.switches.firstMatch
    let viewport = form.frame.intersection(app.frame)
    func fullyVisible() -> Bool {
      guard toggle.isHittable else { return false }
      let frame = toggle.frame
      return !frame.isEmpty && viewport.contains(frame)
    }
    var visible = fullyVisible()
    for _ in 0..<4 {
      if visible { break }
      form.swipeUp(velocity: .slow)
      visible = fullyVisible()
    }
    guard visible else { return XCTFail("The From switch itself is not fully visible") }
    toggle.tap()
    XCTAssertTrue(pending.waitForNonExistence(timeout: 10), "Manual dates supersede the lookup")
    XCTAssertTrue(apply.isEnabled, "The explicit date must be ready to apply")
    XCTAssertEqual(from.value as? String, "1")
    let before = form.switches["Before"].firstMatch
    guard revealInForm(before, in: form) else {
      return XCTFail("The Before control is not reachable")
    }
    XCTAssertEqual(before.value as? String, "0", "The cancelled reply must not set an end date")
  }

  @MainActor func testLatestDayCanRetryAfterFailure() {
    let app = launchFilters(arguments: ["-fixture-day-retry"])
    defer { app.terminate() }
    let form = app.collectionViews.firstMatch
    let latest = form.buttons["Latest recorded day"].firstMatch
    guard revealInForm(latest, in: form, attempts: 6) else {
      return XCTFail("The latest recorded day button is not reachable")
    }
    latest.tap()
    let problem = form.staticTexts["The latest day is unavailable. You can still choose dates."]
    XCTAssertTrue(problem.waitForExistence(timeout: 10))
    let apply = app.buttons["Apply"]
    XCTAssertTrue(apply.isEnabled, "A failed lookup must release Apply")
    XCTAssertTrue(latest.isEnabled, "A failed lookup must allow retry")
    latest.tap()
    let enabled = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "enabled == YES"), object: apply)
    guard XCTWaiter.wait(for: [enabled], timeout: 10) == .completed else {
      return XCTFail("Apply did not become enabled after retry")
    }
    XCTAssertFalse(problem.exists)
    apply.tap()
    let chip = app.collectionViews.firstMatch.buttons.matching(
      NSPredicate(
        format: "label BEGINSWITH %@ AND label CONTAINS %@", "Remove From ", " to before ")
    ).firstMatch
    XCTAssertTrue(app.revealResult(chip), "The retry must apply both recording-day bounds")
  }

  @MainActor func testRefusedSearchOffersSuggestedDates() {
    let app = launch("light")
    let search = app.searchFields.firstMatch
    guard search.waitForExistence(timeout: 15) else {
      XCTFail("The search field is missing")
      return
    }
    search.tap()
    search.typeText("suggest time\n")
    let all = app.descendants(matching: .any)
    let reason = all.matching(
      NSPredicate(format: "label CONTAINS %@", "Choose a recording day first.")
    ).firstMatch
    let offer = app.buttons["Use suggested dates"]
    guard app.revealResult(reason), app.revealResult(offer) else {
      XCTFail("The refused search did not show the viewer's reason and offer its dates")
      return
    }
    offer.tap()
    let row = all.matching(
      NSPredicate(format: "label CONTAINS %@", "Suggested day match")
    ).firstMatch
    XCTAssertTrue(app.revealResult(row))
    XCTAssertFalse(offer.exists)
  }

  @MainActor private func visitChoices(_ style: String, standardHeights: [String: CGFloat]? = nil)
    throws
  {
    let app = launchFilters(style)
    defer { app.terminate() }
    XCTAssertTrue(frequencyField(in: app).isHittable)
    let form = app.collectionViews.firstMatch
    capture(app, "\(style)-filter-sheet")
    if style == "light" {
      for text in frequencyHints {
        XCTAssertTrue(
          form.staticTexts[text].exists, "The frequency hint must be accessible: \(text)")
      }
      XCTAssertNoThrow(try app.performAccessibilityAudit())
    }
    if let standardHeights {
      let largestHeights = frequencyHintHeights(in: app)
      for text in frequencyHints {
        if let standard = standardHeights[text], let largest = largestHeights[text] {
          XCTAssertGreaterThan(largest, standard, "The frequency hint must grow: \(text)")
        }
      }
    }

    let link = form.buttons["filter-choices-Signal types"].firstMatch
    guard revealInForm(link, in: form, attempts: 6) else {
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
    guard app.revealResult(first), app.revealResult(second),
      app.revealResult(first, towardsTop: true)
    else {
      XCTFail("Each selected signal type should have a separate removal chip")
      return
    }
    capture(app, "\(style)-filter-chips")
    first.tap()
    XCTAssertTrue(first.waitForNonExistence(timeout: 10))
    XCTAssertTrue(app.revealResult(second))
    let clear = app.buttons["Clear all filters"]
    guard app.revealResult(clear) else { return XCTFail("Missing Clear all filters after removal") }
    clear.tap()
    XCTAssertTrue(second.waitForNonExistence(timeout: 10))
    XCTAssertEqual(app.buttons["Filters"].value as? String, "None")
  }

  @MainActor private func frequencyHintHeights(in app: XCUIApplication) -> [String: CGFloat] {
    let form = app.collectionViews.firstMatch
    let lower = form.textFields["Below (MHz)"].firstMatch
    var heights: [String: CGFloat] = [:]
    for (index, text) in frequencyHints.enumerated() {
      if index == 1 {
        XCTAssertTrue(revealInForm(lower, in: form), "The upper frequency input is not reachable")
      }
      let hint = form.staticTexts[text].firstMatch
      guard revealInForm(hint, in: form) else {
        XCTFail("The frequency hint must be reachable: \(text)")
        return heights
      }
      heights[text] = hint.frame.height
    }
    return heights
  }

  @MainActor private func revealInForm(
    _ element: XCUIElement, in form: XCUIElement, attempts: Int = 4
  )
    -> Bool
  {
    for _ in 0..<attempts {
      if element.isHittable { return true }
      form.swipeUp(velocity: .slow)
    }
    return element.isHittable
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let image = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    image.name = "\(name).png"
    image.lifetime = .keepAlways
    add(image)
  }

  @MainActor private func launch(_ style: String, arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments =
      [
        "-fixture-\(style)", "-fixture-filters", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
      ] + arguments
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    return app
  }

  @MainActor private func launchFilters(_ style: String = "light", arguments: [String] = [])
    -> XCUIApplication
  {
    let app = launch(style, arguments: arguments)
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
