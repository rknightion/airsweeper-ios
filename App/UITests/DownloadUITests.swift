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
    guard app.revealResult(row) else { return XCTFail("Missing conversation result") }
    row.tap()
    XCTAssertTrue(app.revealResult(app.buttons["Download call"]))
    guard tap("Conversation", in: app), tap("Download conversation", in: app),
      tap("Download now", in: app)
    else { return }
    XCTAssertTrue(app.staticTexts["3 ready offline. 0 unavailable."].waitForExistence(timeout: 10))
  }

  @MainActor func testOrderedDownloadsReopenFromSaved() {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-light", "-fixture-list-playback", "-fixture-offline-list", "-AppleLanguages",
      "(en)",
      "-AppleLocale", "en_GB",
    ]
    app.launch()
    defer { app.terminate() }
    guard tap("Download first 2 calls", in: app) else { return }
    XCTAssertFalse(app.buttons["Play all offline"].exists)
    guard tap("Download now", in: app) else { return }
    XCTAssertTrue(app.buttons["Play selection offline"].waitForExistence(timeout: 10))
    guard tap("Saved", in: app), tap("Downloads", in: app), tap("Play all offline", in: app)
    else { return }
    let next = app.buttons["player.mini.next"]
    XCTAssertTrue(next.waitForExistence(timeout: 10))
    next.tap()
    XCTAssertTrue(next.waitForNonExistence(timeout: 10))
  }

  @MainActor func testDaySummaryStaysReadableAfterConnectionFails() {
    let app = XCUIApplication()
    app.launchArguments = ["-fixture-light", "-fixture-offline-day", "-AppleLanguages", "(en)"]
    app.launch()
    defer { app.terminate() }
    guard tap("Day", in: app) else { return }
    XCTAssertTrue(app.staticTexts["Recorded activity"].waitForExistence(timeout: 10))
    guard tap("Refresh", in: app) else { return }
    XCTAssertTrue(
      app.staticTexts["Old Day summary. Counts may have changed."].waitForExistence(timeout: 10))
    guard tap("Saved", in: app), tap("Downloads", in: app) else { return }
    XCTAssertTrue(app.revealResult(app.staticTexts["Old Day summary · 2025-01-02"]))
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
    guard tap("Saved", in: app), tap("Downloads", in: app) else { return }
    XCTAssertFalse(app.buttons["Play offline"].exists)
    guard tap("Download now", in: app) else { return }
    let label = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@", "Example audio")
    )
    .firstMatch
    XCTAssertTrue(app.staticTexts["1 ready offline. 0 unavailable."].waitForExistence(timeout: 10))
    XCTAssertTrue(app.revealResult(label))
    let image = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    image.name = "\(style)-Downloads.png"
    image.lifetime = .keepAlways
    add(image)
    if style == "light" {
      XCTAssertNoThrow(try app.performAccessibilityAudit())
      guard tap("Play offline", in: app) else { return }
      XCTAssertTrue(app.staticTexts["Current call"].waitForExistence(timeout: 10))
      guard tap("Open player", in: app) else { return }
      let elapsed = XCTNSPredicateExpectation(
        predicate: NSPredicate(format: "label != '' AND NOT (label MATCHES %@)", "0+:0+"),
        object: app.staticTexts["player.elapsed"])
      XCTAssertEqual(XCTWaiter.wait(for: [elapsed], timeout: 5), .completed)
      guard tap("player.full.done", in: app),
        tap("Remove all downloads and Day summary", in: app, towardsTop: true),
        tap("Remove all", in: app)
      else { return }
      XCTAssertTrue(app.staticTexts["Downloads removed."].waitForExistence(timeout: 10))
      XCTAssertFalse(app.buttons["Play offline"].exists)
    }
  }

  @MainActor private func tap(
    _ name: String, in app: XCUIApplication, towardsTop: Bool = false
  ) -> Bool {
    let button = app.buttons[name].firstMatch
    guard app.revealResult(button, towardsTop: towardsTop) else {
      XCTFail("Missing or unreachable button: \(name)")
      return false
    }
    button.tap()
    return true
  }
}
