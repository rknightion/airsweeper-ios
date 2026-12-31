import AirsweeperKit
import Foundation
import Testing

@Test func longestWithSpeechAcrossPages() async throws {
  let environment = ProcessInfo.processInfo.environment
  let address = try #require(environment["AIRSWEEPER_TEST_VIEWER"])
  let server = try Server(address)
  let host = try #require(server.url.host)
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  let viewer = Viewer(server: server)
  var filter = Filter()
  filter.callVisibility = .visible
  filter.requireSpeech()
  let query = Search(filter: filter, limit: 3, sort: .longest)
  if environment["AIRSWEEPER_ORDER_CONTRACT"] != "1" {
    let legacy = try await viewer.calls()
    try #require(!legacy.items.isEmpty && legacy.sort == nil)
    await #expect(throws: ViewerUpdateRequired.self) { try await viewer.calls(query) }
    return
  }
  var seen = Set<ItemRef>()
  var cursors = Set<String>()
  var previous = Double.infinity
  var lengths = Set<Double>()
  var after: String?
  repeat {
    let page = try await viewer.calls(query, after: after)
    try #require(page.sort == "longest")
    for hit in page.items {
      try #require(hit.transcript == "done")
      let length = try #require(hit.seconds)
      #expect(length <= previous)
      previous = length
      lengths.insert(length)
      #expect(seen.insert(hit.id).inserted)
    }
    after = page.after
    if let after { try #require(cursors.insert(after).inserted) }
  } while after != nil
  #expect(!cursors.isEmpty && seen.count > query.limit && lengths.count > 1)
}
