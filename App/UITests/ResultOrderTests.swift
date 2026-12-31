import UniformTypeIdentifiers
import XCTest

final class ResultOrderTests: XCTestCase {
  @MainActor func testLight() { captureOrders("light") }
  @MainActor func testDark() { captureOrders("dark") }
  @MainActor func testLargestText() { captureOrders("largest") }

  @MainActor private func captureOrders(_ style: String) {
    for groups in [false, true] {
      let app = XCUIApplication()
      app.launchArguments = [
        "-fixture-\(style)", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
        "-results.everything.order", "oldest", "-results.calls.order", "longest",
        "-results.calls.speech", "YES", "-results.conversations.order", "most_calls",
        "-results.conversations.speech", "YES",
      ]
      if groups { app.launchArguments.append("-fixture-groups") }
      app.launchEnvironment["TZ"] = "UTC"
      app.launch()
      defer { app.terminate() }
      let all = app.descendants(matching: .any)
      @MainActor func capture(_ name: String, containing text: String) {
        let row = all.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), text)
        if !row.isHittable { app.swipeUp() }
        let image = XCTAttachment(
          data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
        image.name = "\(style)-\(name)-order.png"
        image.lifetime = .keepAlways
        add(image)
      }
      XCTAssertTrue(app.buttons["Saved"].waitForExistence(timeout: 30))
      if !groups { capture("search", containing: "Example words") }
      app.buttons["Calls"].firstMatch.tap()
      capture(
        groups ? "groups" : "calls", containing: groups ? "Example conversation" : "Speech example")
      if groups {
        let card = all.matching(NSPredicate(format: "label CONTAINS 'Example conversation'"))
          .firstMatch
        XCTAssertTrue(card.label.contains("Matching audio: 4.25 s"))
        XCTAssertTrue(card.label.contains("Elapsed: 12.5 s"))
      }
      let menu = all.matching(identifier: "result-order").firstMatch
      XCTAssertTrue(menu.waitForExistence(timeout: 5))
      XCTAssertTrue(menu.label.contains(groups ? "Most calls" : "Longest"))
      menu.tap()
      capture(groups ? "groups-menu" : "calls-menu", containing: "Shortest")
    }
  }
}
