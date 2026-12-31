#if DEBUG
  import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  /// Opt-in, invented replies. Counters belong to a single UI fixture app process.
  actor ListLifecycleFixture {
    static let scenario = ProcessInfo.processInfo.arguments.first {
      $0.hasPrefix("-list-fixture-")
    }.map { String($0.dropFirst("-list-fixture-".count)) }
    static let shared = ListLifecycleFixture()

    private var firstPages = 0
    private var continuations = 0
    private var arrivals = 0
    private var awayBaseline: Int?
    private var inboxReads = 0
    private var leftInbox = false

    func events(_ receive: @Sendable (ViewerEvent) async -> Void) async throws {
      guard Self.scenario == "visibility" else { throw ViewerError.http(404, nil) }
      await receive(.ready(unread: 0))
      while !Task.isCancelled {
        try await Task.sleep(for: .seconds(1))
        if awayBaseline != nil { await receive(.arrival) }
      }
    }

    func reply(to url: URL) async throws -> (Data, URLResponse)? {
      guard let scenario = Self.scenario else { return nil }
      try Task.checkCancellation()
      let after = URLComponents(url: url, resolvingAgainstBaseURL: false)?
        .queryItems?.first { $0.name == "after" }?.value
      let reply: String
      var status = 200
      switch url.path {
      case "/api/v1/search" where scenario == "screens":
        // Keep the call compact at maximum Dynamic Type, but let the normal fixture
        // validate the order and supply the filter, sort and snapshot marker.
        let data = Data(try ViewerFixture.orderReply(url).utf8)
        guard var page = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          let items = page["items"] as? [[String: Any]], items.count == 1,
          var call = items.first, call["kind"] as? String == "call"
        else { throw ViewerError.unexpectedReply }
        call["identities"] = []
        call["text"] = "Hi"
        page["items"] = [call]
        reply = String(decoding: try JSONSerialization.data(withJSONObject: page), as: UTF8.self)
      case "/api/v1/search" where scenario == "position":
        if after == nil {
          firstPages += 1
          reply = resultPage(
            (1...12).map { hit("Example row \($0)", key: key($0), kind: "signal") },
            after: "position-next")
        } else {
          reply = resultPage(
            (13...23).map {
              hit(
                firstPages > 1 ? "Updated row \($0)" : "Example row \($0)", key: key($0),
                kind: "signal")
            }, after: nil)
        }
      case let path where scenario == "position" && path.hasPrefix("/api/v1/items/"):
        reply = """
          {"several":false,"key":"\(url.lastPathComponent)","recording":"\(Self.recording)",
           "type":"Example detail",
           "moved":false,"encrypted":false,"kind":"signal","texts":[],"transcripts":[],
           "identities":[],"heard":[],"call":[],"readings":[],"signal":[],"fields":[],"source":[],
           "corrections":[],"position":[],"setup":[],"runs":[],"copies":[],
           "checks":{"payload":[],"corrected":[],"certainty":[],"other":[]}}
          """
      case "/api/v1/search" where ["continue", "stop", "expiry"].contains(scenario):
        if after == nil {
          firstPages += 1
          if scenario == "expiry" {
            reply = firstPages == 1 ? page("Older example", after: "first") : page("Fresh example")
          } else {
            reply = page(after: "first")
          }
        } else {
          continuations += 1
          if scenario == "expiry" {
            status = 410
            reply = #"{"error":{"code":"list_expired","message":"This list expired","retry":true}}"#
          } else if scenario == "continue" && after == "first" {
            reply = page(after: "second")
          } else {
            if scenario == "stop" && continuations == 1 {
              try await Task.sleep(for: .seconds(30))
            }
            reply = page("Test call")
          }
        }
      case "/api/v1/search/count":
        if scenario == "screens" {
          if after != nil {
            // Keep the provisional total visible until the screen cancels its count task.
            let pending = AsyncStream<Void> { _ in }
            for await _ in pending {}
            throw CancellationError()
          }
          reply = #"{"count":1,"state":"working","after":"count-next"}"#
        } else if scenario == "position" {
          reply = #"{"count":23,"state":"exact"}"#
        } else {
          reply = #"{"count":2,"state":"exact"}"#
        }
      case "/api/v1/search/arrivals" where scenario == "retry" || scenario == "visibility":
        arrivals += 1
        status = scenario == "retry" && arrivals == 1 ? 503 : 200
        reply = #"{"count":1,"state":"exact"}"#
      case "/api/v1/day" where scenario == "alerts-revisit":
        leftInbox = true
        return nil  // Keep the normal Day response.
      case "/api/v1/alerts/count" where scenario == "alerts-revisit":
        reply = leftInbox ? #"{"unread":1}"# : #"{"unread":0}"#
      case "/api/v1/alerts" where scenario == "alerts-revisit":
        inboxReads += 1
        // A duplicate first read consumes the tab-return reply and fails the UI test.
        switch inboxReads {
        case 1: return nil  // Keep the normal empty inbox.
        case 2 where leftInbox: reply = alert("New rule after tab return")
        case 3 where leftInbox: reply = alert("New rule after foreground")
        default: reply = alert("Unexpected inbox read")
        }
      case "/api/v1/day" where scenario == "visibility":
        let state: String
        if let awayBaseline {
          state = arrivals == awayBaseline ? "empty" : "pending"
        } else {
          awayBaseline = arrivals
          state = "pending"
        }
        reply = """
          {"date":"2025-01-02","calendar":[],"from":"2025-01-02T00:00:00Z",
           "to":"2025-01-03T00:00:00Z","loading":false,"history":0,"state":"\(state)"}
          """
      default:
        return nil
      }
      guard
        let response = HTTPURLResponse(
          url: url, statusCode: status, httpVersion: nil, headerFields: nil)
      else { return nil }
      return (Data(reply.utf8), response)
    }

    private func alert(_ name: String) -> String {
      """
      {"alerts":[{"id":"11111111-1111-4111-8111-111111111111","name":"\(name)","when":"match",
       "listed":true,"enabled":true,"filter":{},"unread":{
       "marker":"22222222-2222-4222-8222-222222222222","count":1,"items":[]}}],
       "loading":false,"writable":false}
      """
    }

    private static let recording = String(repeating: "1", count: 32)

    private func key(_ number: Int) -> String { String(format: "%032x", number) }

    private func hit(_ title: String, key: String, kind: String) -> String {
      """
      {"key":"\(key)","recording":"\(Self.recording)","title":"\(title)","type":"example",
       "t":"2025-01-02T12:00:00Z","kind":"\(kind)","freq_hz":1000000,"checked":"none",
       "encrypted":false,"identities":[],"tags":[]}
      """
    }

    private func page(_ title: String? = nil, after: String? = nil) -> String {
      resultPage(title.map { [hit($0, key: key(1), kind: "call")] } ?? [], after: after)
    }

    private func resultPage(_ items: [String], after: String?) -> String {
      let cursor = after.map { "\"\($0)\"" } ?? "null"
      return """
        {"items":[\(items.joined(separator: ","))],"filter":{},"marker":"start","after":\(cursor),
         "complete":\(after == nil),"loading":false,"indexing":false,"notes":[]}
        """
    }
  }
#endif
