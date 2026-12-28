import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@Test func controlsAndEmptyPages() async throws {
  var options = SearchOptions()
  options.frequency = "3.5"
  #expect(throws: ViewerError.invalidRequest) { try options.search("", scope: .calls) }
  options.frequency = "12000000"
  options.type = " ex "
  options.fuzzy = true
  options.audio = true
  options.kind = .message
  options.to = .distantPast
  options.from = .now
  #expect(throws: ViewerError.invalidRequest) { try options.search("", scope: .everything) }
  options.to = nil
  let search = try options.search("word", scope: .calls)
  #expect(search.mode == .fuzzy && search.filter.types == ["ex"])
  #expect(search.filter.has == [.audio] && search.filter.kinds == [.call])
  let viewer = Viewer(server: try Server(origin)) { request in
    let url = try #require(request.url)
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    let filter = try #require(items.first { $0.name == "filter" }?.value)
    #expect(filter.contains(#""hz":12000000"#))
    #expect(items.contains(URLQueryItem(name: "q", value: "word")))
    let next = items.contains(URLQueryItem(name: "after", value: "a+b"))
    let token = next ? "null" : #""a+b""#
    let marker = next ? "second" : "first"
    return try reply(
      request,
      #"{"items":[],"filter":{},"marker":"\#(marker)","after":\#(token),"complete":\#(next),"loading":false,"indexing":false,"notes":[]}"#
    )
  }
  let first = try await ResultsList(search, scope: .calls).next(using: viewer)
  #expect(first.rows.isEmpty && first.after == "a+b")
  let end = try await first.next(using: viewer)
  #expect(end.after == nil && end.marker == "first")
}

@Test @MainActor func refreshRetainsRowsAndIgnoresLateResults() async {
  let state = ReadState<Int>()
  await state.load { 4 }
  await state.load { throw ViewerError.offline }
  #expect(state.value == 4 && state.error == .offline)
  await state.load {
    await state.load { 6 }
    return 5
  }
  #expect(state.value == 6 && state.error == nil && !state.loading)
}

