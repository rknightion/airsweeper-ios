import UniformTypeIdentifiers
import XCTest

final class MediaScreenTests: XCTestCase {
  @MainActor func testLight() throws { try visit("light") }
  @MainActor func testDark() throws { try visit("dark") }
  @MainActor func testLargestText() throws { try visit("largest") }

  @MainActor func testMissingPicture() throws {
    let app = launch("light")
    defer { app.terminate() }
    try tap(label("Example missing picture", in: app), in: app)
    try tap(element("item-picture", in: app), in: app)
    XCTAssertTrue(app.staticTexts["Picture unavailable"].waitForExistence(timeout: 15))
    XCTAssertFalse(element("decoded-picture", in: app).exists)
  }

  @MainActor func testRefreshIncompletePositions() throws {
    let app = launch("light", incompletePositions: true)
    defer { app.terminate() }
    try openFilteredMap(in: app)

    let indexing = app.staticTexts["The viewer is still indexing positions."]
    try require(
      indexing.waitForExistence(timeout: 15), "No indexing status for incomplete positions")
    let refresh = app.buttons["Refresh positions"]
    try require(
      refresh.waitForExistence(timeout: 5), "Missing Refresh positions for incomplete results")
    XCTAssertFalse(label("No matching positions", in: app).exists)
    try tap(refresh, in: app)

    let result = label("Refreshed sample position", in: app)
    XCTAssertTrue(result.waitForExistence(timeout: 15))
    XCTAssertFalse(indexing.exists)
    XCTAssertTrue(element("map-privacy-notice", in: app).exists)
    XCTAssertFalse(element("sample-position-map", in: app).exists)
  }

  @MainActor func testReturningFromPositionKeepsLastPage() throws {
    let app = launch("light", extraArguments: ["-retry-positions-fixture"])
    defer { app.terminate() }
    try openFilteredMap(in: app)

    try tap(app.buttons["Show Apple map"], in: app)
    let more = app.buttons["Load more positions"]
    try tap(more, in: app)
    try require(
      label("Sample positions interrupted", in: app).waitForExistence(timeout: 15),
      "No retryable position page error")
    try tap(app.buttons["Try again"], in: app)
    try reveal(label("Earlier sample position", in: app), in: app)
    XCTAssertFalse(more.exists)

    try tap(label("Filtered sample position", in: app), in: app, scrollDown: true)
    try require(
      element("item-position-map", in: app).waitForExistence(timeout: 15), "No position item")
    app.navigationBars.buttons.firstMatch.tap()
    let map = element("sample-position-map", in: app)
    try reveal(map, in: app, scrollDown: true)
    XCTAssertEqual(map.value as? String, "2 pins")
    app.swipeUp()
    try reveal(label("Earlier sample position", in: app), in: app)
    XCTAssertFalse(
      more.waitForExistence(timeout: 5),
      "Returning from an item restored Load more positions after the final page")
  }

  @MainActor func testOlderViewerKeepsTheItemPosition() throws {
    let app = launch("light", extraArguments: ["-legacy-positions-fixture"])
    defer { app.terminate() }
    try openFilteredMap(in: app)

    XCTAssertTrue(app.staticTexts["Positions unavailable"].waitForExistence(timeout: 15))
    XCTAssertFalse(app.buttons["Try again"].exists)
    XCTAssertFalse(app.buttons["Show Apple map"].exists)
    app.navigationBars.buttons.firstMatch.tap()
    try tap(label("Example position", in: app), in: app)
    try tap(element("item-position-map", in: app), in: app)
    XCTAssertTrue(element("map-privacy-notice", in: app).waitForExistence(timeout: 15))
    XCTAssertFalse(element("sample-position-map", in: app).exists)
  }

