import Foundation
import Observation

/// Drive button and pull-to-refresh through a view's lifecycle-bound SwiftUI task.
@MainActor @Observable final class ScreenRequest<Action> {
  private(set) var id = UUID()
  private(set) var pending = true
  private var action: Action
  private var pull: CheckedContinuation<Void, Never>?

  init(_ action: Action) { self.action = action }

  func send(_ action: Action) {
    releasePull()
    self.action = action
    id = UUID()
    pending = true
  }

  func stop() {
    id = UUID()
    pending = false
    releasePull()
  }

  func refresh(_ action: Action) async {
    guard !Task.isCancelled else { return }
    await withCheckedContinuation { continuation in
      send(action)
      pull = continuation
    }
  }

  func perform(
    _ requested: UUID?, replayCompleted: Bool = false, _ run: @MainActor (Action) async -> Void
  ) async {
    guard requested == id, pending || replayCompleted, !Task.isCancelled else { return }
    let current = id
    await run(action)
    guard current == id else { return }
    if !Task.isCancelled { pending = false }
    releasePull()
  }

  func releasePull() {
    pull?.resume()
    pull = nil
  }
}
