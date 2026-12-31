import UniformTypeIdentifiers
import XCTest

final class ListLifecycleUITests: XCTestCase {
  @MainActor func testArrivalRetriesAfterFailure() {
    let app = launch("retry")
    defer { app.terminate() }
    XCTAssertTrue(
      label("Show new matches", in: app).waitForExistence(timeout: 55),
      "Arrivals should retry after a failed check")
  }

  @MainActor func testContinueAnEmptyPage() {
    let app = launch("continue")
    defer { app.terminate() }
    XCTAssertTrue(label("Test call", in: app).waitForExistence(timeout: 10))
    XCTAssertTrue(label("2 matches", in: app).waitForExistence(timeout: 10))
  }

  @MainActor func testStopAndResumeAnEmptyPage() {
    let app = launch("stop")
    defer { app.terminate() }
    let stop = app.buttons["Stop"]
    guard stop.waitForExistence(timeout: 10) else { return XCTFail("Missing Stop for empty page") }
    stop.tap()
    XCTAssertFalse(label("Test call", in: app).exists)
    let resume = app.buttons["Load more"]
    guard resume.waitForExistence(timeout: 5) else { return XCTFail("Missing manual continuation") }
    resume.tap()
    XCTAssertTrue(label("Test call", in: app).waitForExistence(timeout: 10))
  }

  @MainActor func testExpiredListCanRestart() {
    let app = launch("expiry")
    defer { app.terminate() }
    let retry = app.buttons["Try again"]
    guard retry.waitForExistence(timeout: 10) else {
      return XCTFail("Missing expired list recovery")
    }
    XCTAssertTrue(label("This list expired", in: app).exists)
    retry.tap()
    XCTAssertTrue(label("Fresh example", in: app).waitForExistence(timeout: 10))
  }

  @MainActor func testLightLists() { visitLists("light") }
  @MainActor func testDarkLists() { visitLists("dark") }
  @MainActor func testLargestTextLists() { visitLists("largest") }

  @MainActor private func launch(_ scenario: String, style: String = "light") -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-list-fixture-\(scenario)", "-AppleLanguages", "(en)",
      "-AppleLocale", "en_GB",
    ]
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    return app
  }

  @MainActor private func label(_ text: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
      .firstMatch
  }

  @MainActor private func visitLists(_ style: String) {
    let app = launch("screens", style: style)
    defer { app.terminate() }
    for (tab, text) in [
      ("Search", "Counting matches"), ("Calls", "Counting matches"),
      ("Day", "Latest recording day"), ("Alerts", "No alerts"),
    ] {
      if tab != "Search" {
        let button = app.buttons.matching(identifier: tab).firstMatch
        guard button.waitForExistence(timeout: 15) else { return XCTFail("Missing \(tab) tab") }
        button.tap()
      }
      let appeared = label(text, in: app).waitForExistence(timeout: 15)
      let attachment = XCTAttachment(
        data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
      attachment.name = "\(style)-lists-\(tab).png"
      attachment.lifetime = .keepAlways
      add(attachment)
      XCTAssertTrue(appeared, "\(tab): \(text)")
      if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit(), tab) }
    }
  }
}
