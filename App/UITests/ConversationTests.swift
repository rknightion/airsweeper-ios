import XCTest

final class ConversationTests: XCTestCase {
  @MainActor func testReturnWhilePlayConversationIsLoading() {
    let app = openConversation("light", stalled: true)
    defer { app.terminate() }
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

  @MainActor private func openConversation(_ style: String, stalled: Bool = false)
    -> XCUIApplication
  {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-fixture-conversation", "-AppleLanguages", "(en)",
      "-AppleLocale", "en_GB",
    ]
    if stalled { app.launchArguments.append("-fixture-conversation-stalled") }
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    let result = row("Conversation example", in: app)
    XCTAssertTrue(result.waitForExistence(timeout: 20))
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
