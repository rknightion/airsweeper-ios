import UniformTypeIdentifiers
import XCTest

final class TabTests: XCTestCase {
  @MainActor func testLight() { visitTabs("light") }
  @MainActor func testDark() { visitTabs("dark") }
  @MainActor func testLargestText() { visitTabs("largest") }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let image = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    image.name = "\(name).png"
    image.lifetime = .keepAlways
    add(image)
  }

  @MainActor private func visitTabs(_ style: String) {
    let app = XCUIApplication()
    app.launchArguments = ["-fixture-\(style)", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    defer { app.terminate() }

    // The test host and UI app launch separately. Record the fixture app's initial hierarchy
    // before any navigation, even when the operating system exposes no tab bar container.
    let ready = app.buttons["Saved"].waitForExistence(timeout: 30)
    print("Initial \(style) fixture accessibility hierarchy:\n\(app.debugDescription)")
    guard ready else {
      capture(app, "\(style)-launch-failure")
      XCTFail("Missing Saved tab after launching the \(style) fixture")
      return
    }

    for (name, loaded) in [
      ("Search", "Test call"), ("Calls", "Test call"), ("Day", "Latest recording day"),
      ("Alerts", "No alerts"), ("Saved", "No saved items"),
    ] {
      // SwiftUI exposes the tab labels as buttons, not necessarily under XCUIElementTypeTabBar.
      // Search starts selected and may share its name with a search control. After tapping Calls,
      // a second Calls button may appear for the grouping picker, so re-query by selection.
      let buttons = app.buttons.matching(identifier: name)
      let targets = buttons.allElementsBoundByIndex.filter {
        $0.isHittable && (name != "Search" || $0.isSelected)
      }
      guard targets.count == 1 else {
        capture(app, "\(style)-\(name)-failure")
        XCTFail(
          "Expected one hittable \(name) tab, found \(targets.count): \(app.debugDescription)")
        return
      }
      targets[0].tap()
      let content = app.descendants(matching: .any)
        .matching(NSPredicate(format: "label CONTAINS %@", loaded)).firstMatch
      let appeared = content.waitForExistence(timeout: 15)
      capture(app, "\(style)-\(name)")
      let selected = buttons.allElementsBoundByIndex.filter { $0.isSelected }
      XCTAssertEqual(selected.count, 1, name)
      XCTAssertTrue(appeared, "\(name): \(loaded)")
      if style == "light" {
        XCTAssertNoThrow(try app.performAccessibilityAudit(), name)
      }
    }
  }
}
