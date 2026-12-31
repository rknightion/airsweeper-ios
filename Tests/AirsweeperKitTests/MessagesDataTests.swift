import Foundation
import Testing

@testable import AirsweeperKit

@Suite struct MessagesDataTests {
  @Test func independentStatesAndDisclosure() throws {
    let hidden = try decode(#""text_state":"hidden","text":"Not for display""#)
    #expect(hidden.textStatus == "Withheld" && hidden.text == nil)
    #expect(hidden.payloadStatus == "Not reported")

    let incomplete = try decode(#""text_state":"absent","payload_state":"incomplete""#)
    #expect(incomplete.textStatus == "Not available" && incomplete.text == nil)
    #expect(
      incomplete.payloadStatus == "Incomplete" && incomplete.checkStatus == "Header check passed")

    let encrypted = try decode(
      #""payload_state":"encrypted","text_state":"available","text":"Not for display","report":"Private report""#
    )
    #expect(encrypted.encrypted && encrypted.textStatus == "Withheld")
    #expect(encrypted.payloadStatus == "Encrypted")
    #expect(encrypted.text == nil && encrypted.summary == nil && encrypted.identities.isEmpty)

    let older = try decode(#""report":"Label: EX","text":"Invented text""#)
    #expect(older.summary == "Label: EX" && older.text == "Invented text")
    #expect(older.textStatus == "Available" && older.payloadStatus == "Not reported")
  }

  @Test func boundedPagesAndCheckedClear() async throws {
    let viewer = Viewer(server: try Server(origin)) { request in
      let url = try #require(request.url)
      #expect(url.path == "/api/v1/messages")
      let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
      let json = try #require(items.first { $0.name == "filter" }?.value)
      let object = try #require(
        JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
      #expect(object["checks"] as? [String] == ["passed"])
      #expect(object["encrypted"] as? Bool == false)
      #expect(object["message_group"] as? String == "reports")
      #expect(object["from"] as? String == "2025-01-01T00:00:00.000000Z")
      #expect(object["to"] as? String == "2025-01-02T00:00:00.000000Z")
      let after = items.first { $0.name == "after" }?.value
      let row = Self.wire(#""report":"Label: EX""#)
      if let after {
        #expect(after == "only+for/api")
      }
      let token = after == nil ? #""only+for/api""# : "null"
      let rows = after == nil ? "" : "\(row),\(row)"
      return try reply(
        request,
        """
        {"items":[\(rows)],"filter":\(json),"after":\(token),"marker":"invented",
         "complete":\(after != nil),"loading":false,"indexing":false,"notes":[]}
        """)
    }
    let list = MessagesList(
      .reports, from: Date(timeIntervalSince1970: 1_735_689_600),
      to: Date(timeIntervalSince1970: 1_735_776_000), checkedAndClear: true)
    let first = try await list.next(using: viewer)
    #expect(first.rows.isEmpty && first.page?.after == "only+for/api")
    let second = try await first.next(using: viewer)
    #expect(second.rows.count == 1 && second.rows.first?.summary == "Label: EX")
    #expect(second.page?.after == nil)
  }

  private func decode(_ optional: String) throws -> MessageRow {
    try Viewer.decode(Data(Self.wire(optional).utf8))
  }

  private static func wire(_ optional: String) -> String {
    """
    {"key":"\(location.key)","recording":"\(location.recording)","title":"Test handset","type":"fixture",
     "kind":"frame","t":"2025-01-01T12:00:00Z","freq_hz":1000000,"checked":"passed",
     "encrypted":false,"identities":[{"value":"Example"}],"tags":[],\(optional)}
    """
  }
}
