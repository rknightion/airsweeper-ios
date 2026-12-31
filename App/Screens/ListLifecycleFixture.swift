#if DEBUG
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

    func reply(to url: URL) async throws -> (Data, URLResponse)? {
      guard let scenario = Self.scenario else { return nil }
      let after = URLComponents(url: url, resolvingAgainstBaseURL: false)?
        .queryItems?.first { $0.name == "after" }?.value
      let reply: String
      var status = 200
      switch url.path {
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
          if after != nil { try await Task.sleep(for: .seconds(30)) }
          reply = #"{"count":1,"state":"working","after":"count-next"}"#
        } else {
          reply = #"{"count":2,"state":"exact"}"#
        }
      case "/api/v1/search/arrivals" where scenario == "retry":
        arrivals += 1
        status = arrivals == 1 ? 503 : 200
        reply = #"{"count":1,"state":"exact"}"#
      default:
        return nil
      }
      guard
        let response = HTTPURLResponse(
          url: url, statusCode: status, httpVersion: nil, headerFields: nil)
      else { return nil }
      return (Data(reply.utf8), response)
    }

    private func page(_ title: String? = nil, after: String? = nil) -> String {
      let items =
        title.map {
          """
          {"key":"example-call","recording":"fixture-recording","title":"\($0)","type":"example",
           "t":"2025-01-02T12:00:00Z","kind":"call","freq_hz":1000000,"checked":"none",
           "encrypted":false,"identities":[],"tags":[]}
          """
        } ?? ""
      let cursor = after.map { "\"\($0)\"" } ?? "null"
      return """
        {"items":[\(items)],"filter":{},"marker":"start","after":\(cursor),
         "complete":\(after == nil),"loading":false,"indexing":false,"notes":[]}
        """
    }
  }
#endif
