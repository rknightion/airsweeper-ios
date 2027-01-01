import UniformTypeIdentifiers
import XCTest

final class ItemEditTests: XCTestCase {
  @MainActor func testLightEditScreens() { visitEditors("light") }
  @MainActor func testDarkEditScreens() { visitEditors("dark") }
  @MainActor func testLargestTextEditScreens() { visitEditors("largest") }

  @MainActor func testNoteCloseGrowsWithTextSize() {
    let app = XCUIApplication()
    addTeardownBlock {
      await MainActor.run { app.terminate() }
    }
    var heights: [CGFloat] = []
    for style in ["light", "largest"] {
      if app.state != .notRunning { app.terminate() }
      guard app.state == .notRunning else {
        XCTFail("Cannot launch the \(style) note fixture while the previous app is running")
        return
      }
      configure(app, style: style)
      app.launch()
      guard app.state == .runningForeground else {
        XCTFail("The \(style) note fixture did not reach the foreground")
        return
      }
      guard openNotes(app), tap("Edit note", in: app, inList: true) else { return }
      let close = app.buttons["viewer-edit-close"].firstMatch
      guard find(close, in: app, named: "Close") else { return }
      heights.append(close.frame.height)
    }
    XCTAssertGreaterThan(
      heights[1], heights[0], "The Close control must grow at the largest text size")
  }

