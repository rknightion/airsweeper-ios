import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

private let renameID = "a0000000-0000-4000-8000-000000000001"
private let renamePath = "/api/v1/edits/saved-searches/\(renameID)/rename"

private func displayedSearch(sort: String = #""future_order""#) throws -> SavedSearch {
  try Viewer.decode(
    Data(
      """
      {"id":"\(renameID)","name":"Example watch","filters":{"future_field":["first","second"]},"sort":\(sort)}
      """.utf8))
}

@Test func savedSearchRenameSendsTheWholeDisplayedValue() async throws {
  let prior = try displayedSearch()
  let viewer = try renameViewer(
    200,
    """
    {"saved":{"id":"\(renameID)","name":"New example","filters":{"future_field":["first","second"]},"sort":"future_order"}}
    """
  ) { request in
    let body = try #require(request.httpBody)
    let fields = try JSONDecoder().decode([String: Value].self, from: body)
    #expect(
      fields == [
        "name": .string("New example"),
        "previous": .object([
          "id": .string(renameID), "name": .string("Example watch"),
          "filters": .object(["future_field": .array([.string("first"), .string("second")])]),
          "sort": .string("future_order"),
        ]),
      ])
  }
  let named = try await viewer.renameSearch(prior, named: " New example ")
  #expect(named.id == prior.id && named.address == prior.address && named.name == "New example")
}

@Test func savedSearchRenameRejectsAStaleSnapshotIncludingDefaultOrder() async throws {
  let viewer = try renameViewer(
    409,
    """
    {"error":{"code":"changed_meanwhile","message":"This saved search changed. Read it again before renaming.","retry":false}}
    """
  ) { request in
    let body = try #require(request.httpBody)
    let fields = try JSONDecoder().decode([String: Value].self, from: body)
    guard case .object(let previous) = fields["previous"] else {
      Issue.record("Missing displayed search in the rename request")
      return
    }
    #expect(previous["sort"] == .null)
  }
  do {
    _ = try await viewer.renameSearch(displayedSearch(sort: "null"), named: "New example")
    Issue.record("The app treated a stale rename as saved")
  } catch ViewerError.http(409, let problem?) {
    #expect(problem.code == "changed_meanwhile")
  }
}

@Test(arguments: [404, 405]) func savedSearchRenameOnOlderViewers(_ status: Int) async throws {
  let code = status == 404 ? "not_found" : "method_not_allowed"
  let viewer = try renameViewer(
    status, #"{"error":{"code":"\#(code)","message":"Unavailable.","retry":false}}"#)
  let prior = try displayedSearch()
  await #expect(throws: SavedSearchRenameError.viewerUpdateRequired) {
    try await viewer.renameSearch(prior, named: "New example")
  }
  let older = try renameViewer(404, "Not found")
  await #expect(throws: SavedSearchRenameError.viewerUpdateRequired) {
    try await older.renameSearch(prior, named: "New example")
  }
  let missing = try renameViewer(
    404, #"{"error":{"code":"no_saved_search","message":"Missing.","retry":false}}"#)
  await #expect(throws: SavedSearchRenameError.missing) {
    try await missing.renameSearch(prior, named: "New example")
  }
}

@Test func savedSearchRenameNeverReplaysAnUnconfirmedWrite() async throws {
  actor Requests {
    var count = 0
    func add() { count += 1 }
  }
  let prior = try displayedSearch()
  for (status, payload) in [
    (500, #"{"error":{"code":"internal","message":"Something went wrong.","retry":false}}"#),
    (200, #"{"saved":false}"#),
    (
      200,
      #"{"saved":{"id":"\#(renameID)","name":"New example","filters":{"future_field":["first","second"]},"sort":"newest"}}"#
    ),
  ] {
    let requests = Requests()
    let viewer = try renameViewer(status, payload) { _ in await requests.add() }
    await #expect(throws: ViewerError.writeUnconfirmed) {
      try await viewer.renameSearch(prior, named: "New example")
    }
    #expect(await requests.count == 1)
  }
}

private func renameViewer(
  _ status: Int, _ reply: String,
  inspect: @escaping @Sendable (URLRequest) async throws -> Void = { _ in }
) throws -> Viewer {
  Viewer(server: try Server("https://fixture.invalid")) { request in
    let url = try #require(request.url)
    #expect(url.path == renamePath && request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "Origin") == "https://fixture.invalid")
    #expect(request.value(forHTTPHeaderField: "Idempotency-Key") == nil)
    try await inspect(request)
    let response = try #require(
      HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    return (Data(reply.utf8), response)
  }
}
