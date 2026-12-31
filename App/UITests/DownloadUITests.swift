import UniformTypeIdentifiers
import XCTest

final class DownloadUITests: XCTestCase {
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
    if !label.waitForExistence(timeout: 3) || !label.isHittable { app.swipeUp() }
    XCTAssertTrue(label.waitForExistence(timeout: 10))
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
