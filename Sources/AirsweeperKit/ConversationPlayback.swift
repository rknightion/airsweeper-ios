import Foundation

/// Start playing the snapshot immediately. One consumer can fetch the rest in order without restarting it.
public struct ConversationPlaybackPlan: Sendable {
  public typealias Updates = AsyncThrowingStream<[ItemRef], Error>
  public let initial: Playback
  public let updates: Updates?
}

extension ConversationWindow {
  /// A selected duplicate resolves to its folded line. Earlier calls are never fetched by this plan.
  public func playback(from selected: ItemRef? = nil, using viewer: Viewer)
    -> ConversationPlaybackPlan?
  {
    let lines = lines
    let start: Int
    if let selected {
      guard let index = lines.firstIndex(where: { $0.contains(selected) }) else { return nil }
      start = index
    } else {
      start = 0
    }
    let ids = lines.dropFirst(start).compactMap(\.playableID)
    guard !ids.isEmpty else { return nil }
    let updates: ConversationPlaybackPlan.Updates?
    if later > 0 {
      let tail = ConversationTail(window: self, viewer: viewer)
      updates = .init(unfolding: { try await tail.next() })
    } else {
      updates = nil
    }
    return ConversationPlaybackPlan(initial: Playback(ids), updates: updates)
  }
}

private actor ConversationTail {
  private var window: ConversationWindow
  private let viewer: Viewer

  init(window: ConversationWindow, viewer: Viewer) {
    self.window = window
    self.viewer = viewer
  }

  func next() async throws -> [ItemRef]? {
    while window.later > 0 {
      try Task.checkCancellation()
      let seen = Set(window.receptions.map(\.id))
      let loaded = try await window.load(.after, using: viewer)
      try Task.checkCancellation()
      window = loaded
      // A copy split across the page boundary is still part of the already-seen line.
      let append = loaded.lines.filter { line in
        line.receptions.allSatisfy { !seen.contains($0.id) }
      }.compactMap(\.playableID)
      if !append.isEmpty { return append }
    }
    return nil
  }
}
