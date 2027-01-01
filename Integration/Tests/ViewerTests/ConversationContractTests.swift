import AirsweeperKit
import Foundation
import Testing

@Test func conversationWindowUsesPinnedViewerCallOrder() async throws {
  let address = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_TEST_VIEWER"])
  let server = try Server(address)
  let host = try #require(server.url.host)
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  let viewer = Viewer(server: server)
  var filter = Filter()
  filter.types = ["dmr"]
  filter.has = [.audio]
  filter.encrypted = false
  let query = Search(filter: filter)
  let card = try #require(try await viewer.conversations(query).items.first)
  let page = try await viewer.conversation(card.id, query: query)
  let window = try await ConversationWindow(card.id, query: query).load(.around, using: viewer)
  #expect(window.focus == card.id)
  #expect(window.receptions.map(\.id) == page.calls.map(\.id))
  #expect(window.earlier == page.earlier && window.later == page.later)
  let selected = try #require(window.lines.first { $0.contains(card.id) })
  let plan = try #require(window.playback(from: selected.reception.id, using: viewer))
  #expect(plan.initial.items.first == selected.playableID)
  #expect(
    plan.initial.items.allSatisfy { id in page.calls.contains { $0.id == id && $0.playable } })
}
