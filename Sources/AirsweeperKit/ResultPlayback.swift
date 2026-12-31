import Foundation

/// Continue from the results already on screen, without replacing their marker, filter or order.
/// The player pulls one batch at a time; there is no task producing pages in the background.
@MainActor public final class ResultPlayback {
  private let viewer: Viewer
  private let query: Search
  private let scope: Scope
  private let marker: String?
  private let excluding: Set<ItemRef>
  private var initial: [ResultsList.Row]?
  private var cursor: String?
  private var seenCursors: Set<String> = []
  private var channels: [ItemRef: Int?] = [:]

  public init(_ list: ResultsList, using viewer: Viewer, excluding: Set<ItemRef> = []) {
    self.viewer = viewer
    query = list.query
    scope = list.scope
    marker = list.marker
    self.excluding = excluding
    initial = list.rows
    cursor = list.after
  }

  public func channel(_ item: ItemRef) -> Int? { channels[item] ?? nil }

  public var updates: AsyncThrowingStream<[ItemRef], Error> {
    AsyncThrowingStream(unfolding: { try await self.next() })
  }

  private func next() async throws -> [ItemRef]? {
    try Task.checkCancellation()
    guard let marker else { return nil }
    if let initial {
      self.initial = nil
      return enqueue(initial)
    }
    guard let token = cursor else { return nil }
    guard seenCursors.insert(token).inserted else { throw ViewerError.unexpectedReply }
    // Yield even for non-empty pages: every candidate in them may be muted or unavailable.
    try await Task.sleep(for: .milliseconds(150))
    let rows: [ResultsList.Row]
    let next: String?
    let listed: String
    if scope == .conversations {
      let page = try await viewer.conversations(query, after: token)
      (rows, next, listed) = (page.items.map(ResultsList.Row.group), page.after, page.marker)
    } else {
      let page =
        if scope == .calls {
          try await viewer.calls(query, after: token)
        } else {
          try await viewer.search(query, after: token)
        }
      (rows, next, listed) = (page.items.map(ResultsList.Row.item), page.after, page.marker)
    }
    try Task.checkCancellation()
    guard listed == marker else { throw ViewerError.unexpectedReply }
    cursor = next
    return enqueue(rows)
  }

  private func enqueue(_ rows: [ResultsList.Row]) -> [ItemRef] {
    rows.flatMap { row -> [ItemRef] in
      switch row {
      case .item(let hit):
        guard hit.canQueue, include(hit.id, channel: hit.freqHz) else { return [] }
        return [hit.id]
      case .group(let group):
        // The query selects conversations, not their individual turns. Members are already
        // in playback order; the audio-state check handles unavailable or encrypted turns.
        return group.sound ? group.members.filter { include($0) } : []
      }
    }
  }

  private func include(_ id: ItemRef, channel: Int? = nil) -> Bool {
    guard !excluding.contains(id), channels.index(forKey: id) == nil else { return false }
    channels.updateValue(channel, forKey: id)
    return true
  }
}

extension Hit {
  /// Older viewers can omit the sound flag. In that case, ask the audio state route.
  public var canQueue: Bool { kind == .call && !encrypted && sound != false }
}

extension Item {
  public var callFrequency: Int? {
    guard kind == .call, let field = heard.first(where: { $0.name == "freq_hz" }),
      field.hidden == nil, case .integer(let hz) = field.value, hz > 0
    else { return nil }
    return Int(exactly: hz)
  }
}

/// Short-lived and local to one viewer. A mute is neither saved nor sent to the viewer.
public struct ChannelSkips: Sendable {
  private var until: [Int: ContinuousClock.Instant] = [:]

  public init() {}

  public mutating func skip(_ hz: Int, now: ContinuousClock.Instant = .now) {
    until = until.filter { $0.value > now }
    until[hz] = now.advanced(by: .seconds(15 * 60))
  }

  public func isActive(now: ContinuousClock.Instant = .now) -> Bool {
    until.values.contains { $0 > now }
  }

  public func contains(_ hz: Int, now: ContinuousClock.Instant = .now) -> Bool {
    until[hz].map { $0 > now } ?? false
  }
}
