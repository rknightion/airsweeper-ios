import CoreGraphics
import UniformTypeIdentifiers
import XCTest

final class EntityScreenTests: XCTestCase {
  @MainActor func testLight() throws { try visit("light") }
  @MainActor func testDark() throws { try visit("dark") }
  @MainActor func testLargestText() throws { try visit("largest") }

  @MainActor func testDeviceDirectoryRetries() throws {
    let app = XCUIApplication()
    app.launchArguments = ["-fixture-light", "-fixture-entities", "-fixture-device-paging"]
    app.launch()
    defer { app.terminate() }

    let day = app.buttons["Day"]
    XCTAssertTrue(day.waitForExistence(timeout: 30))
    day.tap()
    try expectPage("Daily summary", in: app)
    try tap("device-directory-sensors", in: app)
    try expectPage("Sensors", in: app)
    _ = try locate("Workshop sensor", in: app)
    try tap("Load more", in: app)
    _ = try locate("Sensor page temporarily unavailable", in: app)
    try tap("Try again", in: app)
    _ = try locate("Extra sensor", in: app)
    XCTAssertTrue(controls("Workshop sensor", in: app).firstMatch.exists)

    try tap("Load more", in: app)
    _ = try locate("Sensor page expired", in: app)
    try tap("Try again", in: app)
    XCTAssertTrue(
      controls("Updated workshop sensor", in: app).firstMatch.waitForExistence(timeout: 8),
      "Expired sensor pagination did not restart at page one")
    XCTAssertFalse(controls("Workshop sensor", in: app).firstMatch.exists)
    XCTAssertFalse(controls("Extra sensor", in: app).firstMatch.exists)

    try back(app)
    try expectPage("Daily summary", in: app)
    try tap("device-directory-meters", in: app)
    try expectPage("Meters", in: app)
    _ = try locate("Practice meter", in: app)
    try tap("Load more", in: app)
    _ = try locate("Meter page belongs to another search", in: app)
    try tap("Try again", in: app)
    XCTAssertTrue(
      controls("Updated practice meter", in: app).firstMatch.waitForExistence(timeout: 8),
      "Rejected meter pagination did not restart at page one")
    XCTAssertFalse(controls("Practice meter", in: app).firstMatch.exists)
  }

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

    try tap("Talkgroups (1)", in: app)
    try tap("EX-G1", in: app)
    try expectPage("EX-G1", in: app)
    XCTAssertFalse(app.buttons["Day"].isHittable, "Day tab still covers the pushed report")
    _ = try locate("Hourly activity chart", in: app, elementType: .any)
    capture(app, "\(style)-talkgroup")
    if style == "light" {
      try app.performAccessibilityAudit()
      XCTAssertTrue(
        app.descendants(matching: .any).matching(
          NSPredicate(format: "label == %@", "Hourly activity chart")
        ).firstMatch.exists,
        "Hourly activity chart should be exposed to accessibility")
      try tap("Name suggestions", in: app)
      try expectPage("Name suggestions", in: app)
      _ = try locate("This viewer is read-only.", in: app)
      XCTAssertFalse(controls("Accept name", in: app).firstMatch.exists)
      XCTAssertFalse(controls("Refuse suggestion", in: app).firstMatch.exists)
      try back(app)
      try expectPage("EX-G1", in: app)
    }
    let hourlyScale = try locate("Items per hour:", in: app, upwards: true)
    XCTAssertTrue(hourlyScale.label.contains("23:00 UTC"))
    _ = try locate("Hourly counts", in: app)
    try tap("EX-R1", in: app, upwards: true)
    try expectPage("EX-R1", in: app, failure: "Radio contact did not open EX-R1")
    _ = try locate("Hourly activity chart", in: app, elementType: .any)
    capture(app, "\(style)-radio")
    _ = try locate("Hourly counts", in: app)
    try tap("entity-all-calls", in: app, upwards: true)
    try expectPage("All calls", in: app)
    _ = try locate("Workshop check", in: app)
    capture(app, "\(style)-radio-calls")
    try back(app)
    try expectPage("EX-R1", in: app)
    try tap("Name suggestions", in: app)
    try expectPage("Name suggestions", in: app)
    _ = try locate("Suggested: Garden radio", in: app)
    capture(app, "\(style)-name-suggestions")
    if style == "light" {
      try tap("Refuse suggestion: Garden radio", in: app)
      let refuse = app.buttons["Refuse"]
      XCTAssertTrue(refuse.waitForExistence(timeout: 5))
      refuse.tap()
      _ = try locate("Suggestion refused.", in: app, upwards: true)
      try tap("Accept name: Workshop radio", in: app)
      _ = try locate("Name accepted.", in: app, upwards: true)
    }
    try back(app)
    try expectPage("EX-R1", in: app)
    if style == "light" {
      _ = try locate("Workshop radio (EX-R1)", in: app, upwards: true)
    }
    try back(app)
    try expectPage("EX-G1", in: app)
    try back(app)
    try expectPage("Daily summary", in: app)

