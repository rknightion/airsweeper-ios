#if DEBUG
  import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  extension ViewerFixture {
    static func guideResponse(for url: URL) throws -> (Data, URLResponse)? {
      guard ProcessInfo.processInfo.arguments.contains("-fixture-guide") else { return nil }
      let key = String(repeating: "a", count: 32)
      let recording = String(repeating: "b", count: 32)
      let reply: String
      let status: Int
      switch url.path {
      case "/api/v1/search":
        reply = """
          {"items":[{"key":"\(key)","recording":"\(recording)","title":"Guide example item",
           "type":"DMR","t":"2025-01-02T12:00:00Z","kind":"frame","freq_hz":1000000,
           "checked":"none","encrypted":false,"identities":[],"tags":[]}],
           "filter":{},"marker":"start","complete":true,"loading":false,"indexing":false,"notes":[]}
          """
        status = 200
      case "/api/v1/items/\(key)" where url.query == "recording=\(recording)":
        reply = """
          {"several":false,"key":"\(key)","recording":"\(recording)","type":"DMR",
           "moved":false,"encrypted":false,"kind":"frame","texts":[],"transcripts":[],
           "identities":[],"heard":[],"call":[],"readings":[],"signal":[],"fields":[],
           "source":[{"label":"Type","name":"type","value":"dmr"}],"corrections":[],
           "position":[],"setup":[],"runs":[],"copies":[],
           "checks":{"payload":[],"corrected":[],"certainty":[],"other":[]}}
          """
        status = 200
      case "/api/v1/catalogue/type:dmr":
        reply = #"{"id":"type:dmr","name":"DMR","description":"Example radio guide.","type":"dmr"}"#
        status = 200
      case let path where path.hasPrefix("/api/v1/catalogue/"):
        reply =
          #"{"error":{"code":"not_found","message":"No guide for that type ID.","retry":false}}"#
        status = 404
      default:
        return nil
      }
      guard
        let response = HTTPURLResponse(
          url: url, statusCode: status, httpVersion: nil, headerFields: nil)
      else { throw ViewerError.invalidRequest }
      return (Data(reply.utf8), response)
    }
  }
#endif
