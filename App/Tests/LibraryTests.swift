import AirsweeperKit
import XCTest

@testable import Airsweeper

final class LibraryTests: XCTestCase {
  @MainActor func testHostUsesInventedReplies() async throws {
    _ = try XCTUnwrap(ViewerFixture.selected)
    let library = Library(server: ViewerFixture.server)
    XCTAssertTrue(library.saved.isEmpty)
    try await library.viewer.checkConnection()
    let search = try await library.viewer.search()
    let day = try await library.viewer.day()
    let alerts = try await library.viewer.alerts()
    let count = try await library.viewer.unreadAlerts()
    XCTAssertEqual(search.items.map(\.title), ["Test call"])
    XCTAssertEqual(day.date, "2025-01-02")
    XCTAssertTrue(alerts.alerts.isEmpty)
    XCTAssertEqual(count, 0)
  }
}
