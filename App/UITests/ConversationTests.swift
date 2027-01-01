import UniformTypeIdentifiers
import XCTest

final class ConversationTests: XCTestCase {
  @MainActor func testReturnWhilePlayConversationIsLoading() {
    guard let app = openConversation("light", stalled: true) else { return }
    let play = app.buttons["Play conversation"]
    XCTAssertTrue(play.waitForExistence(timeout: 10))
    play.tap()
    let loading = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "enabled == NO"), object: play)
    XCTAssertEqual(XCTWaiter.wait(for: [loading], timeout: 5), .completed)

    // Push a new destination (rather than removing and recreating the conversation view).
    let call = row("Sample speaker", in: app)
    XCTAssertTrue(call.exists)
    call.tap()
    let detail = app.navigationBars["Example call"]
    XCTAssertTrue(detail.waitForExistence(timeout: 5))
    detail.buttons.firstMatch.tap()

    XCTAssertTrue(play.waitForExistence(timeout: 5))
    XCTAssertTrue(play.isEnabled, "Play conversation stayed blocked after returning")
    if play.isEnabled { play.tap() }
  }

  @MainActor func testConversationLight() { captureConversation("light") }
  @MainActor func testConversationDark() { captureConversation("dark") }
  @MainActor func testConversationLargestText() { captureConversation("largest") }

  @MainActor private func captureConversation(_ style: String) {
    guard let app = openConversation(style) else { return }
    XCTAssertTrue(row("2 receptions folded", in: app).waitForExistence(timeout: 10))
    XCTAssertTrue(row("Voice label: Voice A", in: app).exists)
    XCTAssertTrue(row("Length: 3 s", in: app).exists)
    XCTAssertTrue(row("Automatic transcript", in: app).exists)
    capture(app, "conversation-\(style)")
    if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit()) }

    let play = app.buttons.matching(identifier: "Play from here")
    let transcripts = app.buttons.matching(identifier: "Transcripts")
    for _ in 0..<6 where !transcripts.allElementsBoundByIndex.contains(where: \.isHittable) {
      app.swipeUp(velocity: .slow)
    }
    let visible = transcripts.allElementsBoundByIndex.filter(\.isHittable)
    XCTAssertFalse(play.allElementsBoundByIndex.isEmpty)
    guard let link = visible.first else {
      XCTFail("No accessible Transcripts link")
      return
    }
    capture(app, "conversation-actions-\(style)")
    link.tap()
    XCTAssertTrue(app.navigationBars["Transcripts"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Alternative automatic transcript"].waitForExistence(timeout: 10))
    capture(app, "conversation-transcripts-\(style)")
    if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit()) }
    let other = app.staticTexts["Other model"]
    for _ in 0..<6 where !other.isHittable { app.swipeUp(velocity: .slow) }
    XCTAssertTrue(other.isHittable, "The detail shows other models' transcripts")
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let screenshot = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    screenshot.name = "\(name).png"
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }

  @MainActor private func openConversation(_ style: String, stalled: Bool = false)
    -> XCUIApplication?
  {
    let app = XCUIApplication()
    // XCTest can halt the test inside launch(), before a caller could register cleanup.
    addTeardownBlock {
      await MainActor.run { app.terminate() }
    }
    app.launchArguments = [
      "-fixture-\(style)", "-fixture-conversation", "-AppleLanguages", "(en)",
      "-AppleLocale", "en_GB",
    ]
    if stalled { app.launchArguments.append("-fixture-conversation-stalled") }
    app.launchEnvironment["TZ"] = "UTC"
    if app.state != .notRunning { app.terminate() }
    guard app.state == .notRunning else {
      XCTFail("Cannot launch the \(style) conversation fixture while the previous app is running")
      return nil
    }
    app.launch()
    guard app.state == .runningForeground else {
      XCTFail("The \(style) conversation fixture did not reach the foreground")
      return nil
    }
    let result = app.collectionViews.firstMatch.buttons.matching(
      NSPredicate(format: "label BEGINSWITH %@", "Conversation example")
    ).firstMatch
    guard app.revealResult(result) else {
      XCTFail("Missing the \(style) conversation fixture search result")
      return nil
    }
    result.tap()
    let link = app.buttons["Conversation"]
    if !link.isHittable { app.swipeUp() }
    XCTAssertTrue(link.waitForExistence(timeout: 10))
    link.tap()
    XCTAssertTrue(app.navigationBars["Conversation"].waitForExistence(timeout: 10))
    return app
  }

  @MainActor private func row(_ words: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
  }
}
