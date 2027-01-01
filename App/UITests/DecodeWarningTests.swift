import UniformTypeIdentifiers
import XCTest

final class DecodeWarningTests: XCTestCase {
  @MainActor func testLight() { check("light") }
  @MainActor func testDark() { check("dark") }
  @MainActor func testLargest() { check("largest") }

  @MainActor private func check(_ style: String) {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-fixture-decode", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    app.launch()
    defer { app.terminate() }
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Test reading"))
      .firstMatch
    guard app.buttons["Saved"].waitForExistence(timeout: 30) else {
      capture(app, "\(style)-Unconfirmed-failure")
      return XCTFail("Missing the library tabs")
    }
    // At the largest size, scroll past the headers before querying the lazy list’s only hit.
    // An offscreen label query can stall snapshot evaluation before revealResult can swipe.
    if style == "largest" { app.swipeUp(velocity: .slow) }
    guard app.revealResult(row) else {
      capture(app, "\(style)-Unconfirmed-failure")
      return XCTFail("Missing the decode fixture search result")
    }
    XCTAssertTrue(row.label.contains("Unconfirmed"), "Warn on the search row")
    capture(app, "\(style)-Unconfirmed")
    row.tap()
    let partial = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@", "Partly decoded")
    ).firstMatch
    XCTAssertTrue(partial.waitForExistence(timeout: 10))
    XCTAssertTrue(app.descendants(matching: .any)["Unconfirmed"].exists)
    capture(app, "\(style)-Partial")
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let image = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    image.name = "\(name).png"
    image.lifetime = .keepAlways
    add(image)
  }
}
