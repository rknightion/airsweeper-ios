import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

private func viewerReply(_ reply: String, status: Int = 200) throws -> Viewer {
  Viewer(server: try Server("https://fixture.invalid")) { request in
    let url = try #require(request.url)
    let response = try #require(
      HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    return (Data(reply.utf8), response)
  }
}

private func page(_ order: String? = nil, rows: String = "", speech: Bool = false) -> String {
  let sort = order.map { "\"sort\":\"\($0)\"," } ?? ""
  let filter = speech ? #"{"has":["transcript"]}"# : "{}"
  return """
    {\(sort)"items":[\(rows)],"filter":\(filter),"marker":"first","complete":true,
    "loading":false,"indexing":false,"notes":[]}
    """
}

@Test func conversationMatchingDurationIsOptional() async throws {
  for expected: Double? in [nil, 0, 4.25] {
    let duration = expected.map { "\"matching_seconds\":\($0)," } ?? ""
    let row = """
      {"key":"sample","recording":"example","title":"Test call","type":"example",
      "start":"2025-01-02T12:00:00Z","seconds":12.5,\(duration)"calls":4,"matching":2,
      "freq_hz":1000000,"encrypted":false,"some_encrypted":false,"sound":false,
      "speakers":[],"members":[],"tags":[],"more_speakers":0}
      """
    let viewer = try viewerReply(page("longest", rows: row))
    let result = try await viewer.conversations(Search(sort: .longest))
    let card = try #require(result.items.first)
    #expect(card.seconds == 12.5)
    #expect(card.matchingSeconds == expected)
  }
}

@Test func eachOrderAndSpeechCombination() async throws {
  for scope in [Scope.everything, .calls, .conversations] {
    let list: ListKind = scope == .conversations ? .conversations : .search
    let choices = ResultOrder.choices(in: list)
    let extra = list == .search ? ["strongest", "frequency"] : ["most_calls"]
    #expect(choices.map(\.rawValue) == ["newest", "oldest", "longest", "shortest"] + extra)
    for order in choices {
      for speech in scope == .everything ? [false] : [true, false] {
        let base = try SearchOptions().search("", scope: scope)
        let query = base.ordered(order, scope: scope, speech: speech)
        let visible = base.ordered(order, scope: scope, speech: speech, includeShort: true)
        #expect(visible.filter.callVisibility == nil)
        #expect(visible.filter.has == query.filter.has)
        let values = try query.page("next")
        #expect(values["sort"] == order.rawValue)
        #expect(values["after"] == "next")
        #expect(try query.parameters()["sort"] == nil)
        let json = try #require(values["filter"] ?? nil)
        #expect(json.contains(#""call_visibility":"visible""#) == (scope != .everything))
        #expect(json.contains("transcript") == speech)
        let viewer = try viewerReply(page(order.rawValue, speech: speech))
        let results = try await ResultsList(query, scope: scope).next(using: viewer)
        #expect(results.marker == "first" && results.notes.isEmpty)
      }
    }
  }
}

@Test func speechPreservesNewerFilterValues() throws {
  let json = #"{"has":["future","audio"],"new_key":{"other_key":true}}"#
  var filter: Filter = try Viewer.decode(Data(json.utf8))
  filter.requireSpeech()
  filter.requireSpeech()
  let values = try Search(filter: filter).page(nil)
  #expect(
    values["filter"] == #"{"has":["future","audio","transcript"],"new_key":{"other_key":true}}"#)
}

@Test @MainActor func oldViewerAndIgnoredOrder() async throws {
  let old = try viewerReply(page())
  let first = try await old.calls()
  #expect(first.sort == nil && first.notes.contains { $0.contains("Update the viewer") })
  let ordered = Search(sort: .longest)
  await #expect(throws: ViewerUpdateRequired.self) { try await old.conversations(ordered) }
  let mismatch = try viewerReply(page("newest"))
  await #expect(throws: ViewerUpdateRequired.self) {
    try await mismatch.calls(ordered, after: "next")
  }
  var speech = ordered
  speech.filter.requireSpeech()
  let ignored = try viewerReply(page("longest"))
  await #expect(throws: ViewerUpdateRequired.self) { try await ignored.calls(speech) }
  for code in ["bad_filter", "bad_sort"] {
    let refused = try viewerReply(
      #"{"error":{"code":"\#(code)","message":"Unknown control","retry":false}}"#, status: 400)
    let state = ReadState<ResultsList>()
    await state.load { try await ResultsList(speech, scope: .calls).next(using: refused) }
    let update = try #require(state.updateRequired)
    #expect(update.localizedDescription.contains(code == "bad_filter" ? "With speech" : "Longest"))
    #expect(state.value == nil)
    await state.load { try await ResultsList(Search(), scope: .calls).next(using: old) }
    #expect(state.updateRequired == nil && state.error == nil)
  }
}

@Test func longestPagesUseTheSameOrderAndSpeech() async throws {
  let viewer = Viewer(server: try Server("https://fixture.invalid")) { request in
    let url = try #require(request.url)
    let params = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    #expect(url.path == "/api/v1/search")
    #expect(params.contains(URLQueryItem(name: "sort", value: "longest")))
    let json = try #require(params.first { $0.name == "filter" }?.value)
    let filter: Filter = try Viewer.decode(Data(json.utf8))
    #expect(filter.has == [.transcript] && filter.kinds == [.call])
    let second = params.contains(URLQueryItem(name: "after", value: "next"))
    let row = """
      {"key":"\(second ? "two" : "one")","recording":"b","title":"Sample","type":"test","kind":"call",
      "t":"2025-01-02T12:00:00Z","freq_hz":1000000,"checked":"none","encrypted":false,
      "identities":[],"tags":[],"transcript":"done","seconds":\(second ? 3 : 10)}
      """
    var reply = page("longest", rows: row, speech: true)
    if !second {
      reply.insert(contentsOf: #""after":"next","#, at: reply.index(after: reply.startIndex))
    }
    let response = try #require(
      HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
    return (Data(reply.utf8), response)
  }
  var query = Search(limit: 1, sort: .longest)
  query.filter.requireSpeech()
  let result = try await ResultsList(query, scope: .calls).next(using: viewer).next(using: viewer)
  let lengths = result.rows.compactMap { row -> Double? in
    guard case .item(let hit) = row else { return nil }
    return hit.seconds
  }
  #expect(result.after == nil && lengths == [10, 3])
}

@Test func rowSpeechStates() async throws {
  for (state, label) in [
    ("done", "Example words"), ("waiting", "Waiting for transcription"),
    ("no_speech", "No speech"), ("failed", "Transcription failed"),
    ("not_allowed", "Transcription not allowed"),
  ] {
    let hit = """
      {"key":"a","recording":"b","title":"Sample","type":"test","kind":"call",
      "t":"2025-01-02T12:00:00Z","freq_hz":1000000,"checked":"none","encrypted":false,
      "identities":[],"tags":[],"transcript":"\(state)","text":"Example words"}
      """
    let result = try await viewerReply(page("newest", rows: hit)).calls()
    #expect(result.items.first?.transcriptLabel == label)
  }
}
