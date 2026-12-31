#if DEBUG
  @testable import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  enum ListPlaybackFixture {
    static var selected: Bool {
      ViewerFixture.selected != nil
        && ProcessInfo.processInfo.arguments.contains("-fixture-list-playback")
    }

    private static let copies = ExampleCopies()
    private static let keys = ["a", "b", "c", "d"].map { String(repeating: $0, count: 32) }
    private static let recording = String(repeating: "0", count: 32)
    private static let titles = ["First call", "Without sound", "Same channel", "Other channel"]
    private static let frequencies = [1_000_000, 1_000_050, 1_000_000, 1_000_100]

    static let viewer = Viewer(server: ViewerFixture.server) { request in
      guard let url = request.url,
        let response = HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
      else { throw ViewerError.invalidRequest }
      let args = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      let json: String
      switch url.path {
      case "/api/v1/search":
        let after = args.first { $0.name == "after" }?.value
        let order = args.first { $0.name == "sort" }?.value ?? "newest"
        let filter = args.first { $0.name == "filter" }?.value ?? "{}"
        let rows = (after == nil ? [0, 1, 2] : [3]).map { index in
          """
          {"key":"\(keys[index])","recording":"\(recording)","title":"\(titles[index])",
           "kind":"call","type":"Example","t":"2025-01-02T12:00:00Z","freq_hz":\(frequencies[index]),
           "checked":"none","encrypted":false,"sound":\(index != 1),"tags":[],"identities":[],
           "transcript":"done","text":"\(titles[index]) example"}
          """
        }
        let offlineList = ProcessInfo.processInfo.arguments.contains("-fixture-offline-list")
        json = """
          {"items":[\(rows.joined(separator: ","))],"marker":"start","filter":\(filter),
           "sort":"\(order)","after":\(after == nil && !offlineList ? #""second""# : "null"),
           "complete":true,"loading":false,"indexing":false,"notes":[]}
          """
      case "/api/v1/search/arrivals": json = #"{"count":0,"state":"exact"}"#
      case "/api/v1/search/count": json = #"{"count":4,"state":"exact"}"#
      case "/api/v1/alerts/count": json = #"{"unread":0}"#
      default:
        guard let index = keys.firstIndex(where: { url.path.contains($0) }) else {
          throw ViewerError.invalidRequest
        }
        let original = index == 1 ? "missing" : "available"
        if url.path.hasSuffix("/audio/cleaned"), request.httpMethod == "POST" {
          await copies.make(keys[index])
        }
        if url.path.hasSuffix("/audio/state") || url.path.hasSuffix("/audio/cleaned") {
          let made = await copies.exists(keys[index])
          json = """
            {"original":{"state":"\(original)"},"cleaned":{"state":"\(made ? "available" : "not_made")"}}
            """
        } else {
          json = """
            {"several":false,"key":"\(keys[index])","recording":"\(recording)","type":"Example",
             "kind":"call","moved":false,"encrypted":false,"texts":[],"identities":[],
             "heard":[{"name":"freq_hz","label":"Frequency","value":\(frequencies[index])}],
             "call":[],"readings":[],"signal":[],"fields":[],"source":[],"corrections":[],
             "position":[],"setup":[],"runs":[],"copies":[],
             "checks":{"payload":[],"corrected":[],"certainty":[],"other":[]},
             "transcripts":[{"state":"done","text":"\(titles[index]) playback"}]}
            """
        }
      }
      return (Data(json.utf8), response)
    }

    private actor ExampleCopies {
      private var made: Set<String> = []
      func make(_ key: String) { made.insert(key) }
      func exists(_ key: String) -> Bool { made.contains(key) }
    }
  }
#endif
