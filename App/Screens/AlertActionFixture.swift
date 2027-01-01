#if DEBUG
  import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  actor AlertActionFixture {
    static let shared = AlertActionFixture()
    private static let enabled = ProcessInfo.processInfo.arguments.contains("-alert-action-fixture")
    private let id = "aaaaaaaa-0000-4000-8000-000000000001"
    private let marker = "bbbbbbbb-0000-4000-8000-000000000002"
    private var name = "Example arrival"
    private var revision = "initial"
    private var seen = false
    private var snoozed = false

    func reply(to request: URLRequest) throws -> (Data, URLResponse)? {
      guard Self.enabled, let url = request.url else { return nil }
      try Task.checkCancellation()
      var status = 200
      let reply: String
      switch (request.httpMethod, url.path) {
      case ("GET", "/api/v1/alerts"):
        let summary = #"{"marker":"\#(marker)","count":1,"items":[]}"#
        let field = seen ? "seen" : "unread"
        let until = snoozed ? #", "snoozed_until":"2099-01-02T12:00:00Z""# : ""
        reply = """
          {"alerts":[{"id":"\(id)","name":"\(name)","when":"word","word":"sample",
           "revision":"\(revision)","enabled":true,"listed":false,"filter":{},
           "\(field)":\(summary)\(until)}],"loading":false,"writable":true}
          """
      case ("GET", "/api/v1/alerts/count"):
        reply = #"{"unread":\#(seen ? 0 : 1)}"#
      case ("POST", "/api/v1/alerts/\(id)/snooze"):
        let asked = try JSONDecoder().decode([String: Value].self, from: request.httpBody ?? Data())
        if revision == "initial" {
          name = "Updated example arrival"
          revision = "updated"
        }
        if asked["revision"] == .string(revision), let minutes = asked["minutes"],
          minutes == .integer(60) || minutes == .integer(0)
        {
          snoozed = minutes == .integer(60)
          revision = snoozed ? "snoozed" : "resumed"
          reply = "{}"
        } else {
          status = 409
          reply = #"{"error":{"code":"stale_preview","message":"The rule changed","retry":false}}"#
        }
      case ("POST", "/api/v1/alerts/\(id)/seen"):
        let asked = try JSONDecoder().decode([String: Value].self, from: request.httpBody ?? Data())
        guard asked["marker"] == .string(marker), !seen else { throw ViewerError.invalidRequest }
        seen = true
        reply = "{}"
      default: return nil
      }
      guard
        let response = HTTPURLResponse(
          url: url, statusCode: status, httpVersion: nil, headerFields: nil)
      else { throw ViewerError.unexpectedReply }
      return (Data(reply.utf8), response)
    }
  }
#endif
