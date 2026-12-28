import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

let origin = "http://viewer.invalid:8000"
let location = ItemRef(
  key: String(repeating: "b", count: 64), recording: String(repeating: "a", count: 32))

func reply(
  _ request: URLRequest, _ body: String, status: Int = 200, headers: [String: String] = [:]
) throws -> (Data, URLResponse) {
  let url = try #require(request.url)
  let response = try #require(
    HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers))
  return (Data(body.utf8), response)
}

@Test func address() throws {
  #expect(try Server("  HTTP://VIEWER.invalid:8000/ ").url.absoluteString == origin)
  #expect(try Server("http://viewer.invalid:80/").url.absoluteString == "http://viewer.invalid")
  #expect(try Server("https://viewer.invalid:443").url.absoluteString == "https://viewer.invalid")
  for invalid in [
    "", "file:///data", "http://", "http://name@viewer.invalid",
    origin + "/api", origin + "?old", origin + "#view", "http://viewer.invalid:65536",
  ] {
    #expect(throws: ViewerError.invalidServer) { try Server(invalid) }
  }
}

@Test func continuationAndFilters() async throws {
  let viewer = Viewer(server: try Server(origin)) { request in
    let url = try #require(request.url)
    #expect(url.path == "/api/v1/search")
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    let values = Dictionary(
      uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    #expect(values["q"] == "a+b & c#%")
    #expect(!url.absoluteString.contains("+"))
    let filter = try #require(values["filter"])
    let object = try #require(
      JSONSerialization.jsonObject(with: Data(filter.utf8)) as? [String: Any])
    #expect(object["kinds"] as? [String] == ["call"])
    #expect(object["snr_db"] as? [String: Double] == ["above": 3])
    #expect((object["from"] as? String)?.hasPrefix("2025-01-01T00:00:00") == true)
    #expect((object["from"] as? String)?.hasSuffix("Z") == true)
    #expect(object["to"] as? String == "2025-01-01T00:00:01.123456Z")
    let first = values["after"] == nil
    if !first { #expect(values["after"] == "a+/%&=") }
    let after = first ? #""a+/%&=""# : "null"
    let rows =
      first
      ? "[]"
      : #"[{"key":"abc","recording":"def","t":"2025-01-01T00:00:01.123456Z","kind":"call","type":"example","title":"Example","freq_hz":1000,"checked":"none","encrypted":true,"identities":[],"tags":[],"extra":true}]"#
    return try reply(
      request,
      #"{"items":\#(rows),"filter":{"kinds":["call"]},"marker":"m","after":\#(after),"complete":\#(!first),"loading":false,"indexing":false,"notes":[]}"#
    )
  }
  var filter = Filter()
  filter.snrDb = .init(above: 3)
  filter.from = Date(timeIntervalSince1970: 1_735_689_600)
  filter.to = Date(timeIntervalSince1970: 1_735_689_601.123456)
  let query = Search("a+b & c#%", filter: filter)
  let first = try await viewer.calls(query)
  #expect(first.items.isEmpty)
  let cursor = try #require(first.after)
  let second = try await viewer.calls(query, after: cursor)
  let hit = try #require(second.items.first)
  #expect(hit.encrypted && hit.text == nil)
  #expect(abs(hit.t.timeIntervalSince1970 - 1_735_689_601.123456) < 0.000002)
  #expect(second.after == nil)
}

@Test func networkFailures() async throws {
  let server = try Server(origin)
  let offline = Viewer(server: server) { _ in throw URLError(.notConnectedToInternet) }
  await #expect(throws: ViewerError.offline) { try await offline.checkConnection() }
  let timeout = Viewer(server: server) { _ in throw URLError(.timedOut) }
  await #expect(throws: ViewerError.timedOut) { try await timeout.checkConnection() }
  let broken = Viewer(server: server) { try reply($0, "<html>") }
  await #expect(throws: ViewerError.unexpectedReply) { try await broken.checkConnection() }
  let failed = Viewer(server: server) { try reply($0, "", status: 502) }
  await #expect(throws: ViewerError.http(502, nil)) { try await failed.checkConnection() }
}

@Test func cancelledRead() async throws {
  let (began, signal) = AsyncStream.makeStream(of: Void.self)
  let viewer = Viewer(server: try Server(origin)) { request in
    signal.finish()
    try await Task.sleep(for: .seconds(3))
    return try reply(request, #"{"status":"ready"}"#)
  }
  await withThrowingTaskGroup(of: Void.self) { group in
    group.addTask { try await viewer.checkConnection() }
    for await _ in began {}
    group.cancelAll()
    await #expect(throws: CancellationError.self) { try await group.waitForAll() }
  }
}

@Test func expiredCursor() async throws {
  let viewer = Viewer(server: try Server(origin)) { request in
    try reply(
      request, #"{"error":{"code":"list_expired","message":"Start again","retry":false}}"#,
      status: 410)
  }
  do {
    _ = try await viewer.search(after: "old")
    Issue.record("Expected a stale list")
  } catch ViewerError.http(410, let problem?) {
    #expect(problem.needsFreshPage)
    #expect(!problem.retry)
  }
}
