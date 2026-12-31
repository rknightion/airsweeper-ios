import UniformTypeIdentifiers
import XCTest

final class EntityScreenTests: XCTestCase {
  @MainActor func testLight() throws { try visit("light") }
  @MainActor func testDark() throws { try visit("dark") }
  @MainActor func testLargestText() throws { try visit("largest") }

  @MainActor private func visit(_ style: String) throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-fixture-entities", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    defer { app.terminate() }

    let day = app.buttons["Day"]
    XCTAssertTrue(day.waitForExistence(timeout: 30))
    day.tap()
    XCTAssertTrue(app.buttons["Latest recording day"].waitForExistence(timeout: 15))

    try locate("Talkgroups (1)", in: app).tap()
    try locate("EX-G1", in: app).tap()
    XCTAssertTrue(app.navigationBars["EX-G1"].waitForExistence(timeout: 15))
    _ = try locate("Hourly counts", in: app)
    capture(app, "\(style)-talkgroup")
    if style == "light" {
      try app.performAccessibilityAudit()
      XCTAssertTrue(
        app.descendants(matching: .any).matching(
          NSPredicate(format: "label == %@", "Hourly activity chart")
        ).firstMatch.exists,
        "Hourly activity chart should be exposed to accessibility")
      try locate("Name suggestions", in: app).tap()
      XCTAssertTrue(app.staticTexts["This viewer is read-only."].waitForExistence(timeout: 15))
      XCTAssertFalse(app.buttons["Accept name"].exists)
      XCTAssertFalse(app.buttons["Refuse suggestion"].exists)
      back(app)
    }
    try locate("EX-R1", in: app, upwards: true).tap()
    XCTAssertTrue(
      app.navigationBars["EX-R1"].waitForExistence(timeout: 15),
      "Radio contact did not open EX-R1")
    _ = try locate("Hourly counts", in: app)
    capture(app, "\(style)-radio")
    try locate("All calls", in: app, upwards: true).tap()
    XCTAssertTrue(matching("Workshop check", in: app).firstMatch.waitForExistence(timeout: 15))
    capture(app, "\(style)-radio-calls")
    back(app)
    try locate("Name suggestions", in: app).tap()
    _ = try locate("Suggested: Garden radio", in: app)
    capture(app, "\(style)-name-suggestions")
    if style == "light" {
      try locate("Refuse suggestion", in: app).tap()
      let refuse = app.buttons["Refuse"]
      XCTAssertTrue(refuse.waitForExistence(timeout: 5))
      refuse.tap()
      _ = try locate("Suggestion refused.", in: app, upwards: true)
      try locate("Accept name", in: app).tap()
      _ = try locate("Name accepted.", in: app, upwards: true)
    }
    back(app)
    if style == "light" {
      XCTAssertTrue(app.navigationBars["Workshop radio (EX-R1)"].waitForExistence(timeout: 15))
    }
    back(app)
    back(app)

    try locate("Reporting devices", in: app).tap()
    try locate("EX-S1", in: app).tap()
    XCTAssertTrue(app.navigationBars["Workshop sensor (EX-S1)"].waitForExistence(timeout: 15))
    _ = try locate("Lines stop at gaps", in: app)
    capture(app, "\(style)-sensor-chart")
    if style == "light" { try app.performAccessibilityAudit() }
    try locate("Reading values", in: app).tap()
    _ = try locate("Gap in readings", in: app)
    back(app)

    try locate("device-directory-sensors", in: app, upwards: true).tap()
    _ = try locate("Workshop sensor", in: app)
    capture(app, "\(style)-sensors")
    back(app)
    try locate("device-directory-meters", in: app).tap()
    _ = try locate("Practice meter", in: app)
    capture(app, "\(style)-meters")
    try locate("Practice meter", in: app).tap()
    _ = try locate("not continuous coverage", in: app)
    capture(app, "\(style)-meter-chart")
    back(app)
    back(app)

    try locate("Bands recorded", in: app).tap()
    _ = try locate("Recorded for", in: app)
    capture(app, "\(style)-day-band-coverage")
  }

  @MainActor private func locate(_ text: String, in app: XCUIApplication, upwards: Bool = false)
    throws -> XCUIElement
  {
    let candidates = matching(text, in: app)
    _ = candidates.firstMatch.waitForExistence(timeout: 1)
    for _ in 0..<12 {
      if let visible = candidates.allElementsBoundByIndex.first(where: \.isHittable) {
        return visible
      }
      if upwards { app.swipeDown() } else { app.swipeUp() }
    }
    capture(app, "entity-navigation-failure")
    return try XCTUnwrap(nil, "No visible \(text) in \(app.debugDescription)")
  }

  @MainActor private func matching(_ text: String, in app: XCUIApplication) -> XCUIElementQuery {
    app.descendants(matching: .any)
      .matching(NSPredicate(format: "identifier == %@ OR label CONTAINS %@", text, text))
  }

  @MainActor private func back(_ app: XCUIApplication) {
    app.navigationBars.firstMatch.buttons.firstMatch.tap()
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let screenshot = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    screenshot.name = "\(name).png"
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }
}
