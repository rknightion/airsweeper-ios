import UniformTypeIdentifiers
import XCTest

final class ListListeningUITests: XCTestCase {
  @MainActor func testLight() throws { try exercise("light") }
  @MainActor func testDark() throws { try exercise("dark") }
  @MainActor func testLargestText() throws { try exercise("largest") }

  @MainActor private func exercise(_ style: String) throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "-fixture-\(style)", "-fixture-list-playback", "-AppleLanguages", "(en)", "-AppleLocale",
      "en_GB", "-results.calls.order", "longest",
    ]
    app.launch()
    defer { app.terminate() }
    let calls = app.buttons["Calls"].firstMatch
    XCTAssertTrue(calls.waitForExistence(timeout: 15))
    calls.tap()
    let play = app.buttons["play-all"]
    XCTAssertTrue(play.wait(for: \.isEnabled, toEqual: true, timeout: 10))
    reveal(play, in: app)
    capture(app, "\(style)-list-listening")
    play.tap()
    let open = app.buttons["Open player"]
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    open.tap()
    XCTAssertTrue(app.staticTexts["First call playback"].waitForExistence(timeout: 10))
    let position = app.sliders["Position"]
    XCTAssertTrue(position.wait(for: \.isEnabled, toEqual: true, timeout: 5))
    let elapsed = app.staticTexts["player.elapsed"]
    // Let the audio clock actually move before invoking Skip. Merely buffering is not heard.
    let playing = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label != '' AND NOT (label MATCHES %@)", "0+:0+"),
      object: elapsed)
    XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 5), .completed)
    let skip = app.buttons["skip-channel"]
    XCTAssertTrue(skip.isHittable)
    capture(app, "\(style)-channel-skip")
    if style == "light" { try app.performAccessibilityAudit() }
    skip.tap()
    XCTAssertTrue(app.staticTexts["Other channel playback"].waitForExistence(timeout: 10))
    app.buttons["player.full.done"].tap()
    app.buttons["player.mini.stop"].tap()

    let marked = app.buttons.matching(
      NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "First call example", "Heard")
    ).firstMatch
    reveal(marked, in: app)
    XCTAssertTrue(marked.isHittable)
    let unheard = app.switches["unheard-only"]
    // Go back to the control section for the local filter.
    for _ in 0..<5 where !unheard.isHittable { app.swipeDown() }
    XCTAssertTrue(unheard.isHittable)
    unheard.tap()
    XCTAssertTrue(marked.waitForNonExistence(timeout: 5))
    let loaded = app.staticTexts.matching(
      NSPredicate(format: "label CONTAINS %@", "unheard calls loaded")
    ).firstMatch
    XCTAssertTrue(loaded.waitForExistence(timeout: 5))
    let clear = app.buttons["Clear heard marks"]
    reveal(clear, in: app)
    clear.tap()
    let confirm = app.buttons["Clear on this phone"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 5) && confirm.isHittable)
    confirm.tap()
    let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "First call example"))
      .firstMatch
    reveal(first, in: app)
    XCTAssertTrue(first.isHittable)
    first.tap()
    let make = app.buttons["make-cleaned-copy"]
    reveal(make, in: app)
    XCTAssertTrue(make.isHittable)
    capture(app, "\(style)-make-cleaned-copy")
    make.tap()
    XCTAssertTrue(app.buttons["Play cleaned audio"].waitForExistence(timeout: 10))
  }

  @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
    for _ in 0..<5 where !element.isHittable { app.swipeUp() }
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let image = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    image.name = "\(name).png"
    image.lifetime = .keepAlways
    add(image)
  }
}
