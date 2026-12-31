import AirsweeperKit
import Foundation
import XCTest

@testable import Airsweeper

final class ProfileTests: XCTestCase {
  func testLegacyAddressAndBookmarksMoveOnlyAfterSuccessfulWrite() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let address = "https://sample.invalid"
    let oldKey = "saved." + address
    let data = Data("[]".utf8)
    defaults.set(address, forKey: "viewer")
    defaults.set(data, forKey: oldKey)
    var profiles = Profiles()
    XCTAssertThrowsError(
      try profiles.migrate(defaults) { _ in throw CocoaError(.fileWriteUnknown) })
    XCTAssertEqual(defaults.string(forKey: "viewer"), address)
    XCTAssertEqual(defaults.data(forKey: oldKey), data)
    var stored = Profiles()
    try profiles.migrate(defaults) { stored = $0 }
    let current = try XCTUnwrap(stored.current)
    XCTAssertEqual(current.address, address)
    XCTAssertFalse(current.bookmarkKey.contains(address))
    XCTAssertEqual(defaults.data(forKey: current.bookmarkKey), data)
    XCTAssertNil(defaults.object(forKey: oldKey))
    XCTAssertNil(defaults.object(forKey: "viewer"))
  }

  func testSelectionKeepsOriginsSeparate() throws {
    let first = try Server("https://example.invalid")
    let second = try Server("https://example.invalid:9999")
    var profiles = Profiles()
    profiles.select(first, token: UUID().uuidString)
    let id = profiles.active
    profiles.select(second, token: nil)
    XCTAssertNotEqual(profiles.active, id)
    XCTAssertNil(profiles.current?.token)
    XCTAssertNotNil(profiles.saved.last?.token)
    profiles.select(first, token: nil)
    XCTAssertEqual(profiles.active, id)
    XCTAssertEqual(profiles.saved.count, 2)
    XCTAssertNil(profiles.current?.token)
  }
}
