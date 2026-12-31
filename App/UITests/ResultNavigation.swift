import XCTest

extension XCUIApplication {
  // A lazy List may not expose the first hit until the headers have scrolled away.
  @MainActor func revealResult(_ element: XCUIElement, towardsTop: Bool = false) -> Bool {
    if element.waitForExistence(timeout: 3) && element.isHittable { return true }
    for _ in 0..<5 {
      if towardsTop { swipeDown(velocity: .slow) } else { swipeUp(velocity: .slow) }
      if element.exists && element.isHittable { return true }
    }
    return false
  }
}