  @MainActor private func visit(_ style: String) throws {
    let app = launch(style)
    defer { app.terminate() }

    try tap(label("Example raster", in: app), in: app)
    try tap(element("item-picture", in: app), in: app)
    try require(element("decoded-picture", in: app).waitForExistence(timeout: 15), "No picture")
    app.buttons["Zoom in"].tap()
    XCTAssertEqual(element("picture-zoom", in: app).value as? String, "200%")
    capture(app, "\(style)-picture")
    if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit()) }
    app.navigationBars.buttons.firstMatch.tap()
    app.navigationBars.buttons.firstMatch.tap()

    try openFilteredMap(in: app)

    let notice = element("map-privacy-notice", in: app)
    try require(notice.waitForExistence(timeout: 15), "No privacy notice before map consent")
    XCTAssertTrue(notice.label.contains("map service receives the area shown"))
    let map = element("sample-position-map", in: app)
    XCTAssertFalse(map.exists)
    capture(app, "\(style)-map-consent")
    if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit()) }
    try tap(app.buttons["Show Apple map"], in: app)
    try reveal(map, in: app, scrollDown: true)
    XCTAssertEqual(map.value as? String, "1 pin")
    capture(app, "\(style)-filtered-map")

    if style == "light" {
      XCTAssertNoThrow(try app.performAccessibilityAudit())
      try tap(app.buttons["Load more positions"], in: app)
      try reveal(label("Earlier sample position", in: app), in: app)
      try reveal(map, in: app, scrollDown: true)
      XCTAssertEqual(map.value as? String, "2 pins")
    }
    try tap(app.buttons["Hide Apple map"], in: app)
    XCTAssertFalse(map.exists)
    try tap(label("Filtered sample position", in: app), in: app)
    try tap(element("item-position-map", in: app), in: app)
    try require(notice.waitForExistence(timeout: 15), "Consent must not carry to another map")
    XCTAssertFalse(map.exists)
    try tap(app.buttons["Show Apple map"], in: app)
    try reveal(map, in: app, scrollDown: true)
    XCTAssertEqual(map.value as? String, "1 pin")
    capture(app, "\(style)-item-position")
  }

  @MainActor private func openFilteredMap(in app: XCUIApplication) throws {
    let search = app.searchFields.firstMatch
    try tap(search, in: app, scrollDown: true)
    search.typeText("type:example\n")

    let results = app.collectionViews.firstMatch
    try require(
      results.staticTexts["results-count"].waitForExistence(timeout: 15), "No filtered results list"
    )
    let hit = results.buttons.matching(
      NSPredicate(format: "label BEGINSWITH %@", "Example position")
    ).firstMatch
    // At the largest text size the older-viewer notice can push the hit below the fold.
    let found = app.revealResult(hit)
    if !found { capture(app, "filtered-search-failure") }
    try require(found, "No filtered hit")

    let map = results.buttons["filtered-position-map"]
    try require(app.revealResult(map, towardsTop: true), "No map link for the filtered results")
    map.tap()
  }

  @MainActor private func launch(
    _ style: String, incompletePositions: Bool = false, extraArguments: [String] = []
  ) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-media-fixture", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    if incompletePositions { app.launchArguments.append("-incomplete-positions-fixture") }
    app.launchArguments += extraArguments
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    return app
  }

  @MainActor private func reveal(
    _ target: XCUIElement, in app: XCUIApplication, scrollDown: Bool = false
  ) throws {
    if !target.exists { _ = target.waitForExistence(timeout: 5) }
    for _ in 0..<5 where !target.isHittable {
      if scrollDown { app.swipeDown() } else { app.swipeUp() }
    }
    try require(target.isHittable, "Not visible: \(target)\n\(app.debugDescription)")
  }

  @MainActor private func tap(
    _ target: XCUIElement, in app: XCUIApplication, scrollDown: Bool = false
  ) throws {
    try reveal(target, in: app, scrollDown: scrollDown)
    target.tap()
  }

  @MainActor private func require(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    guard condition else {
      XCTFail(message())
      throw MissingElement()
    }
  }

  private struct MissingElement: Error {}

  @MainActor private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: id).firstMatch
  }

  @MainActor private func label(_ title: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    attachment.name = "media-\(name).png"
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
