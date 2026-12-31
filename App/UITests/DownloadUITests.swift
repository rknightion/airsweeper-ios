import UniformTypeIdentifiers
import XCTest

final class DownloadUITests: XCTestCase {
  @MainActor func testConversationIncludesLaterPageAndFoldsCopies() {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-light", "-fixture-conversation", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    app.launch()
    defer { app.terminate() }
    let row = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@", "Conversation example")
    ).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 15))
    if !row.isHittable { app.swipeUp() }
    row.tap()
    XCTAssertTrue(app.buttons["Download call"].waitForExistence(timeout: 10))
    let conversation = app.buttons["Conversation"]
    if !conversation.isHittable { app.swipeUp() }
    conversation.tap()
    XCTAssertTrue(app.buttons["Download conversation"].waitForExistence(timeout: 10))
    app.buttons["Download conversation"].tap()
    XCTAssertTrue(app.buttons["Download now"].waitForExistence(timeout: 10))
    app.buttons["Download now"].tap()
    XCTAssertTrue(app.staticTexts["3 ready offline. 0 unavailable."].waitForExistence(timeout: 10))
  }

  @MainActor func testOrderedDownloadsReopenFromSaved() {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-light", "-fixture-list-playback", "-AppleLanguages", "(en)", "-AppleLocale",
      "en_GB",
    ]
    app.launch()
    defer { app.terminate() }
    let list = app.buttons["Download first 2 calls"]
    XCTAssertTrue(list.waitForExistence(timeout: 15))
    if !list.isHittable { app.swipeUp() }
    list.tap()
    XCTAssertTrue(app.buttons["Download now"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["Play all offline"].exists)
    app.buttons["Download now"].tap()
    XCTAssertTrue(app.buttons["Play selection offline"].waitForExistence(timeout: 10))
    app.buttons["Saved"].firstMatch.tap()
    XCTAssertTrue(app.buttons["Downloads"].waitForExistence(timeout: 10))
    app.buttons["Downloads"].tap()
    XCTAssertTrue(app.buttons["Play all offline"].waitForExistence(timeout: 10))
    app.buttons["Play all offline"].tap()
    let next = app.buttons["player.mini.next"]
    XCTAssertTrue(next.waitForExistence(timeout: 10))
    next.tap()
    XCTAssertTrue(next.waitForNonExistence(timeout: 10))
  }

  @MainActor func testOfflineLight() { exercise("light") }
  @MainActor func testOfflineDark() { exercise("dark") }
  @MainActor func testOfflineLargest() { exercise("largest") }

  @MainActor private func exercise(_ style: String) {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-offline", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    defer { app.terminate() }
    func tap(_ name: String) {
      let button = app.buttons[name].firstMatch
      XCTAssertTrue(button.waitForExistence(timeout: 15), name)
      if !button.isHittable { app.swipeUp() }
      button.tap()
    }
    tap("Saved")
    tap("Downloads")
    XCTAssertFalse(app.buttons["Play offline"].exists)
    tap("Download now")
    let label = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@", "Example audio")
    )
    .firstMatch
    XCTAssertTrue(app.staticTexts["1 ready offline. 0 unavailable."].waitForExistence(timeout: 10))
    for _ in 0..<5 where !label.isHittable { app.swipeUp() }
    XCTAssertTrue(label.isHittable)
    let image = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    image.name = "\(style)-Downloads.png"
    image.lifetime = .keepAlways
    add(image)
    if style == "light" {
      XCTAssertNoThrow(try app.performAccessibilityAudit())
      tap("Play offline")
      XCTAssertTrue(app.staticTexts["Current call"].waitForExistence(timeout: 10))
      tap("Remove all downloads and Day summary")
      tap("Remove all")
      XCTAssertTrue(app.staticTexts["Downloads removed."].waitForExistence(timeout: 10))
      XCTAssertFalse(app.buttons["Play offline"].exists)
    }
  }
}