  @MainActor func testConflictShowsBothVersionsBeforeReplacement() {
    let app = launch("light", scenario: "conflict")
    defer { app.terminate() }
    guard openNotes(app), tap("Edit note", in: app, inList: true), tap("Save change", in: app)
    else {
      return
    }
    guard see("Note from the viewer", in: app), see("Note from the phone", in: app) else { return }
    capture(app, "edits-conflict")
    guard tap("Replace viewer version", in: app) else { return }
    XCTAssertTrue(app.navigationBars["Notes and tags"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Note from the phone"].exists)
  }

  @MainActor func testLostStarReplyAndUndo() {
    let app = launch("light", scenario: "lost-reply")
    defer { app.terminate() }
    guard openNotes(app), tap("Star on viewer", in: app, inList: true), tap("Save change", in: app),
      see("The viewer may already have saved this change.", in: app)
    else { return }
    XCTAssertFalse(app.buttons["Save change"].exists)
    guard tap("Retry the same request", in: app),
      app.navigationBars["Notes and tags"].waitForExistence(timeout: 10)
    else {
      XCTFail("The saved star was not confirmed")
      return
    }
    XCTAssertTrue(listButton("Remove viewer star", in: app).waitForExistence(timeout: 10))
    guard tap("Recent changes", in: app, inList: true, waitForReadiness: false) else { return }
    let rows = app.buttons.matching(identifier: "viewer-change-row")
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
    XCTAssertEqual(rows.count, 2, "The history should contain one star and the original note")
    rows.firstMatch.tap()
    guard tap("Undo change", in: app), tap("Undo this change", in: app),
      see("1 of 1 undone", in: app)
    else { return }
    XCTAssertFalse(app.buttons["Undo change"].exists)
  }

  @MainActor func testReadOnlyViewerShowsEditsButNotWriteControls() {
    let app = launch("light", scenario: "read-only")
    defer { app.terminate() }
    guard openNotes(app), see("Note from the phone", in: app), see("Example tag", in: app) else {
      return
    }
    for action in ["Star on viewer", "Edit note", "Add tag", "Remove manual tag: Example tag"] {
      XCTAssertFalse(app.buttons[action].exists, action)
    }
    guard
      find(
        listButton("Recent changes", in: app), in: app, named: "Recent changes",
        waitForReadiness: false)
    else { return }
    XCTAssertFalse(app.buttons["Correct transcript"].exists)
    XCTAssertFalse(app.buttons["viewer-name-radio-0"].exists)
    XCTAssertFalse(app.buttons["viewer-name-talkgroup-1"].exists)
    guard tap("Recent changes", in: app, inList: true, waitForReadiness: false),
      find(app.buttons.matching(identifier: "viewer-change-row").firstMatch, in: app)
    else { return }
    app.buttons.matching(identifier: "viewer-change-row").firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Note"].waitForExistence(timeout: 10))
    guard see("1 of 1 changed", in: app) else { return }
    XCTAssertFalse(app.buttons["Undo change"].exists)
  }

  @MainActor private func visitEditors(_ style: String) {
    let app = launch(style)
    defer { app.terminate() }
    guard openNotes(app) else { return }
    let editNote = listButton("Edit note", in: app)
    guard find(editNote, in: app, named: "Edit note") else { return }
    capture(app, "\(style)-edits-notes")
    for (button, title, photo) in [
      ("Edit note", "Edit note", "note"), ("Add tag", "Add tag", "tag"),
      ("Correct transcript", "Correct transcript", "transcript"),
      ("viewer-name-radio-0", "Name radio", "radio"),
      ("viewer-name-talkgroup-1", "Name talkgroup", "talkgroup"),
    ] {
      if photo == "note" {
        // The initial screenshot already follows a reachability check for this button.
        editNote.tap()
      } else {
        if photo == "radio" { app.swipeUp(velocity: .slow) }
        guard tap(button, in: app, inList: true) else { return }
      }
      let editor = app.navigationBars[title]
      XCTAssertTrue(editor.waitForExistence(timeout: 10), title)
      capture(app, "\(style)-edits-\(photo)")
      if style == "light" && photo == "note" {
        XCTAssertNoThrow(try app.performAccessibilityAudit())
      }
      guard tap("viewer-edit-close", in: app) else { return }
      XCTAssertTrue(app.navigationBars["Notes and tags"].waitForExistence(timeout: 10))
      XCTAssertFalse(editor.exists, "\(title) did not close")
    }
    // At the largest text size, history is below the name editors in the lazy list.
    if style == "largest" { app.swipeUp() }
    guard tap("Recent changes", in: app, inList: true, waitForReadiness: false) else { return }
    let first = app.buttons.matching(identifier: "viewer-change-row").firstMatch
    guard find(first, in: app) else { return }
    capture(app, "\(style)-edits-history")
    if style == "light" { XCTAssertNoThrow(try app.performAccessibilityAudit()) }
    first.tap()
    XCTAssertTrue(app.navigationBars["Note"].waitForExistence(timeout: 10))
    guard see("1 of 1 changed", in: app) else { return }
    capture(app, "\(style)-edits-change")
  }

  @MainActor private func launch(_ style: String, scenario: String? = nil) -> XCUIApplication {
    let app = XCUIApplication()
    configure(app, style: style, scenario: scenario)
    app.launch()
    return app
  }

  @MainActor private func configure(
    _ app: XCUIApplication, style: String, scenario: String? = nil
  ) {
    app.launchArguments = [
      "-fixture-\(style)", "-fixture-edits", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
    ]
    if let scenario { app.launchArguments.append("-edits-\(scenario)") }
    app.launchEnvironment["TZ"] = "UTC"
  }

  @MainActor private func openNotes(_ app: XCUIApplication) -> Bool {
    let call = app.collectionViews.firstMatch.buttons
      .matching(NSPredicate(format: "label BEGINSWITH %@", "Edit fixture call\n")).firstMatch
    guard find(call, in: app) else { return false }
    call.tap()
    guard tap("Viewer notes and tags", in: app, inList: true) else { return false }
    let note = "Note from the phone"
    let text = app.collectionViews.firstMatch.staticTexts
      .matching(NSPredicate(format: "label == %@", note)).firstMatch
    return find(text, in: app, named: note)
  }

  @MainActor private func listButton(_ name: String, in app: XCUIApplication) -> XCUIElement {
    app.collectionViews.firstMatch.buttons
      .matching(NSPredicate(format: "identifier == %@ OR label == %@", name, name)).firstMatch
  }

  @MainActor private func tap(
    _ label: String, in app: XCUIApplication, inList: Bool = false, waitForReadiness: Bool = true
  ) -> Bool {
    let element = inList ? listButton(label, in: app) : app.buttons[label].firstMatch
    guard find(element, in: app, named: label, waitForReadiness: waitForReadiness) else {
      return false
    }
    element.tap()
    return true
  }

  @MainActor private func see(_ text: String, in app: XCUIApplication) -> Bool {
    let element = app.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    return find(element, in: app, named: text)
  }

  @MainActor private func find(
    _ element: XCUIElement, in app: XCUIApplication, named name: String = "element",
    waitForReadiness: Bool = true, file: StaticString = #filePath, line: UInt = #line
  ) -> Bool {
    if waitForReadiness && element.waitForExistence(timeout: 3) && element.isHittable {
      return true
    }
    // SwiftUI only exposes some rows after scrolling; waiting cannot reveal them.
    for up in [true, false, true] {
      for _ in 0..<5 {
        if element.exists && element.isHittable { return true }
        if up { app.swipeUp() } else { app.swipeDown() }
      }
    }
    if element.exists && element.isHittable { return true }
    XCTFail("Could not find a hittable \(name)", file: file, line: line)
    return false
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let image = XCTAttachment(
      data: app.screenshot().pngRepresentation, uniformTypeIdentifier: UTType.png.identifier)
    image.name = "\(name).png"
    image.lifetime = .keepAlways
    add(image)
  }
}
