import UniformTypeIdentifiers
import XCTest

final class AlertActionUITests: XCTestCase {
  @MainActor func testLightAlertActions() { visit("light") }
  @MainActor func testDarkAlertActions() { visit("dark") }
  @MainActor func testLargestTextAlertActions() { visit("largest") }

  @MainActor private func visit(_ style: String) {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-alert-action-fixture", "-AppleLanguages", "(en)", "-AppleLocale",
      "en_GB",
    ]
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    defer { app.terminate() }

    let tab = app.buttons["Alerts"]
    guard tap(tab, in: app) else { return }
    let row = app.descendants(matching: .any)["alert-rule"].firstMatch
    guard tap(row, in: app) else { return }
    let snooze = app.buttons["Snooze for 1 hour"]
    guard snooze.waitForExistence(timeout: 15) else {
      XCTFail("Missing snooze action")
      return
    }
    if !snooze.isHittable { app.swipeUp() }
    let screenshot = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    screenshot.name = "alert-actions-\(style).png"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit()) }

    guard tap(snooze, in: app) else { return }
    let conflict = app.descendants(matching: .any).matching(
      NSPredicate(format: "label BEGINSWITH %@", "The alert changed in the viewer")
    ).firstMatch
    XCTAssertTrue(conflict.waitForExistence(timeout: 15))
    XCTAssertTrue(app.navigationBars["Updated example arrival"].waitForExistence(timeout: 15))
    XCTAssertFalse(app.buttons["End snooze"].exists, "The stale action must not be replayed")

    guard tap(snooze, in: app) else { return }
    XCTAssertTrue(app.buttons["End snooze"].waitForExistence(timeout: 15))
    let mark = app.buttons["Mark as seen"]
    guard tap(mark, in: app) else { return }
    let seen = app.staticTexts.matching(
      NSPredicate(format: "label BEGINSWITH %@", "Previously seen")
    ).firstMatch
    XCTAssertTrue(seen.waitForExistence(timeout: 15))
    XCTAssertTrue(mark.waitForNonExistence(timeout: 15))
  }

  @MainActor private func tap(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
    guard element.waitForExistence(timeout: 15) else {
      XCTFail("Missing \(element)")
      return false
    }
    if !element.isHittable { app.swipeUp() }
    guard element.isHittable else {
      XCTFail("Cannot reach \(element)")
      return false
    }
    element.tap()
    return true
  }
}
