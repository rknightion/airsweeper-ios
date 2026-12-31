import Foundation
import Observation

/// Walk empty or duplicate-only slices of one message list, retaining the last good cursor.
@MainActor @Observable public final class MessagesPaging {
  public enum Action: Equatable, Sendable { case refresh, next }

  public private(set) var result: MessagesList?
  public private(set) var error: ViewerError?
  public private(set) var retryAction = Action.refresh
  public private(set) var loading = false
  public private(set) var continuing = false
  public private(set) var stopped = false
  private var cursors = Set<String>()
  private var request: UUID?
  private var running = UUID()

  public init() {}

  public func stop() {
    running = UUID()
    stopped = true
    loading = false
    continuing = false
  }

  public func load(_ action: Action, request id: UUID, initial: MessagesList, using viewer: Viewer)
    async
  {
    guard !Task.isCancelled else { return }
    // A foreground or reappearance can replay the same pending task. Pick up at its last slice.
    if request != id { retryAction = action }
    request = id
    let run = UUID()
    running = run
    stopped = false
    error = nil
    loading = true
    defer {
      if running == run {
        loading = false
        continuing = false
      }
    }
    do {
      while !Task.isCancelled && running == run {
        let fresh = retryAction == .refresh
        let start = fresh ? initial : result ?? initial
        var seen = fresh ? [] : cursors
        let next = try await start.next(using: viewer)
        guard !Task.isCancelled, running == run else { return }
        if let cursor = next.page?.after, !seen.insert(cursor).inserted {
          retryAction = .refresh
          error = .unexpectedReply
          return
        }
        result = next
        cursors = seen
        retryAction = .next
        guard next.page?.after != nil, next.rows.count == start.rows.count else { return }
        continuing = true
        // Give the progress/Stop controls time to appear and avoid a tight request loop.
        try await Task.sleep(for: .milliseconds(150))
      }
    } catch is CancellationError {
    } catch {
      guard !Task.isCancelled, running == run else { return }
      self.error = error as? ViewerError ?? .unexpectedReply
      if case .http(_, let problem?) = self.error, problem.needsFreshPage {
        retryAction = .refresh
      }
    }
  }
}
