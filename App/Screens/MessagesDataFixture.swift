#if DEBUG
  import AirsweeperKit
  import Foundation

  /// Scoped to the Messages and data UI tests; other fixture runs keep their original replies.
  enum MessagesDataFixture {
    private static let rec = String(repeating: "a", count: 32)
    private static let messageKey = String(repeating: "b", count: 32)

    static func reply(for url: URL) throws -> String? {
      guard ProcessInfo.processInfo.arguments.contains("-fixture-messages") else { return nil }
      let parameters = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
      func value(_ name: String) -> String? { parameters?.first { $0.name == name }?.value }
      if url.path == "/api/v1/items/\(messageKey)", value("recording") == rec {
        return """
          {"key":"\(messageKey)","recording":"\(rec)","several":false,"type":"Test handset",
           "kind":"frame","moved":false,"encrypted":false,"texts":[],"transcripts":[],
           "identities":[],"heard":[],"call":[],"readings":[],"signal":[],"fields":[],"source":[],
           "corrections":[],"position":[],"setup":[],"runs":[],"copies":[],
           "checks":{"payload":[],"corrected":[],"certainty":[],"other":[]}}
          """
      }
      guard url.path == "/api/v1/messages" else { return nil }
      guard let json = value("filter"),
        let filter = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
        filter["from"] as? String == "2025-01-02T00:00:00.000000Z",
        filter["to"] as? String == "2025-01-03T00:00:00.000000Z",
        let group = filter["message_group"] as? String
      else { throw ViewerError.invalidRequest }
      let rows: [String]
      switch group {
      case "messages":
        if ProcessInfo.processInfo.arguments.contains("-fixture-message-continuation") {
          switch value("after") {
          case nil:
            return """
              {"items":[],"filter":\(json),"marker":"invented","after":"next-slice",
               "complete":false,"loading":false,"indexing":false,"notes":[]}
              """
          case "next-slice":
            rows = [row("b", "Second-page message", #""text_state":"absent""#)]
          default: throw ViewerError.invalidRequest
          }
        } else {
          rows = [row("b", "Test handset", #""text_state":"absent","payload_state":"incomplete""#)]
        }
      case "pages":
        rows = [row("c", "Test address-only page", #""text_state":"absent""#)]
      case "reports":
        let good = row("d", "Test protocol", #""report":"Label: EX""#)
        let failed = row("e", "Test failed report", #""report":"Label: Example""#, check: "failed")
        if filter["checks"] as? [String] == ["passed"], filter["encrypted"] as? Bool == false {
          rows = [good]
        } else {
          rows = [failed, good]
        }
      default: throw ViewerError.invalidRequest
      }
      return """
        {"items":[\(rows.joined(separator: ","))],"filter":\(json),"marker":"invented",
         "complete":true,"loading":false,"indexing":false,"notes":[]}
        """
    }

    private static func row(
      _ digit: String, _ title: String, _ fields: String, check: String = "passed"
    ) -> String {
      """
      {"key":"\(String(repeating: digit, count: 32))","recording":"\(rec)","title":"\(title)",
       "type":"fixture","kind":"frame","t":"2025-01-02T12:00:00Z","freq_hz":1000000,
       "checked":"\(check)","encrypted":false,"identities":[],"tags":[],\(fields)}
      """
    }
  }
#endif
