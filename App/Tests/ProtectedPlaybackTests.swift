import AVFoundation
import XCTest

@testable import Airsweeper
@testable import AirsweeperKit

final class ProtectedPlaybackTests: XCTestCase {
  @MainActor func testSourceKeepsMediaPrivateAndAcceptsLocalFilesOnly() async throws {
    let list = Playback(PlayerFixture.queue.items, copy: .cleaned)
    let first = try await list.next(from: 0, using: PlayerFixture.viewer)
    let track = try XCTUnwrap(first)
    let token = UUID().uuidString
    let viewer = Viewer(server: ViewerFixture.server, token: token) { request in
      let url = try XCTUnwrap(request.url)
      let authorised = request.value(forHTTPHeaderField: "Authorization") == "Bearer " + token
      XCTAssertTrue(authorised)
      XCTAssertTrue(url.query?.contains("copy=cleaned") == true)
      let headers = ["Content-Type": "audio/mpeg", "Content-Length": "3", "ETag": "sample"]
      let response = try XCTUnwrap(
        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers))
      return (Data("mp3".utf8), response)
    }
    let protected = try await PlaybackSource(track, viewer: viewer)
    let asset = try XCTUnwrap(protected.item.asset as? AVURLAsset)
    XCTAssertEqual(asset.url.scheme, "airsweeper-audio")
    XCTAssertEqual(asset.url.host, "local")
    XCTAssertNil(asset.url.query)
    withExtendedLifetime(protected) { XCTAssertNotNil(asset.resourceLoader.delegate) }
    let localURL = try PlayerFixture.audio()
    let local = try await PlaybackSource(track, viewer: viewer, localURL: localURL)
    XCTAssertEqual((local.item.asset as? AVURLAsset)?.url, localURL)
    do {
      _ = try await PlaybackSource(track, viewer: viewer, localURL: track.url)
      XCTFail("Rejected non-file overrides must not reach AVFoundation")
    } catch ViewerError.invalidRequest {}
  }

  @MainActor func testQueueCancelsProtectedDownloadWhenReplaced() async throws {
    let token = UUID().uuidString
    let download = Download()
    let calls = PlayerFixture.queue.items
    let viewer = Viewer(server: ViewerFixture.server, token: token) { request in
      let url = try XCTUnwrap(request.url)
      XCTAssertTrue(url.path.contains(calls[1].key), "Muted calls must not be requested")
      let authorised = request.value(forHTTPHeaderField: "Authorization") == "Bearer " + token
      XCTAssertTrue(authorised)
      if url.path.hasSuffix("/audio/state") {
        let body = #"{"original":{"state":"missing"},"cleaned":{"state":"available"}}"#
        let response = try XCTUnwrap(
          HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        return (Data(body.utf8), response)
      }
      guard url.path.hasSuffix("/audio") else { throw ViewerError.invalidRequest }
      XCTAssertTrue(url.query?.contains("copy=cleaned") == true)
      await download.begin()
      do { try await Task.sleep(for: .seconds(20)) } catch is CancellationError {
        await download.cancel()
        throw CancellationError()
      }
      throw ViewerError.timedOut
    }
    let player = CallPlayer()
    defer { player.stop() }
    let history = ListeningHistory(server: viewer.server, persistent: false)
    history.skip(1_000_000)
    player.start(
      Playback(Array(calls.prefix(2))), using: viewer, history: history,
      channel: { $0 == calls[0] ? 1_000_000 : 1_000_050 })
    for _ in 0..<250 {
      if await download.began { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    let started = await download.began
    XCTAssertTrue(started, "Requested protected audio")
    player.start(Playback([calls[2]]), using: PlayerFixture.viewer)
    for _ in 0..<250 {
      if await download.cancelled, !player.preparing { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    let cancelled = await download.cancelled
    XCTAssertTrue(cancelled)
    XCTAssertEqual(player.current, calls[2])
    XCTAssertTrue(history.heard.isEmpty, "Waiting for a protected download is not listening")
    XCTAssertNil(player.error)
  }
}

private actor Download {
  private(set) var began = false
  private(set) var cancelled = false
  func begin() { began = true }
  func cancel() { cancelled = true }
}
