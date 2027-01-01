import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

struct MediaTests {
  @Test func pictureUsesValidatedRecordingAndItemOnViewerTransport() async throws {
    let png = try #require(
      Data(
        base64Encoded:
          "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg=="
      ))
    let server = try Server(origin)
    let viewer = Viewer(server: server) { request in
      let url = try #require(request.url)
      #expect(url.host == server.url.host)
      #expect(url.path == "/api/v1/pictures/\(location.recording)/\(location.key)/image")
      #expect(request.value(forHTTPHeaderField: "Accept") == "image/png")
      let (_, response) = try reply(request, "", headers: ["Content-Type": "image/png"])
      return (png, response)
    }
    #expect(try await viewer.picture(location) == png)
    for invalid in [
      ItemRef(key: String(location.key.prefix(32)), recording: location.recording),
      ItemRef(key: location.key, recording: "../other"),
    ] {
      await #expect(throws: ViewerError.invalidRequest) { try await viewer.picture(invalid) }
    }

    let oversized = Viewer(server: server) { request in
      let (_, response) = try reply(request, "", headers: ["Content-Type": "image/png"])
      var bad = png
      bad[16] = 1  // Make the width larger than the viewer's maximum.
      return (bad, response)
    }
    await #expect(throws: ViewerError.unexpectedReply) { try await oversized.picture(location) }
  }

  @Test func missingPicturesAndNonImageReplies() async throws {
    let server = try Server(origin)
    let older = Viewer(server: server) { try reply($0, "Not found", status: 404) }
    #expect(try await older.picture(location) == nil)
    let missing = Viewer(server: server) {
      try reply(
        $0, #"{"error":{"code":"no_picture","message":"No picture","retry":false}}"#, status: 404)
    }
    #expect(try await missing.picture(location) == nil)
    let wrongType = Viewer(server: server) {
      try reply($0, "<html>", headers: ["Content-Type": "text/html"])
    }
    await #expect(throws: ViewerError.unexpectedReply) { try await wrongType.picture(location) }
    let failed = Viewer(server: server) { try reply($0, "", status: 503) }
    await #expect(throws: ViewerError.http(503, nil)) { try await failed.picture(location) }
  }

  @Test func positionsKeepSearchFiltersAndUseTheirOwnCursor() async throws {
    let viewer = Viewer(server: try Server(origin)) { request in
      let url = try #require(request.url)
      let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
      #expect(components.path == "/api/v1/positions")
      let query = Dictionary(
        uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
      #expect(query["q"] == "test+sample")
      #expect(query["filter"] == #"{"types":["example"]}"#)
      #expect(query["limit"] == "2")
      #expect(query["mode"] == "fuzzy")
      let first = query["after"] == nil
      if !first { #expect(query["after"] == "example+/%&=") }
      let points =
        first
        ? "[]"
        : """
        [{"key":"\(location.key)","recording":"\(location.recording)","report":"Position report",
          "t":"2025-01-02T12:00:00Z","latitude":0,"longitude":-0.5}]
        """
      let after = first ? #""example+/%&=""# : "null"
      return try reply(
        request, #"{"points":\#(points),"after":\#(after),"loading":false,"indexing":false}"#)
    }
    var filter = Filter()
    filter.types = ["example"]
    let query = Search("test+sample", filter: filter, limit: 2, mode: .fuzzy)
    let first = try await viewer.positions(query)
    #expect(first.points.isEmpty)
    let cursor = try #require(first.after)
    let second = try await viewer.positions(query, after: cursor)
    let match = try #require(second.points.first)
    #expect(match.id == location)
    #expect(match.coordinate == ReportCoordinate(latitude: 0, longitude: -0.5))
    #expect(second.after == nil)
  }

  @Test func itemPositionUsesOnlyVisibleAndValidParts() throws {
    let lat = #"{"label":"Latitude","name":"latitude","value":0}"#
    let lon = #"{"label":"Longitude","name":"longitude","value":-0.5}"#
    let hidden = #"{"label":"Latitude","name":"latitude","value":0,"hidden":"withheld"}"#
    let invalid = #"{"label":"Latitude","name":"latitude","value":91}"#
    let string = #"{"label":"Latitude","name":"latitude","value":"0"}"#
    func item(_ parts: [String], encrypted: Bool = false) throws -> Item {
      try Viewer.decode(
        Data(
          """
          {"key":"\(location.key)","recording":"\(location.recording)","type":"Example","kind":"frame",
           "moved":false,"encrypted":\(encrypted),"texts":[],"transcripts":[],"identities":[],
           "heard":[],"call":[],"readings":[],"signal":[],"fields":[\(lat),\(lon)],"source":[],
           "corrections":[],"position":[\(parts.joined(separator: ","))],"setup":[],"runs":[],
           "checks":{"payload":[],"corrected":[],"certainty":[],"other":[]},"copies":[]}
          """.utf8))
    }
    #expect(
      try item([lat, lon]).reportCoordinate == ReportCoordinate(latitude: 0, longitude: -0.5))
    #expect(try item([lat, lon], encrypted: true).reportCoordinate == nil)
    for missing in [[], [lat], [hidden, lon], [invalid, lon], [string, lon], [lat, lat, lon]] {
      #expect(try item(missing).reportCoordinate == nil)
    }
  }
}
