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
    var ids: [ItemRef] = []
    var excludedReceptions = Set<ItemRef>()
    for (index, line) in lines.enumerated() {
      if index >= start {
        guard let id = line.playableID else { continue }
        ids.append(id)
      }
      if later > 0 { excludedReceptions.formUnion(line.receptions.lazy.map(\.id)) }
    }
    guard !ids.isEmpty else { return nil }
    let updates: ConversationPlaybackPlan.Updates?
    if later > 0 {
      let tail = ConversationTail(
        window: self, viewer: viewer, excludedReceptions: excludedReceptions)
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
  // Receptions before the start or already queued. A folded line's ID can change
  // when its primary arrives, so track the members rather than the line ID.
  private var excludedReceptions: Set<ItemRef>

  init(window: ConversationWindow, viewer: Viewer, excludedReceptions: Set<ItemRef>) {
    self.window = window
    self.viewer = viewer
    self.excludedReceptions = excludedReceptions
  }

  func next() async throws -> [ItemRef]? {
    while window.later > 0 {
      try Task.checkCancellation()
      let loaded = try await window.load(.after, using: viewer)
      try Task.checkCancellation()
      window = loaded
      var append: [ItemRef] = []
      for line in loaded.lines {
        let members = line.receptions.lazy.map(\.id)
        if excludedReceptions.isDisjoint(with: members) {
          // An unqueued line stays eligible until a playable reception arrives.
          guard let id = line.playableID else { continue }
          append.append(id)
        }
        excludedReceptions.formUnion(members)
      }
      if !append.isEmpty { return append }
    }
    return nil
  }
}
