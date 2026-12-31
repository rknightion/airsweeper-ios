import AirsweeperKit
import Observation

/// One stream per library, regardless of how many lists are mounted.
@MainActor @Observable final class ViewerNotices {
  typealias Connect =
    @Sendable (@escaping @Sendable (ViewerEvent) async -> Void) async throws -> Void
  private(set) var connected = false
  private(set) var revision = 0
  private var session = 0

  func listen(
    connect: Connect, poll: @Sendable () async throws -> Int,
    wait: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
    badge: @escaping @MainActor @Sendable (Int) -> Void
  ) async {
    session += 1
    let current = session
    connected = false
    var delay = 2
    defer { if session == current { connected = false } }
    while session == current && !Task.isCancelled {
      do {
        try await connect { event in
          await self.receive(event, session: current, badge: badge)
        }
      } catch {
        // During a gap, older viewers and temporarily unavailable streams use the same read.
      }
      guard session == current && !Task.isCancelled else { return }
      if connected { delay = 2 }
      connected = false
      if let unread = try? await poll(), session == current && !Task.isCancelled { badge(unread) }
      do { try await wait(.seconds(delay)) } catch { return }
      delay = min(delay * 2, 60)
    }
  }

  private func receive(
    _ event: ViewerEvent, session: Int, badge: @MainActor (Int) -> Void
  ) {
    guard session == self.session && !Task.isCancelled else { return }
    switch event {
    case .ready(let unread):
      connected = true
      revision += 1  // An arrival may have happened while the connection was down.
      badge(unread)
    case .alert(let unread):
      badge(unread)
    case .arrival:
      revision += 1
    }
  }
}
