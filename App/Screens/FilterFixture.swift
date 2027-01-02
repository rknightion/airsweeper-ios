#if DEBUG
  import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  enum FilterFixture {
    static func response(to url: URL) async -> (Data, URLResponse)? {
      guard ProcessInfo.processInfo.arguments.contains("-fixture-filters"),
        let fixture = await payload(url),
        let response = HTTPURLResponse(
          url: url, statusCode: fixture.status, httpVersion: nil, headerFields: nil)
      else { return nil }
      return (Data(fixture.body.utf8), response)
    }

    private static func payload(_ url: URL) async -> (status: Int, body: String)? {
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      switch url.path {
      case "/api/v1/search/choices":
        return (
          200,
          #"{"types":[{"type":"example","title":"Example digital"},{"type":"demo","title":"Demo tone"}],"receivers":[{"receiver":"Example receiver"},{"receiver":"Spare receiver"}]}"#
        )
      case "/api/v1/calls/choices":
        if query.contains(URLQueryItem(name: "radio", value: "Remote")) {
          return (
            200,
            #"{"loading":false,"radios":[{"id":"dmr-radio::EX-3","value":"EX-3","scheme":"dmr-radio","name":"Remote example","calls":2}]}"#
          )
        }
        return (
          200,
          """
          {"loading":false,"types":[{"type":"example","title":"Example digital","calls":2}],
           "talkgroups":[{"id":"dmr-group::EX-1","value":"EX-1","scheme":"dmr-group","name":"Example group","calls":2}],
           "radios":[{"id":"dmr-radio::EX-2","value":"EX-2","scheme":"dmr-radio","name":null,"calls":2}]}
          """
        )
      case "/api/v1/edits/tags":
        return (
          200,
          #"{"tags":[{"id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","name":"Example tag","items":2}],"writable":false}"#
        )
      case "/api/v1/day":
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-fixture-day-pending") {
          // Return the invented reply only after cancellation, like a slow transport.
          let pending = AsyncStream<Void> { _ in }
          for await _ in pending {}
        }
        if arguments.contains("-fixture-day-retry"), await DayRetry.shared.failFirst() {
          return (
            503,
            #"{"error":{"code":"busy","message":"Example viewer is busy","retry":true}}"#
          )
        }
        return (
          200,
          #"{"date":"2025-01-02","calendar":["2025-01-02"],"from":"2025-01-02T00:00:00Z","to":"2025-01-03T00:00:00Z","loading":true,"history":0,"state":"pending"}"#
        )
      case "/api/v1/search":
        guard query.contains(URLQueryItem(name: "q", value: "suggest time")) else { return nil }
        let filter = query.first { $0.name == "filter" }?.value ?? ""
        if filter.contains("2025-01-02T00:00:00.000000Z")
          && filter.contains("2025-01-03T00:00:00.000000Z")
        {
          let rawOrder = query.first { $0.name == "sort" }?.value ?? ""
          let order = ResultOrder(rawValue: rawOrder) ?? .newest
          return (
            200,
            """
            {"items":[{"key":"suggestion","recording":"example","title":"Suggested day match",
             "type":"example","t":"2025-01-02T12:00:00Z","kind":"call","freq_hz":1000000,
             "checked":"none","encrypted":false,"identities":[],"tags":[]}],"filter":\(filter),
             "sort":"\(order.rawValue)","marker":"suggestion","complete":true,"loading":false,
             "indexing":false,"notes":[]}
            """
          )
        }
        return (
          400,
          """
          {"error":{"code":"need_time","message":"Choose a recording day first.","retry":false,
           "suggest":{"from":"2025-01-02T00:00:00Z","to":"2025-01-03T00:00:00Z"}}}
          """
        )
      default: return nil
      }
    }

    private actor DayRetry {
      static let shared = DayRetry()
      private var failed = false

      func failFirst() -> Bool {
        defer { failed = true }
        return !failed
      }
    }
  }
#endif
