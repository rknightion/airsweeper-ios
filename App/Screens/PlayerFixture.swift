#if DEBUG
  @testable import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  enum PlayerFixture {
    static let queue = Playback(
      ["a", "b", "c"].map {
        ItemRef(key: String(repeating: $0, count: 32), recording: String(repeating: "d", count: 32))
      })

    static let viewer = Viewer(server: ViewerFixture.server) { request in
      guard let url = request.url, let id = queue.items.first(where: { url.path.contains($0.key) }),
        let response = HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
      else { throw ViewerError.invalidRequest }
      let json: String
      if url.path.hasSuffix("/audio/state") {
        json = #"{"original":{"state":"available"},"cleaned":{"state":"available"}}"#
      } else {
        json = """
          {"several":false,"key":"\(id.key)","recording":"\(id.recording)","type":"test",
          "kind":"call","moved":false,"encrypted":false,"texts":[],"identities":[],"heard":[],
          "call":[],"readings":[],"signal":[],"fields":[],"source":[],"corrections":[],
          "position":[],"setup":[],"runs":[],"copies":[],"checks":{"payload":[],"corrected":[],"certainty":[],"other":[]},
          "transcripts":[{"state":"done","segments":[{"start":0,"end":30,"text":"First part"},
          {"start":30,"end":60,"text":"Second part"}]}]}
          """
      }
      return (Data(json.utf8), response)
    }

    /// A minute of silent mono PCM. Never let AVFoundation request a fixture URL.
    static func audio() throws -> URL {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("silent-fixture.wav")
      if !FileManager.default.fileExists(atPath: url.path) {
        let bytes: UInt32 = 60 * 8000 * 2
        var wav = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ value: T) {
          withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
        }
        append(bytes + 36)
        wav.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(8000))
        append(UInt32(16000))
        append(UInt16(2))
        append(UInt16(16))
        wav.append(contentsOf: "data".utf8)
        append(bytes)
        wav.append(Data(count: Int(bytes)))
        try wav.write(to: url, options: .atomic)
      }
      return url
    }
  }
#endif
