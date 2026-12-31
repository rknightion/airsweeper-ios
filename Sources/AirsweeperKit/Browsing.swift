import Foundation
import Observation

/// Keep the last successful read during a refresh. A superseded response cannot replace it.
@MainActor @Observable public final class ReadState<Output: Sendable> {
  public private(set) var value: Output?
  public private(set) var error: ViewerError?
  public private(set) var updateRequired: ViewerUpdateRequired?
  public private(set) var loading = false
  private var latest = UUID()

  public init() {}

  public func load(_ read: @MainActor () async throws -> Output) async {
    let request = UUID()
    latest = request
    error = nil
    updateRequired = nil
    loading = true
    defer { if request == latest { loading = false } }
    do {
      let result = try await read()
      if request == latest && !Task.isCancelled { value = result }
    } catch is CancellationError {
    } catch {
      if request == latest && !Task.isCancelled {
        updateRequired = error as? ViewerUpdateRequired
        self.error = error as? ViewerError ?? .unexpectedReply
      }
    }
  }
}

public enum Scope: String, Sendable { case everything, calls, conversations }

/// Editable controls stay separate from the immutable search behind a page token.
public struct SearchOptions: Sendable, Equatable {
  public var kind: Kind?
  public var checked: Check?
  public var encrypted: Bool?
  public var type = ""
  public var identity = ""
  public var receiver = ""
  public var tag = ""
  public var frequency = ""
  public var audio = false
  public var favourite = false
  public var note = false
  public var routine = false
  public var fuzzy = false
  public var from, to: Date?

  public init() {}

  public var summary: String {
    var labels: [String] = []
    if let kind { labels.append(kind.rawValue.capitalized) }
    if let checked { labels.append(checked == .none ? "No check" : "Check \(checked.rawValue)") }
    if let encrypted { labels.append(encrypted ? "Encrypted" : "Clear") }
    if let hz = Int(frequency) { labels.append(frequencyLabel(hz)) }
    if !type.isEmpty { labels.append(type) }
    if !identity.isEmpty { labels.append(identity) }
    if !receiver.isEmpty { labels.append(receiver) }
    if !tag.isEmpty { labels.append("Tag \(tag)") }
    if audio { labels.append("Has audio") }
    if favourite { labels.append("Viewer favourite") }
    if note { labels.append("Has a note") }
    if routine { labels.append("Including routine frames") }
    if fuzzy { labels.append("Spelling variations") }
    if let from { labels.append("From \(from.formatted())") }
    if let to { labels.append("Before \(to.formatted())") }
    return labels.joined(separator: " · ")
  }

  public var validation: String? {
    if let from, let to, from >= to { return "Choose an end after the start." }
    if !frequency.isEmpty, !(0...9_999_999_999_999).contains(Int(frequency) ?? -1) {
      return "Enter a whole frequency in Hz."
    }
    return nil
  }

  public func search(_ text: String, scope: Scope) throws -> Search {
    guard validation == nil else { throw ViewerError.invalidRequest }
    func trimmed(_ value: String) -> String? {
      let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
      return clean.isEmpty ? nil : clean
    }
    var filter = Filter()
    if scope == .everything {
      filter.kinds = kind.map { [$0] }
      filter.checks = checked.map { [$0] }
      if routine { filter.routine = true }
    } else {
      filter.kinds = [.call]
    }
    filter.types = trimmed(type).map { [$0] }
    filter.receivers = trimmed(receiver).map { [$0] }
    filter.tags = trimmed(tag).map { [$0] }
    filter.identities = trimmed(identity).map { [$0.contains("::") ? .id($0) : .value($0)] }
    filter.frequencies = Int(frequency).map { [.exact(hz: $0)] }
    filter.encrypted = encrypted
    filter.from = from
    filter.to = to
    var has = [Filter.Has]()
    if audio { has.append(.audio) }
    if favourite { has.append(.favourite) }
    if note { has.append(.note) }
    if !has.isEmpty { filter.has = has }
    return Search(
      text, filter: filter, mode: fuzzy ? .fuzzy : .exact, zone: TimeZone.current.identifier)
  }
}

