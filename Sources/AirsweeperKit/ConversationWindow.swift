import Foundation

/// The presentation fields are optional on older viewers. Keep the call itself on the existing wire model.
public struct ConversationReception: Located, Decodable {
  public let call: Call
  public var key: String { call.key }
  public var recording: String { call.recording }
  public let joined: Join?
  public let turns: [VoiceTurn]?
  public let alternative: Alternative?

  public struct Join: Decodable, Sendable {
    public let gap: Double?
  }

  public struct VoiceTurn: Decodable, Sendable {
    public let label: String
    public let name: String?
  }

  public struct Alternative: Decodable, Sendable {
    public let text: String
  }

  private enum CodingKeys: CodingKey { case joined, turns, transcript }
  private struct TranscriptExtras: Decodable { let alternative: Alternative? }

  public init(from decoder: Decoder) throws {
    call = try Call(from: decoder)
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    joined = try fields.decodeIfPresent(Join.self, forKey: .joined)
    turns = try fields.decodeIfPresent([VoiceTurn].self, forKey: .turns)
    alternative = try fields.decode(TranscriptExtras.self, forKey: .transcript).alternative
  }
}

public struct ConversationLine: Identifiable, Sendable {
  public enum ID: Hashable, Sendable {
    case primary(ItemRef)
    case unresolvedCopy(String)
  }

  public let id: ID
  public let receptions: [ConversationReception]
  public let pause: Double?
  public let startsConversation: Bool

  public var reception: ConversationReception {
    receptions.first { $0.call.copyOf == nil } ?? receptions[0]
  }

  public var playableID: ItemRef? {
    if reception.call.playable { return reception.id }
    return receptions.first { $0.call.playable }?.id
  }

  public var voiceLabels: [String] {
    guard !reception.call.encrypted else { return [] }
    var seen = Set<String>()
    return (reception.turns ?? []).map { $0.name ?? $0.label }.filter { seen.insert($0).inserted }
  }

  public func contains(_ id: ItemRef) -> Bool { receptions.contains { $0.id == id } }
}

/// The visible conversation and the playback tail use the same ordering and regrouping checks.
public struct ConversationWindow: Sendable {
  public let anchor: ItemRef
  public let query: Search
  public private(set) var receptions: [ConversationReception] = []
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
    case .before: edge = receptions.first?.id
    case .after: edge = receptions.last?.id
    case .around: edge = anchor
    }
    guard let edge else { throw ViewerError.invalidRequest }
    var parameters = try query.parameters()
    parameters["recording"] = edge.recording
    parameters["side"] = side.rawValue
    let reply: Reply = try await viewer.json(edge.path("/conversation"), parameters)
    let page: Page
    switch reply {
    case .page(let value): page = value
    case .several(let items): throw ViewerError.several(items)
    }
    var result = self
    if side == .around {
      result.focus = ItemRef(key: page.key, recording: page.recording)
      result.start = page.start
      result.total = page.total
      result.grouping = page.grouping
      result.receptions = []
    } else if page.start != start || page.total != total
      || page.grouping?.version != grouping?.version
    {
      throw ViewerError.conversationChanged
    }
    if side != .after { result.earlier = page.earlier ?? 0 }
    if side != .before { result.later = page.later ?? 0 }
    var seen = Set(result.receptions.map(\.id))
    let extra = page.calls.filter { seen.insert($0.id).inserted }
    if side != .around {
      let remaining = side == .before ? result.earlier : result.later
      let previous = side == .before ? earlier : later
      guard !extra.isEmpty, remaining >= 0, remaining == previous - extra.count else {
        throw ViewerError.conversationChanged
      }
    }
    if side == .before {
      result.receptions = extra + receptions
    } else {
      result.receptions += extra
    }
    return result
  }

  public var lines: [ConversationLine] {
    let originals = Dictionary(grouping: receptions.filter { $0.call.copyOf == nil }, by: \.key)
    var groups: [ConversationLine.ID: [ConversationReception]] = [:]
    var ordered: [ConversationLine.ID] = []
    for reception in receptions {
      let id: ConversationLine.ID
      if let original = reception.call.copyOf {
        let candidates = originals[original, default: []]
        if let match = candidates.first(where: { $0.recording == reception.recording })
          ?? (candidates.count == 1 ? candidates.first : nil)
        {
          id = .primary(match.id)
        } else {
          id = .unresolvedCopy(original)
        }
      } else {
        id = .primary(reception.id)
      }
      if groups[id] == nil { ordered.append(id) }
      groups[id, default: []].append(reception)
    }

    var previous: Call?
    return ordered.compactMap { id in
      guard let group = groups[id], let first = group.first else { return nil }
      let primary = group.first { $0.call.copyOf == nil } ?? first
      let begins = previous == nil && earlier == 0
      // The join may be on the first reception rather than on the preferred one.
      let measured = first.joined?.gap ?? primary.joined?.gap
      let inferred = previous.flatMap { call in
        call.seconds.map { first.call.t.timeIntervalSince(call.t) - $0 }
      }
      let gap = begins ? nil : (measured ?? inferred).map { max(0, $0) }
      previous = primary.call
      return ConversationLine(id: id, receptions: group, pause: gap, startsConversation: begins)
    }
  }

  private struct Page: Decodable {
    let key, recording: String
    let calls: [ConversationReception]
    let start: Date?
    let total, earlier, later: Int?
    let grouping: Conversation.Grouping?
  }

  private enum Reply: Decodable {
    case page(Page)
    case several([ItemRef])
    enum CodingKeys: CodingKey { case several, items }

    init(from decoder: Decoder) throws {
      let fields = try decoder.container(keyedBy: CodingKeys.self)
      if try fields.decode(Bool.self, forKey: .several) {
        self = .several(try fields.decode([ItemRef].self, forKey: .items))
      } else {
        self = .page(try Page(from: decoder))
      }
    }
  }
}
