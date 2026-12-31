import UniformTypeIdentifiers
import XCTest

final class SavedSearchTests: XCTestCase {
  @MainActor func testLight() { captureScreens("light") }
  @MainActor func testDark() { captureScreens("dark") }
  @MainActor func testLargestText() { captureScreens("largest") }

  @MainActor func testSaveSearchFromSubmittedResults() {
    let app = launch("light", extra: ["-fixture-save-submitted-search"])
    defer { app.terminate() }
    guard tap(app.buttons["Calls"].firstMatch), tap(app.buttons["Filters"]) else { return }
    let audio = app.switches["Has audio"].firstMatch
    guard app.revealResult(audio), tap(audio), tap(app.buttons["Apply"]) else {
      return XCTFail("Could not apply the audio filter")
    }
    let search = app.searchFields.firstMatch
    guard app.revealResult(search, towardsTop: true), tap(search) else {
      return XCTFail("Could not open the search field")
    }
    search.typeText("example tone\n")
    guard app.revealResult(label(app, containing: "Submitted search result")) else {
      return XCTFail("The submitted query did not return its fixture result")
    }
    let toolbarAction = app.navigationBars.descendants(matching: .any)["save-search"].firstMatch
    let save = element(app, "save-search")
    guard !toolbarAction.exists, app.revealResult(save, towardsTop: true) else {
      return XCTFail("Save search is not reachable inside the submitted results")
    }
    guard tap(save) else { return }
    let name = app.textFields["saved-search-name"]
    guard tap(name) else { return }
    name.typeText("Example filtered search")
    guard tap(app.buttons["Save"]) else { return }
    // Only a POST carrying the submitted words, audio chip, speech and order can succeed.
    XCTAssertTrue(app.staticTexts["Saved on the viewer"].waitForExistence(timeout: 10))
  }

  @MainActor func testSaveRunFollowDeleteAndRefreshStaleMark() {
    let app = launch("light")
    defer { app.terminate() }
    guard tap(app.buttons["Calls"].firstMatch), tap(element(app, "save-search")) else { return }
    let name = app.textFields["saved-search-name"]
    guard tap(name) else { return }
    name.typeText("Example lookout")
    guard tap(app.buttons["Save"]) else { return }
    XCTAssertTrue(app.staticTexts["Saved on the viewer"].waitForExistence(timeout: 10))
    guard tap(app.buttons["Done"]), openSavedSearches(app) else { return }
    guard tap(element(app, "run-saved-search", label: "Run Example lookout")) else { return }
    XCTAssertTrue(app.navigationBars["Example lookout"].waitForExistence(timeout: 10))
    XCTAssertTrue(label(app, containing: "Test call").waitForExistence(timeout: 10))
    guard tap(app.navigationBars.buttons.firstMatch),
      tap(element(app, "follow-saved-search", label: "Follow Example lookout"))
    else { return }
    XCTAssertTrue(label(app, containing: "Search followed").waitForExistence(timeout: 10))
    guard tap(element(app, "delete-saved-search", label: "Delete Example lookout")),
      tap(app.buttons["Delete"])
    else { return }
    XCTAssertTrue(
      element(app, "run-saved-search", label: "Run Example lookout")
        .waitForNonExistence(timeout: 10))
    guard tap(element(app, "following")) else { return }
    XCTAssertTrue(
      element(app, "followed-search", label: "Example lookout").waitForExistence(timeout: 10))
    guard tap(element(app, "followed-search", label: "Example watch")) else { return }
    XCTAssertTrue(label(app, containing: "Play unheard calls").waitForExistence(timeout: 10))
    guard tap(app.buttons["Mark all as seen"]) else { return }
    XCTAssertTrue(label(app, containing: "These matches changed").waitForExistence(timeout: 10))
    XCTAssertTrue(label(app, containing: "Play unheard calls").exists)
    guard tap(app.buttons["Mark all as seen"]) else { return }
    XCTAssertTrue(element(app, "no-unheard-calls").waitForExistence(timeout: 10))
    XCTAssertFalse(label(app, containing: "Play unheard calls").exists)
  }

  @MainActor func testRenameKeepsRunAndFollowing() {
    let app = launch("light")
    defer { app.terminate() }
    guard openRename(app), submitRename(app) else { return }
    let run = element(app, "run-saved-search", label: "Run Example watch updated")
    guard tap(run) else { return }
    XCTAssertTrue(app.navigationBars["Example watch updated"].waitForExistence(timeout: 10))
    XCTAssertTrue(label(app, containing: "Test call").waitForExistence(timeout: 10))
    guard tap(app.navigationBars.buttons.firstMatch), tap(element(app, "following")) else { return }
    XCTAssertTrue(
      element(app, "followed-search", label: "Example watch").waitForExistence(timeout: 10))
  }

