import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@Test func savedAddressRoundTripsOrderAndFilters() throws {
  let filter: Filter = try Viewer.decode(
    Data(
      """
      {"kinds":["call"],"types":["example","other"],"has":["audio","transcript"],
       "call_visibility":"visible","from":"2025-01-02T12:30:01.123456Z","encrypted":false,
       "identities":[{"id":"example::A"},{"value":"B"}],
       "frequencies":[{"hz":1000000,"tolerance":20},{"low":2000000,"high":3000000}],
       "seconds":{"low":1.25,"high":4},"historical":true,"fields":[{"name":"code","value":"7"}]}
      """.utf8))
  let original = Search("example+words -ignored", filter: filter, mode: .fuzzy, sort: .longest)
  let saved = try SavedSearchAddress(original)
  #expect(saved.sort == "longest")
  #expect(saved.filters["freq"] == ["1000000~20", "2000000..3000000"])
  #expect(saved.filters["length"] == ["1.25..4"])
  #expect(saved.filters["from"] == ["2025-01-02T12:30:01.123456Z"])
  #expect(saved.filters["encrypted"] == ["no"])
  #expect(saved.filters["field.code"] == ["7"])
  let replay = try saved.search()
  #expect(replay.sort == .longest)
  #expect(try replay.parameters() == original.parameters())
}

@Test func savedAddressReplaysAppliedDigitalFiltersAndOrder() throws {
  var controls = SearchOptions()
  controls.minimumSeconds = "0.0000001"
  controls.belowSeconds = "4.5"
  controls.frequencyMHz = "446"
  controls.belowMHz = "446.2"
  controls.status = .audio
  controls.slot = 2
  controls.colourCode = 0
  let applied = try controls.search("example+words", scope: .calls)
    .ordered(.shortest, scope: .calls, speech: true)
  let saved = try SavedSearchAddress(applied)
  #expect(saved.sort == "shortest")
  #expect(saved.filters["q"] == ["example+words"])
  #expect(saved.filters["field.status"] == ["audio"])
  #expect(saved.filters["field.slot"] == ["2"])
  #expect(saved.filters["field.colour"] == ["0"])
  #expect(saved.filters["freq"] == ["446000000..446200000"])
  #expect(saved.filters["length"] == ["0.0000001..4.5"])
  let replay = try saved.search()
  #expect(try SavedSearchAddress(replay) == saved)
  #expect(replay.sort == .shortest && replay.filter.kinds == [.call])
  #expect(replay.filter.has == [.transcript] && replay.filter.callVisibility == .visible)
}

