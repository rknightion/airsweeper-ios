#if DEBUG
  @testable import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  enum DownloadFixture {
    static let day = DayReply()

    actor DayReply {
      private var served = false

      func reply(for url: URL) throws -> Data? {
        guard url.path == "/api/v1/day",
          ProcessInfo.processInfo.arguments.contains("-fixture-offline-day")
        else { return nil }
        guard !served else { throw URLError(.notConnectedToInternet) }
        served = true
        let empty = #"{"items":[],"total":0}"#
        return Data(
          """
          {"date":"2025-01-02","calendar":[],"from":"2025-01-02T00:00:00Z","to":"2025-01-03T00:00:00Z",
           "loading":false,"history":0,"state":"ready","page":{"recordings":2,"seconds":3,"incomplete":0,
           "counts":{"call":7,"message":0,"signal":0,"frame":0,"positions":0},"channels":[],
           "first":{"talkgroup":\(empty),"device":\(empty),"protocol":\(empty),"unknown":\(empty)},
           "conversations":[],"devices":[],"pictures":[],"bands":[],"absent":[]}}
          """.utf8)
      }
    }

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
