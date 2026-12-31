import AirsweeperKit
import Foundation
import XCTest

final class TypedDateTests: XCTestCase {
  func testTypedDateUsesPhoneZone() throws {
    let query = try SearchOptions().search("after:2025-01-02", scope: .everything)
    XCTAssertEqual(query.zone, TimeZone.current.identifier, "Send the phone time zone")
  }
}
