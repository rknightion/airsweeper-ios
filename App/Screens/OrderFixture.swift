#if DEBUG
  import AirsweeperKit
  import Foundation

  extension ViewerFixture {
    static func orderReply(_ url: URL) throws -> String {
      let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
      let order = items?.first { $0.name == "sort" }?.value ?? "newest"
      guard ResultOrder(rawValue: order) != nil else { throw ViewerError.invalidRequest }
      let filter = items?.first { $0.name == "filter" }?.value ?? "{}"
      let speech = filter.contains("transcript")
      let row: String
      if url.path == "/api/v1/calls/conversations" {
        row = """
          "start":"2025-01-02T12:00:00Z","calls":4,"matching":2,"some_encrypted":false,
          "matching_seconds":4.25,"sound":true,"speakers":[{"value":"Example A"},{"value":"Example B"}],
          "members":[],"more_speakers":0,"transcribed":2,"first_words":"Example conversation"
          """
      } else if ListLifecycleFixture.scenario == "screens" {
        // Keep the single call compact at maximum Dynamic Type. The order tests' speaker
        // and transcript examples need not expand the list during a count snapshot.
        row = """
          "t":"2025-01-02T12:00:00Z","kind":"call","checked":"none",
          "identities":[],"transcript":"done","text":"Hi"
          """
      } else {
        row = """
          "t":"2025-01-02T12:00:00Z","kind":"call","checked":"none",
          "identities":[{"value":"Example speaker"}],"transcript":"done",
          "text":"\(speech ? "Speech example" : "Example words")"
          """
      }
      // Older viewers return their default order without echoing a requested sort.
      let sort =
        ProcessInfo.processInfo.arguments.contains("-fixture-legacy-order")
        ? "" : "\"sort\":\"\(order)\","
      return """
        {"items":[{"key":"sample","recording":"example","title":"Test call","type":"example",
        "freq_hz":1000000,"encrypted":false,"tags":[],"seconds":12.5,\(row)}],
        "filter":\(filter),\(sort)"marker":"start","complete":true,
        "loading":false,"indexing":false,"notes":[]}
        """
    }
  }
#endif
