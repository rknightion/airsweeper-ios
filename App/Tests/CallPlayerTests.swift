import AVFoundation
import XCTest

@testable import Airsweeper
@testable import AirsweeperKit

final class CallPlayerTests: XCTestCase {
  @MainActor func testStreamFailureConsumesOnlyOnePreparedCall() async throws {
    let player = CallPlayer()
    defer { player.stop() }
    player.start(PlayerFixture.queue, using: PlayerFixture.viewer)
    for _ in 0..<250 where player.queuedItems.count < 2 {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertEqual(player.queuedItems.count, 2)
    let first = try XCTUnwrap(player.queuedItems.first)
    let second = try XCTUnwrap(player.queuedItems.last)
    player.toggle()
    XCTAssertTrue(player.paused)
    for _ in 0..<2 {
      NotificationCenter.default.post(
        name: AVPlayerItem.failedToPlayToEndTimeNotification, object: first)
    }
    for _ in 0..<250 where player.index == 0 { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertTrue(player.queuedItems.first === second)
    XCTAssertEqual(player.current, PlayerFixture.queue.items[1])
    XCTAssertTrue(player.paused)
    XCTAssertNil(player.error)
  }

  @MainActor func testGrowingQueueWaitsAcrossFailureAndDoesNotDrainFeed() async throws {
    let player = CallPlayer()
    defer { player.stop() }
    let calls = PlayerFixture.queue.items
    let feed = AsyncThrowingStream<[ItemRef], Error>.makeStream()
    player.start(Playback([calls[0]]), using: PlayerFixture.viewer, updates: feed.stream)
    for _ in 0..<250 where !player.hasItem { try await Task.sleep(for: .milliseconds(20)) }
    let first = try XCTUnwrap(player.queuedItems.first)
    player.toggle()
    feed.continuation.yield([calls[1]])
    feed.continuation.yield([calls[2]])
    for _ in 0..<250 where player.queuedItems.count < 2 {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertTrue(player.queuedItems.first === first)
    XCTAssertEqual(player.queue, Array(calls.prefix(2)))
    player.advance()
    for _ in 0..<250 where player.queuedItems.count < 2 {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertEqual(player.queue, calls)
    player.advance()
    let last = try XCTUnwrap(player.queuedItems.first)
    NotificationCenter.default.post(
      name: AVPlayerItem.failedToPlayToEndTimeNotification, object: last)
    for _ in 0..<250 where player.hasItem { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertTrue(player.preparing)
    XCTAssertNil(player.error)
    feed.continuation.yield([calls[0]])
    feed.continuation.finish()
    for _ in 0..<250 where player.preparing { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertEqual(player.index, 3)
    XCTAssertEqual(player.current, calls[0])
    XCTAssertTrue(player.paused)
    XCTAssertNil(player.error)
  }

  @MainActor func testStopAndReplacementCancelTail() async throws {
    let player = CallPlayer()
    defer { player.stop() }
    let calls = PlayerFixture.queue.items
    for replace in [true, false] {
      let feed = AsyncThrowingStream<[ItemRef], Error>.makeStream()
      let events = Requests()
      feed.continuation.onTermination = { reason in
        if case .cancelled = reason { Task { await events.append("cancelled") } }
      }
      player.start(Playback([calls[0]]), using: PlayerFixture.viewer, updates: feed.stream)
      for _ in 0..<250 where !player.hasItem { try await Task.sleep(for: .milliseconds(20)) }
      XCTAssertTrue(player.hasItem)
      if replace {
        player.start(Playback([calls[1]]), using: PlayerFixture.viewer)
      } else {
        player.stop()
      }
      for _ in 0..<250 {
        if await !events.paths.isEmpty { break }
        try await Task.sleep(for: .milliseconds(20))
      }
      let log = await events.paths
      XCTAssertEqual(log, ["cancelled"])
      XCTAssertEqual(player.queue, replace ? [calls[1]] : [])
    }
  }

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