public struct ResultsList: Sendable {
  public enum Row: Identifiable, Sendable {
    case item(Hit)
    case group(ConversationCard)
    public var id: ItemRef {
      switch self {
      case .item(let hit): hit.id
      case .group(let card): card.id
      }
    }
  }
  public let scope: Scope
  public let query: Search
  public private(set) var rows: [Row] = []
  public private(set) var after, marker, empty: String?
  public private(set) var indexing = false
  public private(set) var notes: [String] = []
  public private(set) var searchedBackTo: Date?

  public init(_ query: Search, scope: Scope) {
    self.query = query
    self.scope = scope
  }

  /// A page with no rows may still advance the cursor.
  public func next(using viewer: Viewer) async throws -> Self {
    guard marker == nil || after != nil else { return self }
    switch scope {
    case .everything: return adding(try await viewer.search(query, after: after), Row.item)
    case .calls: return adding(try await viewer.calls(query, after: after), Row.item)
    case .conversations:
      return adding(try await viewer.conversations(query, after: after), Row.group)
    }
  }

  private func adding<T>(_ page: Page<T>, _ row: (T) -> Row) -> Self {
    var result = self
    var seen = Set(rows.map(\.id))
    result.rows += page.items.map(row).filter { seen.insert($0.id).inserted }
    result.marker = marker ?? page.marker
    result.after = page.after
    result.empty = page.empty ?? empty
    result.notes = page.notes
    result.indexing = page.loading || page.indexing
    result.searchedBackTo = page.searchedBackTo
    return result
  }
}

/// Ordered viewer windows. Keep the untouched edge when loading towards the other end.
public struct CallList: Sendable {
  public let anchor: ItemRef
  public let query: Search
  public private(set) var calls: [Call] = []
  public private(set) var earlier = 0
  public private(set) var later = 0
  public private(set) var grouping: Conversation.Grouping?
  public private(set) var focus: ItemRef?
  private var start: Date?
  private var total: Int?

  public init(_ anchor: ItemRef, query: Search = Search()) {
    self.anchor = anchor
    self.query = query
  }

  public func load(_ side: Side, using viewer: Viewer) async throws -> Self {
    let edge: ItemRef?
    switch side {
    case .before: edge = calls.first?.id
    case .after: edge = calls.last?.id
    case .around: edge = anchor
    }
    guard let edge else { throw ViewerError.invalidRequest }
    let page = try await viewer.conversation(edge, side: side, query: query)
    var result = self
    if side == .around {
      result.focus = ItemRef(key: page.key, recording: page.recording)
      result.grouping = page.grouping
      result.start = page.start
      result.total = page.total
      result.calls = []
    } else if page.start != start || page.total != total
      || page.grouping?.version != grouping?.version
    {
      throw ViewerError.conversationChanged
    }
    if side != .after { result.earlier = page.earlier ?? 0 }
    if side != .before { result.later = page.later ?? 0 }
    var seen = Set(result.calls.map(\.id))
    let extra = page.calls.filter { seen.insert($0.id).inserted }
    if side != .around {
      let remaining = side == .before ? result.earlier : result.later
      let previous = side == .before ? earlier : later
      guard !extra.isEmpty, remaining >= 0, remaining == previous - extra.count else {
        throw ViewerError.conversationChanged
      }
    }
    if side == .before { result.calls = extra + calls } else { result.calls += extra }
    return result
  }

  /// Finish both sides before queuing. Each request must reduce the outstanding call count.
  public func complete(using viewer: Viewer) async throws -> Self {
    var list = self
    while list.earlier > 0 || list.later > 0 {
      try Task.checkCancellation()
      list = try await list.load(list.earlier > 0 ? .before : .after, using: viewer)
    }
    return list
  }

  /// Play one reception per call. Check availability again at the point of playback.
  public var queue: [ItemRef] {
    calls.filter { $0.copyOf == nil && $0.playable }.map(\.id)
  }
}

extension Call {
  public var playable: Bool { !encrypted && audio == "stored" }
  public var preview: String {
    if encrypted { return "Encrypted" }
    return transcript.text ?? transcript.state.replacingOccurrences(of: "_", with: " ").capitalized
  }
}

extension AudioState {
  public subscript(_ copy: AudioCopy) -> Copy { copy == .original ? original : cleaned }
}
