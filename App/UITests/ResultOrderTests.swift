import UniformTypeIdentifiers
import XCTest

final class ResultOrderTests: XCTestCase {
  @MainActor func testLight() { captureOrders("light") }
  @MainActor func testDark() { captureOrders("dark") }
  @MainActor func testLargestText() { captureOrders("largest") }

  @MainActor func testOlderViewerExplainsUnsupportedOrderAndRestoresRows() {
    let app = XCUIApplication()
    app.launchArguments = ["-fixture-light", "-fixture-legacy-order", "-AppleLanguages", "(en)"]
    app.launch()
    defer { app.terminate() }

    let all = app.descendants(matching: .any)
    let row = all.matching(NSPredicate(format: "label CONTAINS 'Example words'")).firstMatch
    let menu = all.matching(identifier: "result-order").firstMatch
    guard row.waitForExistence(timeout: 30), menu.exists else {
      XCTFail("Older viewer must show rows in Viewer order before selecting a sort")
      return
    }
    menu.tap()
    let oldest = all.matching(NSPredicate(format: "label == 'Oldest'")).firstMatch
    guard oldest.waitForExistence(timeout: 5) else {
      XCTFail("Missing Oldest order choice")
      return
    }
    oldest.tap()

    let guidance = "Update the viewer to use Oldest. Choose Viewer order."
    let notice = all.matching(NSPredicate(format: "label CONTAINS %@", guidance)).firstMatch
    XCTAssertTrue(notice.waitForExistence(timeout: 10), "Missing viewer update notice for Oldest")
    XCTAssertFalse(
      app.buttons["Try again"].exists, "Unsupported order must not offer generic retry")
    XCTAssertFalse(row.exists, "Rows in an unconfirmed order must not be shown")

    menu.tap()
    let viewerOrder = all.matching(NSPredicate(format: "label == 'Viewer order'")).firstMatch
    guard viewerOrder.waitForExistence(timeout: 5) else {
      XCTFail("Missing Viewer order recovery choice")
      return
    }
    viewerOrder.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 10), "Viewer order must restore rows")
    XCTAssertFalse(notice.exists, "Update notice must clear when Viewer order is restored")
  }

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