@Test func orderedResolutionAndLocalMoves() async throws {
  let other = ItemRef(key: location.key, recording: String(repeating: "c", count: 32))
  let viewer = Viewer(server: try Server(origin)) { request in
    #expect(request.httpMethod == "POST" && request.url?.path == "/api/v1/items/resolve")
    #expect(request.value(forHTTPHeaderField: "Origin") == origin)
    #expect(request.value(forHTTPHeaderField: "Idempotency-Key") == nil)
    let body = try #require(request.httpBody)
    let batch = try #require(JSONDecoder().decode([String: [ItemRef]].self, from: body)["items"])
    if batch.count == 200 {
      let gone = Array(repeating: #"{"status":"gone"}"#, count: 200).joined(separator: ",")
      return try reply(request, #"{"items":[\#(gone)]}"#)
    }
    #expect(batch == [location, other])
    let items = String(decoding: try JSONEncoder().encode(batch), as: UTF8.self)
    return try reply(
      request,
      #"{"items":[{"status":"moved","key":"\#(other.key)","recording":"\#(other.recording)"},{"status":"ambiguous","candidates":\#(items),"more":true,"new":3}]}"#
    )
  }
  let statuses = try await viewer.resolve(Array(repeating: location, count: 201) + [other])
  #expect(
    statuses == Array(repeating: .gone, count: 200) + [
      .moved(other), .ambiguous([location, other], more: true),
    ])
  let links = [Bookmark(id: location, type: "new"), Bookmark(id: other, type: "old")]
  let saved = Bookmark.updated(links, moves: [location: other])
  #expect(saved.map(\.id) == [other] && saved.first?.type == "new")
  let lost = Viewer(server: try Server(origin)) { _ in throw URLError(.networkConnectionLost) }
  await #expect(throws: ViewerError.offline) { try await lost.resolve([location]) }
  let short = Viewer(server: try Server(origin)) { try reply($0, #"{"items":[]}"#) }
  await #expect(throws: ViewerError.unexpectedReply) { try await short.resolve([location]) }
}

@Test func detailFormatting() throws {
  let parts: [Part] = try Viewer.decode(
    Data(
      #"""
      [{"name":"a","label":"A","as":"mhz","value":1000001},
       {"name":"b","label":"B","as":"length","value":null},
       {"name":"c","label":"C","hidden":"Withheld","value":123}]
      """#.utf8))
  #expect(parts.map(\.display) == [frequencyLabel(1_000_001), "Length unknown", "Withheld"])
  #expect(frequencyLabel(1_000_001) != frequencyLabel(1_000_000))
}

@Test func conversationWindowsAndPlayback() async throws {
  func key(_ c: String) -> String { String(repeating: c, count: 64) }
  let before = ItemRef(key: key("1"), recording: location.recording)
  let last = ItemRef(key: key("4"), recording: location.recording)
  let viewer = Viewer(server: try Server(origin)) { request in
    let url = try #require(request.url)
    if url.path.hasSuffix("/audio/state") {
      if url.path.contains(before.key) {
        return try reply(
          request,
          #"{"original":{"state":"missing","message":"Gone","retry":false},"cleaned":{"state":"not_made"}}"#
        )
      }
      #expect(url.path.contains(location.key))
      return try reply(
        request,
        #"{"original":{"state":"available","bytes":45,"etag":"\"new\""},"cleaned":{"state":"not_made"}}"#
      )
    }
    let side = try #require(
      URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first {
        $0.name == "side"
      }?.value)
    func row(_ id: String, encrypted: Bool = false, copy: Bool = false) -> String {
      let original = copy ? "\"\(location.key)\"" : "null"
      return
        #"{"key":"\#(id)","recording":"\#(location.recording)","t":"2025-01-01T00:00:00Z","freq_hz":123,"title":"Example","status":"ok","audio":"stored","encrypted":\#(encrypted),"copy_of":\#(original),"transcript":{"state":"done","text":"Example"}}"#
    }
    let rows: [String]
    switch side {
    case "before":
      #expect(url.path.contains(location.key))
      rows = [row(before.key)]
    case "after":
      #expect(url.path.contains(String(repeating: "3", count: 64)))
      rows = [row(last.key)]
    default:
      rows = [
        row(location.key), row(String(repeating: "2", count: 64), encrypted: true),
        row(String(repeating: "3", count: 64), copy: true),
      ]
    }
    return try reply(
      request,
      #"{"several":false,"kind":"call","key":"\#(location.key)","recording":"\#(location.recording)","earlier":\#(side == "before" ? 0 : 1),"later":\#(side == "after" ? 0 : 1),"calls":[\#(rows.joined(separator: ","))]}"#
    )
  }
  let centre = try await CallList(location).load(.around, using: viewer)
  #expect(centre.calls[1].preview == "Encrypted")
  #expect(centre.queue == [location])
  let left = try await centre.load(.before, using: viewer)
  #expect(left.earlier == 0 && left.later == 1)
  let full = try await left.load(.after, using: viewer)
  #expect(full.earlier == 0 && full.later == 0)
  #expect(full.focus == location && full.queue == [before, location, last])
  let entire = try await centre.complete(using: viewer)
  #expect(entire.queue == full.queue)
  let regrouped = Viewer(server: try Server(origin)) { request in
    try reply(
      request,
      #"{"several":false,"kind":"call","key":"new","recording":"r","total":12,"calls":[]}"#)
  }
  await #expect(throws: ViewerError.conversationChanged) {
    try await centre.complete(using: regrouped)
  }
  let list = Playback(full.queue)
  let track = try await list.next(from: 0, using: viewer)
  #expect(track?.id == location && track?.index == 1)
  #expect(try track?.url == viewer.audioURL(location))
  #expect(try await list.next(from: 3, using: viewer) == nil)
  let cleaned = Playback([location], copy: .cleaned)
  #expect(try await cleaned.next(from: 0, using: viewer) == nil)
}

@Test func pendingDayAndAfterOnlyDevices() async throws {
  let viewer = Viewer(server: try Server(origin)) { request in
    if request.url?.path == "/api/v1/devices" {
      return try reply(
        request,
        #"{"devices":[],"after":"next page","recent":[],"series":[],"more_series":false,"future":42}"#
      )
    }
    return try reply(
      request,
      #"{"from":"2025-03-30T00:00:00Z","to":"2025-03-30T23:00:00Z","date":"2025-03-30","calendar":[],"loading":true,"history":30,"state":"pending","page":null}"#
    )
  }
  let day = try await viewer.day()
  #expect(day.page == nil && day.state == "pending")
  #expect(Day.dateLabel(day.pickerDate) == day.date)
  let filter = day.search(kind: .frame).filter
  #expect(filter.from == day.from && filter.to == day.to && filter.routine == true)
  #expect(try await viewer.devices().after == "next page")
}
