import AirsweeperKit
import Foundation
import Testing

private func client() throws -> Viewer {
  let address = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_TEST_VIEWER"])
  let server = try Server(address)
  // This suite writes changes. The Python fixture alone selects the disposable server.
  let host = try #require(server.url.host)
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  return Viewer(server: server)
}

@Test func stalledConnection() async throws {
  let address = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_SILENT"])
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
  let messageQuery = Search("kett* -boat", filter: filter)
  let messages = try await viewer.messages(messageQuery)
  let preview = try #require(messages.items.first)
  #expect(messages.filter.messageGroup == .messages)
  let effective = Search(filter: messages.filter)
  let matching = try await viewer.count(effective, marker: messages.marker)
  var remaining = messages.after
  var original = messages.items.map(\.id)
  while let token = remaining {
    let page = try await viewer.messages(messageQuery, after: token)
    original += page.items.map(\.id)
    remaining = page.after
  }
  #expect(matching.count == original.count && matching.state == "exact")
  var replay = try await viewer.search(effective)
  var replayed = replay.items.map(\.id)
  while let token = replay.after {
    replay = try await viewer.search(effective, after: token)
    replayed += replay.items.map(\.id)
  }
  #expect(replayed == original)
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
  let guideID = try #require(detail.guideID)
  #expect(guideID != "type:" + detail.type)
  let guide = try await viewer.entry(guideID)
  #expect(guide.type == "dmr" && guide.name == detail.type && !guide.description.isEmpty)
  let groups = try await viewer.conversations(query)
  let card = try #require(groups.items.first)
  let conversation = try await viewer.conversation(card.id)
  let call = try #require(conversation.calls.first { $0.id == card.id })
  #expect(call.audio == "stored")
  let rows = try await ResultsList(query, scope: .conversations).next(using: viewer)
  let focus = try #require(rows.rows.first?.id)
  #expect(focus == card.id)
  let window = try await CallList(focus, query: query).load(.around, using: viewer)
  #expect(window.focus == focus && window.queue.contains(call.id))
  let state = try await viewer.audioState(call.id)
  let track = try await Playback(window.queue).next(from: 0, using: viewer)
  let playing = try #require(track)
  #expect(try playing.url == viewer.audioURL(playing.id))
  try #require(state.original.available)
  let full = try await viewer.audio(call.id)
  #expect(full.data.count == state.original.bytes)
  #expect(full.etag == state.original.etag)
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

  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let store = OfflineStore(
    directory: directory, server: viewer.server, chunk: max(1, full.size / 2))
  let savedCall = try #require(OfflineCall(item: try await viewer.item(call.id)))
  try await store.download(savedCall, using: viewer)
  let saved = try #require(try await store.files().first)
  let local = try #require(saved.track(index: 0)?.url)
  #expect(local.isFileURL)
  #expect(try Data(contentsOf: local) == full.data)
  #expect(saved.call.time != "Time unknown" && saved.call.frequency != "Frequency unknown")
  #expect(saved.call.length != "Length unknown")
  try await store.removeAll()
  #expect(!FileManager.default.fileExists(atPath: local.path))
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
  let key = UUID()
  let edit = Edit.note(item.id, was: nil, value: "first")
  let saved = try await viewer.save(edit, idempotencyKey: key)
  let replay = try await viewer.save(edit, idempotencyKey: key)
  #expect(replay.id == saved.id)
  do {
    _ = try await viewer.undo(saved.id, idempotencyKey: key)
    Issue.record("The viewer reused an edit key for undo")
  } catch ViewerError.http(409, let problem?) {
    #expect(problem.code == "idempotency_conflict")
  }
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

@Test func reportsAndLinks() async throws {
  let viewer = try client()
  let list = try await viewer.catalogue()
  let guide = try #require(list.entries.first { $0.type == "dmr" })
  let entry = try await viewer.entry(guide.id)
  #expect(entry.name == guide.name && !entry.description.isEmpty)
  let first = try await viewer.search()
  let id = try #require(first.items.first?.id)
  let resolved = try await viewer.resolve([id, id])
  #expect(resolved == [.current(id), .current(id)])
  let day = try await viewer.day()
  #expect(day.state == "ready")
  let page = try #require(day.page)
  #expect(page.counts.call > 0)
  #expect(day.calendar.contains(day.date))
  #expect(day.to.timeIntervalSince(day.from) == 25 * 3600)
  let picked = try #require(page.conversations.first)
  let calls = try await CallList(picked.id, query: day.search()).load(.around, using: viewer)
  #expect(!calls.queue.isEmpty)
  let absent = try await viewer.day(date: "2025-10-01")
  #expect(absent.state == "absent" && absent.page == nil)
  let selected = try await viewer.day(date: day.date, words: "kettle")
  #expect(selected.page?.matches != nil)
  let inbox = try await viewer.alerts()
  let count = try await viewer.unreadAlerts()
  #expect(count == 1)
  let summary = try #require(inbox.alerts.first?.unread)
  #expect(summary.count == 7)
  let example = try #require(summary.items.first)
  let opened = try await viewer.item(example.id)
  #expect(opened.id == example.id)
  #expect(try await viewer.unreadAlerts() == 1)
}
