#if DEBUG
  @testable import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  extension ViewerFixture {
    static let decodeViewer = Viewer(server: server) { request in
      guard let url = request.url else { throw ViewerError.invalidRequest }
      let key = String(repeating: "a", count: 32)
      let recording = String(repeating: "b", count: 32)
      let body: String
      switch url.path {
      case "/api/v1/search":
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        let order = items?.first { $0.name == "sort" }?.value ?? "newest"
        guard let sort = ResultOrder(rawValue: order) else { throw ViewerError.invalidRequest }
        body = """
          {"items":[{"key":"\(key)","recording":"\(recording)","title":"Test reading","type":"example",
           "t":"2025-01-02T12:00:00Z","kind":"frame","freq_hz":1000000,"checked":"none",
           "unconfirmed":true,"encrypted":false,"identities":[],"tags":[]}],"filter":{},
           "sort":"\(sort.rawValue)","marker":"start",
           "complete":true,"loading":false,"indexing":false,"notes":[]}
          """
      case "/api/v1/items/\(key)":
        body = """
          {"key":"\(key)","recording":"\(recording)","type":"Example","kind":"frame",
           "several":false,"moved":false,"encrypted":false,"unconfirmed":true,
           "partial_decode":{"reason":"check_failed","corrected":1,"fields":["example"]},
           "texts":[],"transcripts":[],"identities":[],"heard":[],"call":[],"readings":[],
           "signal":[],"fields":[],"source":[],"corrections":[],"position":[],"setup":[],
           "runs":[],"checks":{"payload":[],"corrected":[],"certainty":[],"other":[]},"copies":[]}
          """
      default: return try await viewer.send(request)
      }
      guard
        let response = HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
      else { throw ViewerError.invalidRequest }
      return (Data(body.utf8), response)
    }
  }
#endif
