import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@Test func typedDayUsesLocalZoneOnWire() async throws {
  let search = try SearchOptions().search("on:2025-01-02", scope: .everything)
  let viewer = Viewer(server: try Server(origin)) { request in
    let url = try #require(request.url)
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    let zone = components.queryItems?.first { $0.name == "zone" }?.value
    #expect(zone == TimeZone.current.identifier)
    return try reply(
      request,
      #"{"items":[],"filter":{},"marker":"start","complete":true,"loading":false,"indexing":false,"notes":[]}"#
    )
  }
  _ = try await viewer.search(search)
}

@Test func reliabilityMarkersAreOptional() async throws {
  for marked in [true, false] {
    let viewer = Viewer(server: try Server(origin)) { request in
      let flag = marked ? #""unconfirmed":true,"# : ""
      let fields =
        marked
        ? #""partial_decode":{"reason":"check_failed","corrected":1,"fields":["example"]},"# : ""
      let common = """
        "key":"\(location.key)","recording":"\(location.recording)","type":"example",
        "kind":"frame","encrypted":false,\(flag)"identities":[]
        """
      if request.url?.path == "/api/v1/search" {
        return try reply(
          request,
          """
          {"items":[{\(common),"title":"Reading","t":"2025-01-02T12:00:00Z","freq_hz":1000000,
           "checked":"none","tags":[]}],"filter":{},"marker":"start","complete":true,
           "loading":false,"indexing":false,"notes":[]}
          """)
      }
      return try reply(
        request,
        """
        {\(common),\(fields)"several":false,"moved":false,"texts":[],"transcripts":[],"heard":[],
         "call":[],"readings":[],"signal":[],"fields":[],"source":[],"corrections":[],"position":[],
         "setup":[],"runs":[],"checks":{"payload":[],"corrected":[],"certainty":[],"other":[]},"copies":[]}
        """)
    }
    let hits = try await viewer.search()
    let row = try #require(hits.items.first)
    let detail = try await viewer.item(row.id)
    #expect(row.unconfirmed == (marked ? true : nil))
    #expect(detail.unconfirmed == row.unconfirmed)
    #expect(detail.partialDecode?.reason == (marked ? "check_failed" : nil))
    #expect(detail.partialDecode?.corrected == (marked ? 1 : nil))
    #expect(detail.partialDecode?.fields == (marked ? ["example"] : nil))
  }
}
