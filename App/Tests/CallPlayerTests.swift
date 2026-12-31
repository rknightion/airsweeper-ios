import XCTest

@testable import Airsweeper
@testable import AirsweeperKit

final class CallPlayerTests: XCTestCase {
  @MainActor func testStateFailureContinuesQueue() async throws {
    let first = ItemRef(
      key: String(repeating: "a", count: 32), recording: String(repeating: "b", count: 32))
    let second = ItemRef(key: String(repeating: "c", count: 32), recording: first.recording)
    let requests = Requests()
    let viewer = Viewer(server: ViewerFixture.server) { request in
      let url = try XCTUnwrap(request.url)
      await requests.append(url.path)
      throw ViewerError.http(404, nil)
    }
    let player = CallPlayer()
    player.start(Playback([first, second]), using: viewer)
    defer { player.stop() }
    for _ in 0..<100 where player.preparing { try await Task.sleep(for: .milliseconds(20)) }
    let paths = await requests.paths
    XCTAssertEqual(
      paths, try [first, second].map { try $0.path("/audio/state") }, "Skipped no failed call")
    XCTAssertNotNil(player.error)
    XCTAssertFalse(player.hasItem)
  }
}

private actor Requests {
  private(set) var paths: [String] = []
  func append(_ path: String) { paths.append(path) }
}
