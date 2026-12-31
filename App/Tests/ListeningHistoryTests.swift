import XCTest

@testable import Airsweeper
@testable import AirsweeperKit

final class ListeningHistoryTests: XCTestCase {
  @MainActor func testMarksSurviveReopeningAndClearOnlyThisViewer() throws {
    let sandbox = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: sandbox) }
    let one = try Server("https://first.invalid")
    let equivalent = try Server("https://FIRST.invalid:443/")
    let two = try Server("https://second.invalid")
    let first = ListeningHistory(server: one, in: sandbox)
    let second = ListeningHistory(server: two, in: sandbox)
    let key = String(repeating: "a", count: 32)
    let heard = ItemRef(key: key, recording: String(repeating: "b", count: 32))
    let otherRecording = ItemRef(key: key, recording: String(repeating: "c", count: 32))
    first.mark(heard)
    XCTAssertEqual(first.heard, [heard])
    XCTAssertTrue(second.heard.isEmpty)
    XCTAssertFalse(first.heard.contains(otherRecording))
    second.mark(otherRecording)
    let file = HeardFile(server: equivalent, in: sandbox)
    let folder = try file.directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
    XCTAssertEqual(folder.isExcludedFromBackup, true)
    XCTAssertFalse(file.url.lastPathComponent.contains("first"))
    let attributes = try FileManager.default.attributesOfItem(atPath: file.url.path)
    XCTAssertEqual(
      attributes[.protectionKey] as? FileProtectionType, .completeUntilFirstUserAuthentication)
    let reopened = ListeningHistory(server: equivalent, in: sandbox)
    XCTAssertEqual(reopened.heard, [heard])
    reopened.clear()
    XCTAssertTrue(ListeningHistory(server: one, in: sandbox).heard.isEmpty)
    XCTAssertEqual(ListeningHistory(server: two, in: sandbox).heard, [otherRecording])
  }

  @MainActor func testConversationHandoffMarksInitialAndContinuedPlayback() async throws {
    let viewer = PlayerFixture.viewer
    let history = ListeningHistory(server: viewer.server, persistent: false)
    let first = PlayerFixture.queue.items[0]
    let later = PlayerFixture.queue.items[1]
    let feed = AsyncThrowingStream<[ItemRef], Error>.makeStream()
    let plan = ConversationPlaybackPlan(initial: Playback([first]), updates: feed.stream)
    let player = CallPlayer()
    defer {
      feed.continuation.finish()
      player.stop()
    }
    player.start(plan, using: viewer, history: history)
    for _ in 0..<250 where !history.heard.contains(first) {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertEqual(history.heard, [first])
    feed.continuation.yield([later])
    for _ in 0..<250 where player.queuedItems.count < 2 {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertEqual(player.queue, [first, later])
    XCTAssertFalse(history.heard.contains(later), "Buffering is not playback")
    player.advance()
    for _ in 0..<250 where !history.heard.contains(later) {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertEqual(history.heard, [first, later])
  }

  @MainActor func testChannelSkipsAreNotSharedBetweenViewersOrSaved() throws {
    let one = try Server("https://first.invalid")
    let two = try Server("https://second.invalid")
    let history = ListeningHistory(server: one, persistent: false)
    history.skip(1_000_000)
    XCTAssertFalse(history.allows(1_000_000))
    XCTAssertTrue(history.allows(1_000_050))
    XCTAssertTrue(ListeningHistory(server: one, persistent: false).allows(1_000_000))
    XCTAssertTrue(ListeningHistory(server: two, persistent: false).allows(1_000_000))
  }
}
