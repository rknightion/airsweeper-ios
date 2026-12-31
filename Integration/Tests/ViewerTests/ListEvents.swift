import AirsweeperKit
import Foundation
import Testing

@Test func listEventsConnectAndReconnect() async throws {
  let address = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_TEST_VIEWER"])
  let server = try Server(address)
  let host = try #require(server.url.host)
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  let viewer = Viewer(server: server)
  // Subscribe twice: the second ready is a current baseline, not a replay of the first stream.
  #expect(try await readyBadge(viewer) >= 0)
  #expect(try await readyBadge(viewer) >= 0)
}

private func readyBadge(_ viewer: Viewer) async throws -> Int {
  let (badges, badge) = AsyncStream<Int>.makeStream(bufferingPolicy: .bufferingNewest(1))
  return try await withThrowingTaskGroup(of: Int.self) { group in
    group.addTask {
      try await viewer.events { event in
        if case .ready(let unread) = event { badge.yield(unread) }
      }
      throw ViewerError.unexpectedReply
    }
    group.addTask {
      for await unread in badges { return unread }
      throw ViewerError.unexpectedReply
    }
    group.addTask {
      try await Task.sleep(for: .seconds(10))
      throw ViewerError.timedOut
    }
    defer { group.cancelAll() }
    return try #require(try await group.next())
  }
}
