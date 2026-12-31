import UniformTypeIdentifiers
import XCTest

final class PlayerUITests: XCTestCase {
  @MainActor func testLight() throws { try exercise("light") }
  @MainActor func testDark() throws { try exercise("dark") }
  @MainActor func testLargestText() throws { try exercise("largest") }

  @MainActor private func exercise(_ style: String) throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-player-queue", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    app.launch()
    defer { app.terminate() }
    let open = app.buttons["Open player"]
    XCTAssertTrue(open.waitForExistence(timeout: 30))
    let pause = app.buttons["Pause"]
    XCTAssertTrue(pause.wait(for: \.isEnabled, toEqual: true, timeout: 10))
    pause.tap()
    XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
    XCTAssertLessThanOrEqual(open.frame.maxY, app.buttons["Saved"].frame.minY)
    capture(app, "\(style)-mini")
    open.tap()
    let second = app.buttons["Second part"]
    XCTAssertTrue(second.waitForExistence(timeout: 10))
    XCTAssertTrue(open.waitForNonExistence(timeout: 5), "Mini player remains accessible")
    XCTAssertEqual(app.buttons.matching(identifier: "Next call").count, 1)
    XCTAssertEqual(app.buttons.matching(identifier: "Stop").count, 1)
    XCTAssertTrue(app.buttons["Stop"].isHittable)
    XCTAssertTrue(app.buttons["Done"].isHittable)
    let position = app.sliders.firstMatch
    XCTAssertTrue(position.wait(for: \.isEnabled, toEqual: true, timeout: 10))
    XCTAssertTrue(app.buttons["Forward 10 seconds"].isHittable)
    capture(app, "\(style)-player")
    if style == "light" {
      try app.performAccessibilityAudit()
      second.tap()
      XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
      XCTAssertTrue(second.wait(for: \.isSelected, toEqual: true, timeout: 5))
      app.buttons["Next call"].tap()
      let previous = app.buttons["Previous call"]
      XCTAssertTrue(previous.wait(for: \.isEnabled, toEqual: true, timeout: 5))
      previous.tap()
      app.buttons["Done"].tap()
      XCTAssertTrue(open.waitForExistence(timeout: 5))
      app.buttons["Stop"].tap()
      XCTAssertTrue(open.waitForNonExistence(timeout: 5))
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
