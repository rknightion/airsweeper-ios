import XCTest

final class TabTests: XCTestCase {
  @MainActor func testLight() { visitTabs("light") }
  @MainActor func testDark() { visitTabs("dark") }
  @MainActor func testLargestText() { visitTabs("largest") }

  @MainActor private func visitTabs(_ style: String) {
    let app = XCUIApplication()
    app.launchArguments = ["-fixture-\(style)", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    defer { app.terminate() }

    for (name, loaded) in [
      ("Search", "Test call"), ("Calls", "Test call"), ("Day", "Latest recording day"),
      ("Alerts", "No alerts"), ("Saved", "No saved items"),
    ] {
      let tab = app.tabBars.buttons[name]
      XCTAssertTrue(tab.waitForExistence(timeout: 10), name)
      tab.tap()
      XCTAssertTrue(tab.isSelected, name)
      let content = app.descendants(matching: .any)
        .matching(NSPredicate(format: "label CONTAINS %@", loaded)).firstMatch
      XCTAssertTrue(content.waitForExistence(timeout: 10), "\(name): \(loaded)")
      let image = XCTAttachment(
        data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
      image.name = "\(style)-\(name)"
      image.lifetime = .keepAlways
      add(image)
      if style == "light" {
        XCTAssertNoThrow(try app.performAccessibilityAudit(), name)
      }
    }
  }
}
