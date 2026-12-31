import Foundation
import Testing

@testable import AirsweeperKit

private func alertReply(_ filter: String) -> String {
  #"{"loading":false,"writable":false,"alerts":[{"id":"00000000-0000-0000-0000-000000000001","name":"Example","when":"match","listed":true,"enabled":true,"filter":\#(filter)}]}"#
}

private func searchParameters(_ url: URL) throws -> [String: String] {
  let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
  return Dictionary(
    uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
}

@Test func filterServerReports() async throws {
  let viewer = Viewer(server: try Server(origin)) { request in
    #expect(request.url?.path == "/api/v1/alerts")
    return try reply(request, alertReply(#"{"message_group":"reports"}"#))
  }
  let inbox = try await viewer.alerts()
  #expect(inbox.alerts.first?.filter.messageGroup?.rawValue == "reports")
}

@Test func filterServerUnknownValues() async throws {
  let filter =
    #"{"message_group":"new_group","mode":"new_mode","kinds":["call","new_kind"],"checks":["passed","new_check"],"has":["audio","new_feature"],"frequencies":[{"new_range":1000}],"identities":[{"new_identity":"Example"}]}"#
  let viewer = Viewer(server: try Server(origin)) { request in
    let url = try #require(request.url)
    if url.path == "/api/v1/alerts" { return try reply(request, alertReply(filter)) }
    #expect(url.path == "/api/v1/search/count")
    let query = try searchParameters(url)
    let sent = try #require(query["filter"])
    var expected = try JSONDecoder().decode([String: Value].self, from: Data(filter.utf8))
    if query["mode"] == "fuzzy" {
      expected.removeValue(forKey: "mode")
    } else {
      #expect(query["mode"] == nil)
    }
    let payload = try JSONDecoder().decode([String: Value].self, from: Data(sent.utf8))
    #expect(payload == expected)
    return try reply(request, #"{"count":2,"state":"exact"}"#)
  }
  let inbox = try await viewer.alerts()
  let saved = try #require(inbox.alerts.first?.filter)
  #expect(saved.kinds == [.call] && saved.checks == [.passed] && saved.has == [.audio])
  #expect(try await viewer.count(Search(filter: saved)).count == 2)
  #expect(try await viewer.count(Search(filter: saved, mode: .fuzzy)).count == 2)
}

@Test func filterServerRoundTrip() async throws {
  let filter = #"""
    {"words":[{"text":"kett*","wildcard":true}],"exclude_words":[{"text":"boat"}],
     "from":"2025-01-01T00:00:01.123456+00:00","frequencies":[{"hz":12000000}],
     "call_visibility":"all","mode":"fuzzy","snr_db":{"above":3},"frame_types":[],
     "new_option":{"nested_id":null,"nestedId":[true,1.25,9007199254740993],"UPPERKey":false},
     "newOption":false}
    """#
  let viewer = Viewer(server: try Server(origin)) { request in
    let url = try #require(request.url)
    if url.path == "/api/v1/alerts" { return try reply(request, alertReply(filter)) }
    #expect(url.path == "/api/v1/search")
    let query = try searchParameters(url)
    let sent = try #require(query["filter"])
    let original = try JSONDecoder().decode([String: Value].self, from: Data(filter.utf8))
    let payload = try JSONDecoder().decode([String: Value].self, from: Data(sent.utf8))
    if query["q"] == "edited" {
      var expected = original
      expected["kinds"] = .array([.string("call")])
      expected["snr_db"] = .object(["above": .integer(3), "upto": .integer(10)])
      expected.removeValue(forKey: "frame_types")
      #expect(payload == expected)
    } else {
      #expect(payload == original, "The alert's search lost part of the server filter")
    }
    return try reply(
      request,
      #"{"items":[],"filter":{},"marker":"m","complete":true,"loading":false,"indexing":false,"notes":[]}"#
    )
  }
  let inbox = try await viewer.alerts()
  let saved = try #require(inbox.alerts.first?.filter)
  #expect(saved.from != nil && saved.snrDb?.above == 3 && saved.frameTypes == [])
  let search = Search(filter: saved)
  #expect(search.mode == .fuzzy)
  _ = try await viewer.search(search)
  var edited = saved
  edited.snrDb?.upto = 10
  edited.frameTypes = nil
  _ = try await viewer.calls(Search("edited", filter: edited))
  _ = try await viewer.search(search)
}
