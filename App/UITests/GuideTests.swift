import UniformTypeIdentifiers
import XCTest

final class GuideTests: XCTestCase {
  @MainActor func testLight() { openGuide("light") }
  @MainActor func testDark() { openGuide("dark") }
  @MainActor func testLargestText() { openGuide("largest") }

  @MainActor private func openGuide(_ style: String) {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-fixture-guide", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    app.launch()
    defer { app.terminate() }

    let result = app.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", "Guide example item")).firstMatch
    guard app.buttons["Saved"].waitForExistence(timeout: 30), app.revealResult(result) else {
      capture(app, "\(style)-guide-search-failure")
      XCTFail("Missing the guide fixture search result")
      return
    }
    result.tap()
    guard app.navigationBars["DMR"].waitForExistence(timeout: 15) else {
      capture(app, "\(style)-guide-item-failure")
      XCTFail("The item did not show its DMR display title")
      return
    }
    let about = app.descendants(matching: .any).matching(identifier: "About DMR").firstMatch
    for _ in 0..<4 {
      if about.isHittable { break }
      app.swipeUp()
    }
    capture(app, "\(style)-item-about-dmr")
    guard about.isHittable else {
      XCTFail("Missing the About DMR link")
      return
    }
    about.tap()

    let loaded = app.staticTexts["Example radio guide."].waitForExistence(timeout: 15)
    capture(app, "\(style)-catalogue-dmr")
    guard loaded else {
      XCTFail("Catalogue did not show the guide for source type dmr.\n\(app.debugDescription)")
      return
    }
    if style == "light" {
      XCTAssertNoThrow(try app.performAccessibilityAudit())
    }
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let image = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    image.name = "\(name).png"
    image.lifetime = .keepAlways
    add(image)
  }
}
