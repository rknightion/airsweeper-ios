import AirwavesKit
import Foundation
import Testing

private func client() throws -> Viewer {
  let address = try #require(ProcessInfo.processInfo.environment["AIRWAVES_TEST_VIEWER"])
  let server = try Server(address)
  // This suite writes changes. The Python fixture alone selects the disposable server.
  let host = try #require(server.url.host)
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  return Viewer(server: server)
}

@Test func stalledConnection() async throws {
  let address = try #require(ProcessInfo.processInfo.environment["AIRWAVES_SILENT"])
  let viewer = Viewer(server: try Server(address))
  let started = ContinuousClock.now
  await #expect(throws: ViewerError.timedOut) { try await viewer.checkConnection() }
  #expect(started.duration(to: .now) < .seconds(25))
}

@Test func pagesAndMessages() async throws {
  let viewer = try client()
  try await viewer.checkConnection()
  var filter = Filter()
  filter.types = ["pocsag"]
  filter.kinds = [.message]
  let query = Search(filter: filter, limit: 19)
  let first = try await viewer.search(query)
  let after = try #require(first.after)
  let second = try await viewer.search(query, after: after)
  #expect(first.marker == second.marker)
  #expect(
    !second.items.isEmpty && Set(first.items.map(\.id)).isDisjoint(with: second.items.map(\.id)))
  let count = try await viewer.count(query, marker: first.marker)
  #expect(count.count == 330)
  let arrivals = try await viewer.arrivals(query, since: first.marker)
  #expect(arrivals.count == 0)
  let messages = try await viewer.messages(Search("kettle", filter: filter))
  let preview = try #require(messages.items.first)
  #expect(messages.filter.messageGroup == .messages)
  let effective = Search(filter: messages.filter)
  let matching = try await viewer.count(effective, marker: messages.marker)
  var remaining = messages.after
  var total = messages.items.count
  while let token = remaining {
    let page = try await viewer.messages(Search("kettle", filter: filter), after: token)
    total += page.items.count
    remaining = page.after
  }
  #expect(matching.count == total && matching.state == "exact")
  #expect(preview.text?.contains("kettle") == true)
  let detail = try await viewer.item(preview.id)
  #expect(detail.id == preview.id)
  #expect(detail.texts.contains { $0.text == preview.text })
}

@Test func callsAndSound() async throws {
  let viewer = try client()
  var filter = Filter()
  filter.types = ["dmr"]
  filter.has = [.audio]
  filter.encrypted = false
  let query = Search(filter: filter)
  let calls = try await viewer.calls(query)
  let hit = try #require(calls.items.first)
  #expect(hit.kind == .call)
  let detail = try await viewer.item(hit.id)
  #expect(detail.kind == .call && detail.id == hit.id && !detail.encrypted)
  let groups = try await viewer.conversations(query)
  let card = try #require(groups.items.first)
  let conversation = try await viewer.conversation(card.id)
  let call = try #require(conversation.calls.first { $0.id == card.id })
  #expect(call.audio == "stored")
  let state = try await viewer.audioState(call.id)
  try #require(state.original.available)
  let full = try await viewer.audio(call.id)
  #expect(full.data.count == state.original.bytes)
  let prefix = try await viewer.audio(call.id, range: .bytes(0...63))
  #expect(prefix.data == full.data.prefix(64))
  let tail = try await viewer.audio(call.id, range: .from(64), ifRange: prefix.etag)
  #expect(tail.range?.lowerBound == 64)
  #expect(prefix.data + tail.data == full.data)
  let changed = try await viewer.audio(call.id, range: .suffix(32), ifRange: #""other""#)
  #expect(changed.range == nil && changed.data == full.data)
  await #expect(throws: ViewerError.rangeNotSatisfiable(size: full.size)) {
    try await viewer.audio(call.id, range: .from(full.size))
  }
}

@Test func readings() async throws {
  let viewer = try client()
  let list = try await viewer.devices(name: "temperature", unit: "C")
  let sensor = try #require(list.devices.first { $0.device.value == "EX-S0" })
  let id = try #require(sensor.device.id)
  let detail = try await viewer.devices(device: id)
  let readings = try #require(detail.series.first { $0.name == "temperature" })
  #expect(readings.unit == "C")
  #expect(readings.points.count == 12)
  #expect(readings.points.last?.id == sensor.lastMeasured?.id)
}

@Test func conflictAndHistory() async throws {
  let viewer = try client()
  let results = try await viewer.search(Search("kind:message"))
  let item = try #require(results.items.first)
  let initial = try await viewer.edits(item.id)
  try #require(initial.writable == true && initial.note == nil)
  let saved = try await viewer.save(.note(item.id, was: nil, value: "first"))
  #expect(saved.counts.done == 1)
  do {
    _ = try await viewer.save(.note(item.id, was: nil, value: "second"))
    Issue.record("A stale write replaced the first note")
  } catch ViewerError.http(409, let problem?) {
    #expect(problem.code == "changed_meanwhile")
    #expect(problem.current == .string("first"))
    #expect(problem.yours == .string("second"))
  }
  let history = try await viewer.history()
  #expect(history.changes.first?.id == saved.id)
  guard case .completed(let undone) = try await viewer.undo(saved.id) else {
    Issue.record("A single note was queued")
    return
  }
  #expect(undone.counts.held == 0)
  let removed = try await viewer.edits(item.id)
  #expect(removed.note == nil)
  _ = try await viewer.redo(saved.id)
  let restored = try await viewer.edits(item.id)
  #expect(restored.note == "first")
  let details = try await viewer.change(saved.id)
  #expect(details.changes?.first?.after == .string("first"))
  _ = try await viewer.save(.favourite(item.id, true))
  _ = try await viewer.save(.tag(item.id, name: "Follow up", enabled: true))
  let marked = try await viewer.edits(item.id)
  #expect(marked.favourite == true)
  #expect(marked.tags?.first?.name == "Follow up")
  _ = try await viewer.save(.favourite(item.id, false))
  _ = try await viewer.save(.tag(item.id, name: "Follow up", enabled: false))
  let cleared = try await viewer.edits(item.id)
  #expect(cleared.favourite == false && cleared.tags?.isEmpty == true)
}