    try tap("Reporting devices", in: app)
    try tap("EX-S1", in: app)
    try expectPage("EX-S1", in: app)
    XCTAssertFalse(app.buttons["Day"].isHittable, "Day tab still covers the pushed report")
    _ = try locate("Workshop sensor (EX-S1)", in: app)
    _ = try locate("temperature readings chart", in: app, elementType: .any)
    capture(app, "\(style)-sensor-chart")
    if style == "light" { try app.performAccessibilityAudit() }
    let measured = try locate("Last measured", in: app, upwards: true)
    XCTAssertTrue(
      (measured.value as? String)?.contains("16:00") == true || measured.label.contains("16:00"))
    let sensorScale = try locate("Scale:", in: app)
    XCTAssertTrue(sensorScale.label.contains("10 °C to 22 °C"))
    _ = try locate("Lines stop at gaps", in: app)
    try tap("Reading values", in: app)
    _ = try locate("Gap in readings", in: app)
    try back(app)
    try expectPage("Daily summary", in: app)

    try tap("device-directory-sensors", in: app, upwards: true)
    try expectPage("Sensors", in: app)
    _ = try locate("Workshop sensor", in: app)
    capture(app, "\(style)-sensors")
    try back(app)
    try expectPage("Daily summary", in: app)
    try tap("device-directory-meters", in: app)
    try expectPage("Meters", in: app)
    _ = try locate("Practice meter", in: app)
    capture(app, "\(style)-meters")
    try tap("Practice meter", in: app)
    try expectPage("EX-M1", in: app)
    _ = try locate("energy reading ranges chart", in: app, elementType: .any)
    capture(app, "\(style)-meter-chart")
    _ = try locate("Ranges show the lowest", in: app)
    try back(app)
    try expectPage("Meters", in: app)
    try back(app)
    try expectPage("Daily summary", in: app)

    XCTAssertTrue(app.buttons["Day"].isHittable, "Day must restore its tabs after returning")
    try tap("Bands recorded", in: app)
    _ = try locate("Recorded for", in: app)
    capture(app, "\(style)-day-band-coverage")
  }

  @MainActor private func expectPage(
    _ title: String, in app: XCUIApplication, failure: String? = nil
  ) throws {
    guard app.navigationBars[title].waitForExistence(timeout: 15) else {
      capture(app, "entity-wrong-destination")
      throw NavigationFailure.wrongPage(failure ?? "Expected \(title)")
    }
  }

  private enum NavigationFailure: Error {
    case wrongPage(String)
  }

  @MainActor private func tap(_ text: String, in app: XCUIApplication, upwards: Bool = false) throws
  {
    try locate(text, in: app, upwards: upwards, elementType: .button).tap()
  }

  @MainActor private func controls(_ text: String, in app: XCUIApplication) -> XCUIElementQuery {
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text))
  }

  @MainActor private func locate(
    _ text: String, in app: XCUIApplication, upwards: Bool = false,
    elementType: XCUIElement.ElementType = .any
  ) throws -> XCUIElement {
    let candidates = app.descendants(matching: elementType).matching(
      NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", text, text))
    _ = candidates.firstMatch.waitForExistence(timeout: 2)
    let navigation = app.navigationBars.firstMatch
    let tabs = app.tabBars.firstMatch
    for towardsTop in [upwards, !upwards] {
      for _ in 0..<12 {
        let frame = app.frame
        let top = (navigation.exists ? navigation.frame.maxY : frame.minY) + 10
        let bottom = (tabs.exists ? tabs.frame.minY : frame.maxY) - 10
        if let visible = candidates.allElementsBoundByIndex.first(where: {
          (elementType != .button || ($0.isEnabled && $0.isHittable))
            && !$0.frame.isEmpty && (top..<max(bottom, top)).contains($0.frame.midY)
        }) {
          return visible
        }

        // A row can be in the hierarchy but sit under a bar. Drag inside the list, not from the bar.
        let start = top + (bottom - top) * (towardsTop ? 0.22 : 0.80)
        let end = top + (bottom - top) * (towardsTop ? 0.80 : 0.22)
        let from = app.coordinate(
          withNormalizedOffset: CGVector(dx: 0.5, dy: (start - frame.minY) / frame.height))
        let to = app.coordinate(
          withNormalizedOffset: CGVector(dx: 0.5, dy: (end - frame.minY) / frame.height))
        from.press(
          forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.15)
      }
    }
    capture(app, "entity-navigation-failure")
    return try XCTUnwrap(nil, "No visible \(text) in \(app.debugDescription)")
  }

  @MainActor private func back(_ app: XCUIApplication) throws {
    let buttons = app.navigationBars.firstMatch.buttons
    let back = buttons.matching(identifier: "BackButton").firstMatch
    try XCTUnwrap(
      back.exists ? back : buttons.allElementsBoundByIndex.first { $0.label != "Refresh" },
      "Expected a navigation back button"
    ).tap()
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let screenshot = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    screenshot.name = "\(name).png"
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }
}
