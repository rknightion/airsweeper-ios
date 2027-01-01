import UniformTypeIdentifiers
import XCTest

final class AlertActionUITests: XCTestCase {
  @MainActor func testLightAlertActions() { visit("light") }
  @MainActor func testDarkAlertActions() { visit("dark") }
  @MainActor func testLargestTextAlertActions() { visit("largest") }

  @MainActor func testDetailRowsGrowAtLargestTextSize() {
    let count = "Showing 0 examples"
    let search = "Explore the underlying search"
    var lightHeights: [CGFloat] = []
    for style in ["light", "largest"] {
      guard let app = launch(style) else { return }
      defer { Self.stop(app, style: style) }
      guard openRule(in: app) else { return }
      let rows = [
        (count, app.staticTexts.matching(NSPredicate(format: "label == %@", count)).firstMatch),
        (search, app.buttons.matching(NSPredicate(format: "label == %@", search)).firstMatch),
      ]
      for (index, (label, row)) in rows.enumerated() {
        guard reveal(row, in: app) else { return }
        let height = row.frame.height
        XCTAssertGreaterThan(height, 0, label)
        if style == "light" {
          lightHeights.append(height)
        } else {
          XCTAssertGreaterThan(height, lightHeights[index], "\(label) must grow with Dynamic Type")
        }
      }
    }
  }

  @MainActor private func visit(_ style: String) {
    guard let app = launch(style), openRule(in: app) else { return }
    if style == "largest" {
      guard app.navigationBars["Example arrival"].appears(within: 15) else {
        XCTFail("The alert rule title did not load")
        return
      }
      // Capture the full heading before scrolling to the actions.
      capture(app, "alert-title-largest")
    }
    let snooze = app.buttons["Snooze for 1 hour"]
    let mark = app.buttons["Mark as seen"]
    guard reveal(snooze, in: app) else { return }
    // The actions share a write gate; do not audit their transient disabled appearance.
    if style == "light", !waitUntilEnabled(mark) { return }
    capture(app, "alert-actions-\(style)")
    if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit()) }

    guard tap(snooze, in: app) else { return }
    guard app.navigationBars["Updated example arrival"].appears(within: 15) else {
      XCTFail("The updated alert did not load after the conflict")
      return
    }
    let conflict = app.staticTexts["alert-action-notice"].firstMatch
    guard reveal(conflict, in: app, towardsTop: true) else { return }
    XCTAssertEqual(
      conflict.label, "The alert changed in the viewer. Review the latest rule before trying again."
    )
    let endSnooze = app.buttons["End snooze"]
    // At the largest size the conflict notice can push the action rows off-screen.
    guard reveal(snooze, in: app) else { return }
    XCTAssertFalse(endSnooze.exists, "The stale action must not be replayed")

    guard tap(snooze, in: app), reveal(endSnooze, in: app) else { return }
    guard tap(mark, in: app, towardsTop: true) else { return }
    let seen = app.staticTexts.matching(
      NSPredicate(format: "label BEGINSWITH %@", "Previously seen")
    ).firstMatch
    guard reveal(seen, in: app), reveal(endSnooze, in: app, towardsTop: true) else { return }
    XCTAssertTrue(mark.waitForNonExistence(timeout: 15))
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let screenshot = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    screenshot.name = "\(name).png"
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }

  @MainActor private func launch(_ style: String) -> XCUIApplication? {
    let app = XCUIApplication()
    // Register cleanup before XCTest can stop the test inside launch().
    addTeardownBlock {
      await MainActor.run {
        let state = app.state
        print("Alert fixture (\(style)) at teardown: state \(state.rawValue)")
        if state != .notRunning { Self.stop(app, style: style) }
      }
    }
    app.launchArguments = [
      "-fixture-\(style)", "-alert-action-fixture", "-AppleLanguages", "(en)", "-AppleLocale",
      "en_GB",
    ]
    app.launchEnvironment["TZ"] = "UTC"
    if app.state != .notRunning { Self.stop(app, style: style) }
    let before = app.state
    print("Alert fixture (\(style)) before launch: state \(before.rawValue)")
    guard before == .notRunning else {
      XCTFail("Cannot launch the \(style) alert fixture while the previous app is running")
      return nil
    }
    app.launch()
    print("Alert fixture (\(style)) launch returned")
    let after = app.state
    guard after == .runningForeground else {
      XCTFail("The \(style) alert fixture did not reach the foreground (state \(after.rawValue))")
      return nil
    }
    return app
  }

  @MainActor private static func stop(_ app: XCUIApplication, style: String) {
    app.terminate()
    XCTAssertEqual(app.state, .notRunning, "The \(style) alert fixture did not stop")
  }

  @MainActor private func openRule(in app: XCUIApplication) -> Bool {
    guard tap(app.buttons["Alerts"], in: app) else { return false }
    return tap(app.buttons["alert-rule"].firstMatch, in: app)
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
    guard reveal(element, in: app, towardsTop: towardsTop), waitUntilEnabled(element) else {
      return false
    }
    element.tap()
    return true
  }

  @MainActor private func waitUntilEnabled(_ element: XCUIElement) -> Bool {
    // The expectation first polls after about a second.
    if element.exists && element.isEnabled { return true }
    let enabled = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "enabled == YES"), object: element)
    guard XCTWaiter.wait(for: [enabled], timeout: 10) == .completed else {
      XCTFail("Action did not become enabled: \(element)")
      return false
    }
    return true
  }
}
