import UniformTypeIdentifiers
import XCTest

final class ConnectionUITests: XCTestCase {
  @MainActor func testLight() { check("light") }
  @MainActor func testDark() { check("dark") }
  @MainActor func testLargeType() { check("largest") }

  @MainActor private func check(_ style: String) {
    let app = XCUIApplication()
    app.launchArguments = ["-fixture-\(style)", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    app.launch()
    defer { app.terminate() }
    let saved = app.buttons["Saved"]
    XCTAssertTrue(saved.waitForExistence(timeout: 30))
    saved.tap()
    let settings = app.buttons["Server settings"]
    XCTAssertTrue(settings.waitForExistence(timeout: 10))
    settings.tap()
    let health = app.buttons["Check health"]
    XCTAssertTrue(health.waitForExistence(timeout: 10))
    XCTAssertTrue(app.revealResult(health), "Check health must be reachable")
    health.tap()
    let ready = app.staticTexts["Connected. The search database is ready."]
    XCTAssertTrue(ready.waitForExistence(timeout: 10))
    XCTAssertTrue(app.revealResult(ready), "Health response must be visible")
    let image = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    image.name = "\(style)-Server.png"
    image.lifetime = .keepAlways
    add(image)
    if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit()) }
  }
}
