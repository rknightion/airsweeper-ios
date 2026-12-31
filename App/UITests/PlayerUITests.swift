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
    XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Next call'")).count, 1)
    XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Stop'")).count, 1)
    XCTAssertTrue(app.buttons["player.full.stop"].isHittable)
    XCTAssertTrue(app.buttons["player.full.done"].isHittable)
    let position = app.sliders["Position"]
    XCTAssertTrue(position.wait(for: \.isEnabled, toEqual: true, timeout: 10))
    XCTAssertTrue(app.buttons["Forward 10 seconds"].isHittable)
    capture(app, "\(style)-player")
    if style == "light" {
      try app.performAccessibilityAudit()
      let elapsed = app.staticTexts["player.elapsed"]
      let remaining = app.staticTexts["player.remaining"]
      let initialElapsed = elapsed.label
      let initialRemaining = remaining.label
      position.adjust(toNormalizedSliderPosition: 0.25)
      XCTAssertNotEqual(elapsed.label, initialElapsed)
      XCTAssertNotEqual(remaining.label, initialRemaining)
      XCTAssertEqual(position.value as? String, elapsed.label)
      second.tap()
      XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
      XCTAssertTrue(second.wait(for: \.isSelected, toEqual: true, timeout: 5))
      app.buttons["player.full.next"].tap()
      let previous = app.buttons["Previous call"]
      XCTAssertTrue(previous.wait(for: \.isEnabled, toEqual: true, timeout: 5))
      previous.tap()
      app.buttons["player.full.done"].tap()
      XCTAssertTrue(open.waitForExistence(timeout: 5))
      app.buttons["player.mini.stop"].tap()
      XCTAssertTrue(open.waitForNonExistence(timeout: 5))
    } else {
      app.buttons["player.full.stop"].tap()
      XCTAssertTrue(position.waitForNonExistence(timeout: 5))
      XCTAssertFalse(open.exists)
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
