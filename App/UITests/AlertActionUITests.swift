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
    guard reveal(snooze, in: app) else { return }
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
    guard reveal(conflict, in: app, towardsTop: true) else { return }
    XCTAssertTrue(app.navigationBars["Updated example arrival"].waitForExistence(timeout: 15))
    let endSnooze = app.buttons["End snooze"]
    // At the largest size the conflict notice pushes the action rows out of the lazy list.
    guard reveal(snooze, in: app) else { return }
    XCTAssertFalse(endSnooze.exists, "The stale action must not be replayed")

    guard tap(snooze, in: app), reveal(endSnooze, in: app) else { return }
    let mark = app.buttons["Mark as seen"]
    guard tap(mark, in: app, towardsTop: true) else { return }
    let seen = app.staticTexts.matching(
      NSPredicate(format: "label BEGINSWITH %@", "Previously seen")
    ).firstMatch
    guard reveal(seen, in: app), reveal(endSnooze, in: app, towardsTop: true) else { return }
    XCTAssertTrue(mark.waitForNonExistence(timeout: 15))
  }

  @MainActor private func reveal(
    _ element: XCUIElement, in app: XCUIApplication, towardsTop: Bool = false,
    file: StaticString = #filePath, line: UInt = #line
  ) -> Bool {
    if app.revealResult(element, towardsTop: towardsTop)
      || app.revealResult(element, towardsTop: !towardsTop)
    {
      return true
    }
    XCTFail("Cannot reach \(element)", file: file, line: line)
    return false
  }

  @MainActor private func tap(
    _ element: XCUIElement, in app: XCUIApplication, towardsTop: Bool = false
  ) -> Bool {
    guard reveal(element, in: app, towardsTop: towardsTop) else { return false }
    let enabled = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "enabled == YES"), object: element)
    guard XCTWaiter.wait(for: [enabled], timeout: 10) == .completed else {
      XCTFail("Action did not become enabled: \(element)")
      return false
    }
    element.tap()
    return true
  }
}