  @MainActor func testRenameRefreshesStaleVersionWithoutRetry() {
    let app = launch("light", extra: ["-fixture-rename-stale"])
    defer { app.terminate() }
    guard openRename(app), submitRename(app) else { return }
    XCTAssertTrue(
      label(app, containing: "The saved search changed elsewhere").waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["Save"].exists)
    guard tap(app.buttons["Done"]) else { return }
    XCTAssertTrue(
      element(app, "rename-saved-search", label: "Rename Example revised elsewhere")
        .waitForExistence(timeout: 10))
  }

  @MainActor func testRenameOlderViewerShowsUpdateNotice() {
    let app = launch("light", extra: ["-fixture-rename-old-viewer"])
    defer { app.terminate() }
    guard openRename(app), submitRename(app) else { return }
    XCTAssertTrue(
      label(app, containing: "Update the viewer to rename saved searches").waitForExistence(
        timeout: 10))
    XCTAssertFalse(app.buttons["Save"].exists)
    guard tap(app.buttons["Done"]) else { return }
    XCTAssertTrue(
      element(app, "run-saved-search", label: "Run Example watch").waitForExistence(timeout: 10))
  }

  @MainActor private func openRename(_ app: XCUIApplication) -> Bool {
    openSavedSearches(app)
      && tap(element(app, "rename-saved-search", label: "Rename Example watch"))
  }

  @MainActor private func submitRename(_ app: XCUIApplication) -> Bool {
    let name = app.textFields["rename-search-name"]
    guard tap(name) else { return false }
    XCTAssertEqual(name.value as? String, "Example watch")
    name.typeText(" updated")
    return tap(app.buttons["Save"])
  }

  @MainActor private func captureScreens(_ style: String) {
    let app = launch(style)
    defer { app.terminate() }
    let save = element(app, "save-search")
    guard app.revealResult(save), tap(save) else { return XCTFail("Missing Save search") }
    XCTAssertTrue(app.revealResult(app.textFields["saved-search-name"]))
    attach(app, "\(style)-save-search")
    guard tap(app.buttons["Cancel"]), openSavedSearches(app) else { return }
    XCTAssertTrue(app.revealResult(element(app, "run-saved-search")))
    attach(app, "\(style)-saved-searches")
    if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit()) }
    let rename = element(app, "rename-saved-search", label: "Rename Example watch")
    guard app.revealResult(rename), tap(rename) else { return XCTFail("Missing Rename search") }
    XCTAssertTrue(app.revealResult(app.textFields["rename-search-name"]))
    attach(app, "\(style)-rename-search")
    let following = element(app, "following")
    guard tap(app.buttons["Cancel"]), app.revealResult(following, towardsTop: true), tap(following)
    else { return XCTFail("Missing Following") }
    let row = element(app, "followed-search", label: "Example watch")
    XCTAssertTrue(app.revealResult(row))
    attach(app, "\(style)-following")
    guard tap(row) else { return }
    XCTAssertTrue(app.revealResult(label(app, containing: "Unheard calls")))
    attach(app, "\(style)-unheard-calls")
  }

  @MainActor private func launch(_ style: String, extra: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments =
      [
        "-fixture-\(style)", "-fixture-saved-searches", "-AppleLanguages", "(en)", "-AppleLocale",
        "en_GB", "-results.calls.order", "longest", "-results.calls.speech", "YES",
      ] + extra
    app.launchEnvironment["TZ"] = "UTC"
    app.launch()
    XCTAssertTrue(app.buttons["Saved"].waitForExistence(timeout: 30))
    return app
  }

  @MainActor private func openSavedSearches(_ app: XCUIApplication) -> Bool {
    tap(app.buttons["Saved"]) && tap(element(app, "saved-searches"))
  }

  @MainActor private func tap(_ target: XCUIElement) -> Bool {
    let enabled = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "exists == true AND enabled == true"), object: target)
    guard XCTWaiter.wait(for: [enabled], timeout: 10) == .completed else {
      XCTFail("Cannot tap \(target)")
      return false
    }
    target.tap()
    return true
  }

  @MainActor private func element(
    _ app: XCUIApplication, _ id: String, label: String? = nil
  ) -> XCUIElement {
    let all = app.descendants(matching: .any).matching(identifier: id)
    if let label { return all.matching(NSPredicate(format: "label == %@", label)).firstMatch }
    return all.firstMatch
  }

  @MainActor private func label(_ app: XCUIApplication, containing text: String) -> XCUIElement {
    app.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
  }

  @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
    let image = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    image.name = "\(name).png"
    image.lifetime = .keepAlways
    add(image)
  }
}
