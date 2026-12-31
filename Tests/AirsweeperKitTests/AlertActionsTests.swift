import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

private let alertID = "aaaaaaaa-0000-4000-8000-000000000001"
private let marker = "bbbbbbbb-0000-4000-8000-000000000002"

private func inbox(_ metadata: String, writable: Bool = true) -> String {
  """
  {"loading":false,"writable":\(writable),"alerts":[{"id":"\(alertID)","name":"Example rule",
   "when":"word","word":"sample","listed":false,"enabled":true,"filter":{},
   "unread":{"marker":"\(marker)","count":7,"items":[]}\(metadata)}]}
  """
}

@Test func alertActionsUseTheDisplayedVersion() async throws {
  let viewer = Viewer(server: try Server(origin)) { request in
    switch request.url?.path {
    case "/api/v1/alerts":
      #expect(request.httpMethod == "GET")
      return try reply(
        request, inbox(#", "revision":"first", "snoozed_until":"2025-01-02T12:00:00.125+00:00""#))
    case "/api/v1/alerts/\(alertID)/seen", "/api/v1/alerts/\(alertID)/snooze":
      #expect(request.httpMethod == "POST")
      #expect(request.value(forHTTPHeaderField: "Origin") == origin)
      #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
      #expect(request.value(forHTTPHeaderField: "Idempotency-Key") == nil)
      let data = try #require(request.httpBody)
      let body = try JSONDecoder().decode([String: Value].self, from: data)
      if request.url?.lastPathComponent == "seen" {
        #expect(body == ["marker": .string(marker)])
        return try reply(request, "{}")
      }
      #expect(body == ["revision": .string("first"), "minutes": .integer(60)])
      return try reply(
        request,
        #"{"error":{"code":"stale_preview","message":"The rule changed","retry":false}}"#,
        status: 409)
    default: throw ViewerError.invalidRequest
    }
  }
  let snapshot = try await viewer.alerts()
  let rule = try #require(snapshot.alerts.first)
  #expect(snapshot.unreadCount == 1)  // Rules with unread matches, not the number of examples.
  #expect(rule.snoozedUntil != nil)
  try await viewer.markAlertSeen(rule)
  do {
    try await viewer.snoozeAlert(rule, minutes: 60)
    Issue.record("Snoozing a stale alert did not return a conflict")
  } catch ViewerError.http(409, let problem) {
    #expect(problem?.code == "stale_preview")
  }
}

@Test(arguments: [200, 409, 404, 405])
func alertActionsTurnOffOnlyWithTheDisplayedRevision(_ status: Int) async throws {
  actor Requests {
    var writes: [String] = []
    func record(_ path: String) { writes.append(path) }
  }
  let requests = Requests()
  let path = "/api/v1/alerts/\(alertID)/off-if-current"
  let viewer = Viewer(server: try Server(origin)) { request in
    let requestedPath = try #require(request.url?.path)
    if requestedPath == "/api/v1/alerts" && request.httpMethod == "GET" {
      return try reply(request, inbox(#", "revision":"displayed""#))
    }
    await requests.record(requestedPath)
    try #require(requestedPath == path)
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "Origin") == origin)
    let data = try #require(request.httpBody)
    let fields = try JSONDecoder().decode([String: String].self, from: data)
    #expect(fields == ["revision": "displayed"])
    let body =
      status == 409
      ? #"{"error":{"code":"stale_preview","message":"The rule changed","retry":false}}"# : "{}"
    return try reply(request, body, status: status)
  }
  let rule = try #require(try await viewer.alerts().alerts.first)
  switch status {
  case 200:
    try await viewer.turnOffAlert(rule)
  case 409:
    do {
      try await viewer.turnOffAlert(rule)
      Issue.record("A stale turn-off did not return a conflict")
    } catch ViewerError.http(409, let problem) {
      #expect(problem?.code == "stale_preview")
    }
  default:
    do {
      try await viewer.turnOffAlert(rule)
      Issue.record("A Viewer without guarded turn-off did not request an update")
    } catch AlertActionError.turnOffRequiresUpdate {
      #expect(
        AlertActionError.turnOffRequiresUpdate.localizedDescription
          == "Update the viewer to turn off alerts in the app.")
    }
  }
  #expect(await requests.writes == [path])
}

@Test func alertActionsPreserveOlderReads() async throws {
  let viewer = Viewer(server: try Server(origin)) { request in
    #expect(request.httpMethod == "GET")
    return try reply(request, inbox("", writable: false))
  }
  let snapshot = try await viewer.alerts()
  let rule = try #require(snapshot.alerts.first)
  #expect(!snapshot.writable && snapshot.unreadCount == 1)
  #expect(rule.revision == nil && rule.snoozedUntil == nil)
  await #expect(throws: ViewerError.invalidRequest) {
    try await viewer.snoozeAlert(rule, minutes: 60)
  }
  await #expect(throws: ViewerError.invalidRequest) { try await viewer.turnOffAlert(rule) }
}

@Test func alertActionsDoNotRetryALostReply() async throws {
  actor Requests {
    var posts = 0
    func post() { posts += 1 }
  }
  let requests = Requests()
  let viewer = Viewer(server: try Server(origin)) { request in
    if request.httpMethod == "GET" { return try reply(request, inbox("")) }
    await requests.post()
    throw URLError(.networkConnectionLost)
  }
  let rule = try #require(try await viewer.alerts().alerts.first)
  await #expect(throws: ViewerError.writeUnconfirmed) { try await viewer.markAlertSeen(rule) }
  #expect(await requests.posts == 1)
}
