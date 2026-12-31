#if DEBUG
  @testable import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  enum DownloadFixture {
    static let call: OfflineCall = {
      let hit: Hit = try! Viewer.decode(
        Data(
          """
          {"key":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","recording":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
           "kind":"call","title":"Test call","type":"Example audio","t":"2025-01-02T12:00:00Z",
           "seconds":30,"freq_hz":1000000,"checked":"none","encrypted":false,"identities":[],"tags":[]}
          """.utf8))
      return OfflineCall(hit: hit)!
    }()

    static let viewer = Viewer(server: ViewerFixture.server) { request in
      guard let url = request.url, url.path.hasSuffix("/audio") else {
        throw ViewerError.invalidRequest
      }
      // MPEG-1 Layer III silence: 128 kb/s, 44.1 kHz, no padding or metadata.
      var data = Data()
      let frame = Data([0xff, 0xfb, 0x90, 0xc0]) + Data(count: 413)
      for _ in 0..<1150 { data.append(frame) }
      guard
        let response = HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: nil,
          headerFields: [
            "Content-Type": "audio/mpeg", "Content-Length": String(data.count),
            "ETag": "\"fixture\"",
          ])
      else { throw ViewerError.invalidRequest }
      return (data, response)
    }
  }
#endif
