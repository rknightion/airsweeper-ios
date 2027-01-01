import UniformTypeIdentifiers
import XCTest

final class ListLifecycleUITests: XCTestCase {
  @MainActor func testArrivalRetriesAfterFailure() {
    let app = launch("retry")
    defer { app.terminate() }
    let arrivals = app.buttons["Show new matches (1)"]
    XCTAssertTrue(
      arrivals.waitForExistence(timeout: 15),
      "Arrivals should retry after a failed check")
  }

  @MainActor func testContinueAnEmptyPage() {
    let app = launch("continue")
    defer { app.terminate() }
    XCTAssertTrue(label("Test call", in: app).waitForExistence(timeout: 10))
    let total = app.collectionViews.firstMatch.staticTexts.matching(
      NSPredicate(format: "identifier == %@ AND label == %@", "results-count", "2 matches")
    ).firstMatch
    XCTAssertTrue(total.waitForExistence(timeout: 10))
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

  @MainActor func testPositionSurvivesRefreshAndReturningFromAnItem() {
    let app = launch("position")
    defer { app.terminate() }
    XCTAssertTrue(label("Example row 1", in: app).waitForExistence(timeout: 10))
    let original = label("Example row 21", in: app)
    for _ in 0..<12 {
      if original.isHittable { break }
      app.swipeUp(velocity: .slow)
    }
    guard original.isHittable else { return XCTFail("The next page did not appear near the end") }
    app.buttons["Refresh"].tap()
    let updated = label("Updated row 21", in: app)
    XCTAssertTrue(updated.waitForExistence(timeout: 10))
    guard updated.isHittable else { return XCTFail("Refreshing lost the visible rows") }
    updated.tap()
    let detail = app.navigationBars["Example detail"]
    guard detail.waitForExistence(timeout: 10) else { return XCTFail("Missing item detail") }
    detail.buttons.firstMatch.tap()
    XCTAssertTrue(updated.waitForExistence(timeout: 10))
    XCTAssertTrue(updated.isHittable, "Back should restore the visible rows")
  }

  @MainActor func testOffscreenSearchIgnoresArrivalHints() {
    let app = launch("visibility")
    defer { app.terminate() }
    XCTAssertTrue(label("Show new matches", in: app).waitForExistence(timeout: 10))
    let day = app.buttons["Day"].firstMatch
    guard day.waitForExistence(timeout: 10) else { return XCTFail("Missing Day tab") }
    day.tap()
    let pending = label("preparing this day", in: app)
    XCTAssertTrue(pending.waitForExistence(timeout: 10))
    // Allow multiple arrival hints to reach the app while Search is not the selected tab.
    let premature = XCTNSPredicateExpectation(predicate: NSPredicate(value: false), object: nil)
    XCTAssertEqual(XCTWaiter.wait(for: [premature], timeout: 3), .timedOut)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
      .press(
        forDuration: 0.1,
        thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
    XCTAssertTrue(
      label("No recordings this day", in: app).waitForExistence(timeout: 10),
      "Pull to refresh should succeed without an offscreen arrivals check")
  }

  @MainActor func testAlertsRefreshOnReturnAndForeground() {
    let app = launch("alerts-revisit")
    defer { app.terminate() }
    let alerts = app.buttons["Alerts"].firstMatch
    guard alerts.waitForExistence(timeout: 15) else { return XCTFail("Missing Alerts tab") }
    alerts.tap()
    guard label("No alerts", in: app).waitForExistence(timeout: 10) else {
      return XCTFail("The first Alerts visit should show the empty inbox")
    }
    app.buttons["Day"].firstMatch.tap()
    guard label("Latest recording day", in: app).waitForExistence(timeout: 10) else {
      return XCTFail("Missing Day content")
    }
    alerts.tap()
    guard label("New rule after tab return", in: app).waitForExistence(timeout: 10) else {
      return XCTFail("Alerts should refresh when returning to the tab")
    }
    XCUIDevice.shared.press(.home)
    app.activate()
    XCTAssertTrue(
      label("New rule after foreground", in: app).waitForExistence(timeout: 10),
      "Alerts should refresh when the app returns to the foreground")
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
    let count = "Counting matches · 1 so far"
    let latest = "Latest recording day"
    let noAlerts = "No alerts"
    // Match both in one existence query. Reading the label separately forces another
    // accessibility snapshot, whose retries can outlast the wait timeout.
    let provisional = app.collectionViews.firstMatch.staticTexts.matching(
      NSPredicate(format: "identifier == %@ AND label == %@", "results-count", count)
    ).firstMatch
    let emptyInbox = app.staticTexts
      .matching(NSPredicate(format: "label BEGINSWITH %@", noAlerts)).firstMatch
    // Leave the launch list before querying its rows. Loading Day first gives Search
    // a real disappear/appear cycle and exercises its interrupted count on return.
    for (tab, text, content) in [
      ("Day", latest, app.buttons[latest].firstMatch),
      ("Search", count, provisional),
      ("Calls", count, provisional),
      ("Alerts", noAlerts, emptyInbox),
    ] {
      let button = app.buttons.matching(identifier: tab).firstMatch
      guard button.waitForExistence(timeout: 15) else { return XCTFail("Missing \(tab) tab") }
      button.tap()
      // Search and Calls share the same count. Confirm the selected screen first.
      let onTab = app.navigationBars[tab].firstMatch.waitForExistence(timeout: 15)
      let appeared = onTab && content.waitForExistence(timeout: 15)
      let attachment = XCTAttachment(
        data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
      attachment.name = "\(style)-lists-\(tab).png"
      attachment.lifetime = .keepAlways
      add(attachment)
      XCTAssertTrue(onTab, "\(style): Expected the \(tab) screen")
      XCTAssertTrue(appeared, "\(tab): \(text)")
      if style == "light", tab == "Calls" {
        XCTAssertFalse(
          app.buttons["filtered-position-map"].exists, "Calls must not offer Map results")
      }
      if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit(), tab) }
    }
  }
}