@Test func savedAddressKeepsBrowserFiltersOrRefusesUnsupportedOnes() throws {
  let web = SavedSearchAddress(
    filters: [
      "q": ["one", "two"], "mode": ["fuzzy"], "snr": ["-1.5"], "said": ["example words"],
      "has": ["audio", "future_condition"], "tag": ["example", "second"],
      "checked_clear": ["yes"],
    ], sort: "-t")
  let query = try web.search()
  #expect(query.text == "one two" && query.mode == .fuzzy && query.sort == nil)
  let wire = try #require(try query.parameters()["filter"] ?? nil)
  let json = try JSONDecoder().decode([String: Value].self, from: Data(wire.utf8))
  #expect(json["has"] == .array([.string("audio"), .string("future_condition")]))
  #expect(json["snr_db"] == .object(["low": .number(-1.5), "upto": .number(-1.5)]))
  #expect(
    json["words"]
      == .array([.object(["place": .string("said"), "text": .string("example words")])]))
  #expect(json["checked_clear"] == .bool(true))
  #expect(throws: SavedSearchError.unsupportedFilter) {
    try SavedSearchAddress(filters: ["kind": ["call"], "unrecognised": ["limit it"]]).search()
  }
  #expect(throws: SavedSearchError.unsupportedFilter) {
    try SavedSearchAddress(filters: ["mode": ["meaning"]]).search()
  }
  #expect(throws: SavedSearchError.unsupportedOrder) {
    try SavedSearchAddress(filters: [:], sort: "future_order").search()
  }
  let unknown: Filter = try Viewer.decode(
    Data(#"{"call_visibility":"visible","future":{"new_key":true}}"#.utf8))
  #expect(throws: SavedSearchError.unsupportedFilter) {
    try SavedSearchAddress(Search(filter: unknown))
  }
  let exclusive: Filter = try Viewer.decode(Data(#"{"seconds":{"above":3}}"#.utf8))
  #expect(throws: SavedSearchError.unsupportedFilter) {
    try SavedSearchAddress(Search(filter: exclusive))
  }
}

@Test func savedAddressWritesAndConflictsUseTheDisplayedValue() async throws {
  let id = "10000000-0000-4000-8000-000000000001"
  let path = "/api/v1/edits/saved-searches"
  let saved =
    #"{"id":"\#(id)","name":"Example watch","filters":{"kind":["call"],"tag":["one","two"]},"sort":"oldest"}"#
  let viewer = Viewer(server: try Server("https://fixture.invalid")) { request in
    let url = try #require(request.url)
    if request.httpMethod != "GET" {
      #expect(request.value(forHTTPHeaderField: "Origin") == "https://fixture.invalid")
      #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
      #expect(request.value(forHTTPHeaderField: "Idempotency-Key") == nil)
      let body = try #require(request.httpBody)
      let fields = try JSONDecoder().decode([String: Value].self, from: body)
      #expect(fields["sort"] == .string("oldest"))
      #expect(fields["name"] == .string("Example watch"))
      #expect(
        fields["filters"]
          == .object([
            "kind": .array([.string("call")]),
            "tag": .array([.string("one"), .string("two")]),
          ]))
    }
    switch (request.httpMethod, url.path) {
    case ("POST", path): return try savedReply(url, 201, #"{"saved":\#(saved)}"#)
    case ("GET", path): return try savedReply(url, 200, #"{"searches":[\#(saved)]}"#)
    case ("GET", path + "/" + id): return try savedReply(url, 200, saved)
    case ("GET", "/api/v1/search"):
      let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
      #expect(items.contains(URLQueryItem(name: "sort", value: "oldest")))
      let filter = try #require(items.first(where: { $0.name == "filter" })?.value)
      #expect(filter == #"{"kinds":["call"],"tags":["one","two"]}"#)
      return try savedReply(
        url, 200,
        """
        {"items":[],"filter":\(filter),"sort":"oldest","marker":"page","complete":true,
         "loading":false,"indexing":false,"notes":[]}
        """)
    case ("DELETE", path + "/" + id):
      return try savedReply(
        url, 409,
        """
        {"error":{"code":"changed_meanwhile","message":"Another window changed this.","retry":false,
         "yours":null,"current":{"name":"Changed","filters":{"kind":["call"]},"sort":"oldest"}}}
        """)
    default: throw ViewerError.invalidRequest
    }
  }
  let created = try await viewer.saveSearch(
    named: "Example watch",
    address: .init(
      filters: ["kind": ["call"], "tag": ["one", "two"]], sort: "oldest"))
  #expect(created.id.uuidString.lowercased() == id)
  #expect(try await viewer.savedSearches().map(\.id) == [created.id])
  let listed = try await viewer.savedSearch(created.id)
  #expect(try await viewer.search(listed.address.search()).sort == "oldest")
  do {
    try await viewer.deleteSearch(listed)
    Issue.record("Stale saved search was deleted")
  } catch ViewerError.http(409, let problem?) {
    #expect(problem.code == "changed_meanwhile" && problem.yours == .null)
    guard case .object(let current) = problem.current else {
      Issue.record("Missing the current value of the saved search")
      return
    }
    #expect(current["name"] == .string("Changed"))
  }
}

@Test func followingUsesTheQueueAndOpaqueSeenMarker() async throws {
  let id = try #require(UUID(uuidString: "20000000-0000-4000-8000-000000000001"))
  let key = "0123456789abcdef0123456789abcdef"
  let recording = "abcdef0123456789abcdef0123456789"
  let path = "/api/v1/follows/" + id.uuidString.lowercased()
  let marker = "turn+2/=="
  let viewer = Viewer(server: try Server("https://fixture.invalid")) { request in
    let url = try #require(request.url)
    if url.path == path {
      if let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
        let items = parts.queryItems
      {
        #expect(
          items == [
            URLQueryItem(name: "marker", value: marker),
            URLQueryItem(name: "queue_offset", value: "100"),
          ])
        #expect(parts.percentEncodedQuery?.contains("%2B") == true)
      }
      return try savedReply(
        url, 200,
        """
        {"name":"Example watch","marker":"\(marker)","unseen_calls":1,"audible_calls":1,
         "loading":false,"queue":[{"key":"\(key)","rec":"\(recording)"}],"items":[]}
        """)
    }
    #expect(url.path == path + "/seen" && request.httpMethod == "POST")
    let body = try #require(request.httpBody)
    #expect(try JSONDecoder().decode([String: String].self, from: body) == ["marker": marker])
    return try savedReply(
      url, 409, #"{"error":{"code":"stale","message":"Refresh the list.","retry":false}}"#)
  }
  let report = try await viewer.followReport(id)
  #expect(report.queue.map(\.id) == [ItemRef(key: key, recording: recording)])
  _ = try await viewer.followQueue(id, after: 100, marker: report.marker)
  do {
    _ = try await viewer.markFollowSeen(id, marker: report.marker)
    Issue.record("A stale marker was accepted")
  } catch ViewerError.http(409, let problem?) {
    #expect(problem.code == "stale")
  }
}

@Test func savedAddressDoesNotRetryAnUnconfirmedWrite() async throws {
  actor Requests {
    var count = 0
    func add() { count += 1 }
  }
  let requests = Requests()
  let viewer = Viewer(server: try Server("https://fixture.invalid")) { request in
    await requests.add()
    return try savedReply(#require(request.url), 502, "Bad gateway")
  }
  await #expect(throws: ViewerError.writeUnconfirmed) {
    try await viewer.saveSearch(named: "Example watch", address: .init(filters: ["kind": ["call"]]))
  }
  #expect(await requests.count == 1)
}

private func savedReply(_ url: URL, _ status: Int, _ reply: String) throws -> (Data, URLResponse) {
  let http = try #require(
    HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
  return (Data(reply.utf8), http)
}
