import UniformTypeIdentifiers
import XCTest

final class MessagesDataTests: XCTestCase {
  @MainActor func testMessagesLight() { visit("light") }
  @MainActor func testMessagesDark() { visit("dark") }
  @MainActor func testMessagesLargestText() { visit("largest") }

  @MainActor func testAutomaticallyContinuesAfterEmptyPage() {
    let app = XCUIApplication()
    app.launchArguments = ["-fixture-light", "-fixture-messages", "-fixture-message-continuation"]
    app.launch()
    defer { app.terminate() }

    let day = app.buttons["Day"]
    guard day.waitForExistence(timeout: 30) else { return XCTFail("Day tab is missing") }
    day.tap()
    let entry = app.descendants(matching: .any)["day-messages-and-data"].firstMatch
    guard reveal(entry, in: app) else { return XCTFail("Day has no Messages and data entry") }
    entry.tap()
    XCTAssertTrue(app.navigationBars["Messages and data"].waitForExistence(timeout: 10))
    XCTAssertTrue(
      labelled("Second-page message", in: app).waitForExistence(timeout: 15),
      "Messages did not continue past the empty first page")
    XCTAssertFalse(app.staticTexts["No messages on this day."].exists)
  }

  @MainActor func testGroupedSearchWarnsBeforeOpeningBrowser() {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-light", "-fixture-groups", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
      "-results.conversations.order", "most_calls", "-results.conversations.speech", "YES",
    ]
    app.launch()
    defer { app.terminate() }

    let calls = app.buttons["Calls"].firstMatch
    guard calls.waitForExistence(timeout: 30) else { return XCTFail("Calls tab is missing") }
    calls.tap()
    let link = app.buttons["open-in-web-viewer"].firstMatch
    guard link.waitForExistence(timeout: 15) && link.isHittable else {
      return XCTFail("No web handoff for the loaded conversation list")
    }
    link.tap()
    let alert = app.alerts["Open in web viewer?"]
    guard alert.waitForExistence(timeout: 5) else { return XCTFail("No confirmation") }
    let warning = alert.staticTexts.matching(
      NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "default order", "history"))
    XCTAssertTrue(warning.firstMatch.exists)
    alert.buttons["Cancel"].tap()
    XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    XCTAssertTrue(link.isHittable)
  }

  @MainActor private func visit(_ style: String) {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-fixture-messages", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    defer { app.terminate() }

    let day = app.buttons["Day"]
    guard day.waitForExistence(timeout: 30) else { return XCTFail("Day tab is missing") }
    day.tap()
    let entry = app.descendants(matching: .any)["day-messages-and-data"].firstMatch
    guard reveal(entry, in: app) else { return XCTFail("Day has no Messages and data entry") }
    entry.tap()
    let message = labelled("Test handset", in: app)
    guard reveal(message, in: app) else { return XCTFail("No handset message") }
    XCTAssertTrue(reveal(labelled("Text: Not available", in: app), in: app))
    XCTAssertTrue(reveal(labelled("Payload: Incomplete", in: app), in: app))
    XCTAssertTrue(reveal(labelled("Header check passed", in: app), in: app))
    capture(app, "\(style)-messages-data-message")
    if style == "light" {
      XCTAssertNoThrow(try app.performAccessibilityAudit())
      message.tap()
      XCTAssertTrue(app.navigationBars["Test handset"].waitForExistence(timeout: 10))
      XCTAssertTrue(reveal(app.buttons["open-in-web-viewer"], in: app))
      app.navigationBars["Test handset"].buttons.firstMatch.tap()
    }

    guard choose("Pages without text", in: app) else { return }
    XCTAssertTrue(reveal(labelled("Test address-only page", in: app), in: app))
    XCTAssertTrue(reveal(labelled("Payload: Not reported", in: app), in: app))
    capture(app, "\(style)-messages-data-page")

    guard choose("Protocol reports", in: app) else { return }
    let failed = labelled("Test failed report", in: app)
    guard reveal(failed, in: app) else { return XCTFail("Unfiltered report is missing") }
    let checked = app.switches["Checked and clear"]
    guard reveal(checked, in: app, goingUp: false) else {
      return XCTFail("No checked and clear switch")
    }
    checked.tap()
    XCTAssertEqual(checked.value as? String, "1")
    XCTAssertTrue(reveal(labelled("Label: EX", in: app), in: app))
    XCTAssertFalse(failed.exists)
    capture(app, "\(style)-messages-data-report")
  }

  @MainActor private func choose(_ option: String, in app: XCUIApplication) -> Bool {
    let picker = app.descendants(matching: .any)["message-list-kind"].firstMatch
    guard reveal(picker, in: app, goingUp: false) else {
      XCTFail("Message list picker is missing")
      return false
    }
    picker.tap()
    let choice = app.buttons[option].firstMatch
    guard choice.waitForExistence(timeout: 5) else {
      XCTFail("Missing \(option) option")
      return false
    }
    choice.tap()
    return true
  }

  @MainActor private func labelled(_ text: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
      .firstMatch
  }

  @MainActor private func reveal(_ item: XCUIElement, in app: XCUIApplication, goingUp: Bool = true)
    -> Bool
  {
    _ = item.waitForExistence(timeout: 2)
    for _ in 0..<4 {
      if item.exists && item.isHittable { return true }
      if goingUp { app.swipeUp() } else { app.swipeDown() }
    }
    return item.exists && item.isHittable
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    attachment.name = "\(name).png"
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
