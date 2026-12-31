import AVFoundation
import XCTest

@testable import Airsweeper
@testable import AirsweeperKit

final class ProtectedPlaybackTests: XCTestCase {
  @MainActor func testQueueCancelsProtectedDownloadWhenReplaced() async throws {
    let token = UUID().uuidString
    let download = Download()
    let viewer = Viewer(server: ViewerFixture.server, token: token) { request in
      let url = try XCTUnwrap(request.url)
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
    let calls = PlayerFixture.queue.items
    player.start(Playback([calls[0]]), using: viewer)
    for _ in 0..<250 {
      if await download.began { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    let started = await download.began
    XCTAssertTrue(started, "Requested protected audio")
    player.start(Playback([calls[1]]), using: PlayerFixture.viewer)
    for _ in 0..<250 {
      if await download.cancelled, !player.preparing { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    let cancelled = await download.cancelled
    XCTAssertTrue(cancelled)
    XCTAssertEqual(player.current, calls[1])
    XCTAssertNil(player.error)
  }
}

private actor Download {
  private(set) var began = false
  private(set) var cancelled = false
  func begin() { began = true }
  func cancel() { cancelled = true }
}
