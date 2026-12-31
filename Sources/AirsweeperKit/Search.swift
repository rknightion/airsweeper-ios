import Foundation

/// Filter dates include the start and exclude the end. Frequencies are in Hz.
public struct Filter: Codable, Sendable {
  public enum Has: String, Codable, Sendable {
    case audio, note, tag, favourite, correction, position, transcript
  }
  public enum MessageGroup: String, Codable, Sendable { case messages, pages, batches, reports }

  public struct Bounds: Codable, Sendable {
    public var low, high, above, upto: Double?
    /// Low and upto include their edges. Above and high exclude them.
    public init(low: Double? = nil, high: Double? = nil, above: Double? = nil, upto: Double? = nil)
    {
      self.low = low
      self.high = high
      self.above = above
      self.upto = upto
    }
  }

  public enum Frequency: Codable, Sendable {
    case exact(hz: Int, tolerance: Int = 0)
    case range(Bounds)

    private enum Keys: CodingKey { case hz, tolerance }

    public init(from decoder: Decoder) throws {
      let fields = try decoder.container(keyedBy: Keys.self)
      if let hz = try fields.decodeIfPresent(Int.self, forKey: .hz) {
        self = .exact(
          hz: hz, tolerance: try fields.decodeIfPresent(Int.self, forKey: .tolerance) ?? 0)
      } else {
        self = .range(try Bounds(from: decoder))
      }
    }

    public func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      switch self {
      case .exact(let hz, let tolerance): try container.encode(["hz": hz, "tolerance": tolerance])
      case .range(let bounds): try container.encode(bounds)
      }
    }
  }

  public enum Party: Codable, Sendable {
    case id(String)
    case value(String)

    private enum Keys: CodingKey { case id, value }

    public init(from decoder: Decoder) throws {
      let fields = try decoder.container(keyedBy: Keys.self)
      if let id = try fields.decodeIfPresent(String.self, forKey: .id) {
        self = .id(id)
      } else {
        self = .value(try fields.decode(String.self, forKey: .value))
      }
    }

    public func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      switch self {
      case .id(let id): try container.encode(["id": id])
      case .value(let value): try container.encode(["value": value])
      }
    }
  }

  public struct Word: Codable, Sendable {
    public let text: String
    public let place: String?
    public init(_ text: String, in place: String? = nil) {
      self.text = text
      self.place = place
    }
  }

  public struct Field: Codable, Sendable {
    public let name: String
    public let value: Value
    public init(_ name: String, value: Value) {
      self.name = name
      self.value = value
    }
  }

  public var words: [Word]? { didSet { replace(.words, words) } }
  public var identities: [Party]? { didSet { replace(.identities, identities) } }
  public var kinds: [Kind]? { didSet { replace(.kinds, kinds) } }
  public var checks: [Check]? { didSet { replace(.checks, checks) } }
  public var has: [Has]? { didSet { replace(.has, has) } }
  public enum CallVisibility: String, Codable, Sendable { case visible, hidden, all }
  public var callVisibility: CallVisibility? {
    didSet { replace(.wireCallVisibility, callVisibility) }
  }

  /// Add one condition without dropping newer viewer conditions in the same array.
  public mutating func requireSpeech() {
    guard has?.contains(.transcript) != true else { return }
    let original = wire[Key.has.rawValue]?.value as? Value
    has = (has ?? []) + [.transcript]
    if case .array(let values) = original {
      replace(.has, Value.array(values + [.string("transcript")]))
    }
  }

  public var fields: [Field]? { didSet { replace(.fields, fields) } }
  public var roles: [String]? { didSet { replace(.roles, roles) } }
  public var types: [String]? { didSet { replace(.types, types) } }
  public var receivers: [String]? { didSet { replace(.receivers, receivers) } }
  public var recordings: [String]? { didSet { replace(.recordings, recordings) } }
  public var decoders: [String]? { didSet { replace(.decoders, decoders) } }
  public var frameTypes: [String]? { didSet { replace(.wireFrameTypes, frameTypes) } }
  public var modulations: [String]? { didSet { replace(.modulations, modulations) } }
  public var signalGroups: [String]? { didSet { replace(.wireSignalGroups, signalGroups) } }
  public var tags: [String]? { didSet { replace(.tags, tags) } }
  public var from: Date? { didSet { replace(.from, from) } }
  public var to: Date? { didSet { replace(.to, to) } }
  public var frequencies: [Frequency]? { didSet { replace(.frequencies, frequencies) } }
  public var snrDb: Bounds? { didSet { replace(.wireSnrDb, snrDb) } }
  public var levelDb: Bounds? { didSet { replace(.wireLevelDb, levelDb) } }
  public var widthHz: Bounds? { didSet { replace(.wireWidthHz, widthHz) } }
  public var seconds: Bounds? { didSet { replace(.seconds, seconds) } }
  public var encrypted: Bool? { didSet { replace(.encrypted, encrypted) } }
  public var routine: Bool? { didSet { replace(.routine, routine) } }
  public var messageGroup: MessageGroup? { didSet { replace(.wireMessageGroup, messageGroup) } }
  public fileprivate(set) var mode: Search.Mode? { didSet { replace(.mode, mode) } }

  private enum Key: String, CodingKey {
    case words, identities, kinds, checks, has, fields, roles, types, receivers, recordings,
      decoders
    case frameTypes, modulations, signalGroups, tags, from, to, frequencies
    case snrDb, levelDb, widthHz, seconds, encrypted, routine, messageGroup, mode
    case callVisibility
    case wireCallVisibility = "call_visibility"
    case wireFrameTypes = "frame_types"
    case wireSignalGroups = "signal_groups"
    case wireSnrDb = "snr_db"
    case wireLevelDb = "level_db"
    case wireWidthHz = "width_hz"
    case wireMessageGroup = "message_group"
  }

  private struct WireValue: Encodable, Sendable {
    let value: any Encodable & Sendable

    func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      try container.encode(value)
    }
  }

  // Decode the literal JSON object independently of the typed view. Dictionary coding keeps
  // keys as sent; the viewer's snake-case strategy must not rename or merge unknown fields.
  // Assigning a typed property replaces that whole field without changing other fields.
  private var wire: [String: WireValue] = [:]

  fileprivate var hasWireMode: Bool {
    wire[Key.mode.rawValue].map { ($0.value as? Value) != .null } ?? false
  }

  private mutating func replace(_ key: Key, _ value: (any Encodable & Sendable)?) {
    wire[key.rawValue] = value.map { WireValue(value: $0) }
  }

  public init() {}

  public init(from decoder: Decoder) throws {
    let original = try decoder.singleValueContainer().decode([String: Value].self)
    let decoded = try decoder.container(keyedBy: Key.self)
    func value<T: Decodable>(_ key: Key, _ alias: Key? = nil) -> T? {
      (try? decoded.decode(T.self, forKey: key))
        ?? alias.flatMap { try? decoded.decode(T.self, forKey: $0) }
    }
    func choices<T: RawRepresentable>(_ key: Key) -> [T]? where T.RawValue == String {
      guard case .array(let values) = original[key.rawValue] else { return nil }
      return values.compactMap {
        guard case .string(let name) = $0 else { return nil }
        return T(rawValue: name)
      }
    }
    words = value(.words)
    identities = value(.identities)
    kinds = choices(.kinds)
    checks = choices(.checks)
    has = choices(.has)
    callVisibility = value(.callVisibility, .wireCallVisibility)
    fields = value(.fields)
    roles = value(.roles)
    types = value(.types)
    receivers = value(.receivers)
    recordings = value(.recordings)
    decoders = value(.decoders)
    frameTypes = value(.frameTypes, .wireFrameTypes)
    modulations = value(.modulations)
    signalGroups = value(.signalGroups, .wireSignalGroups)
    tags = value(.tags)
    from = value(.from)
    to = value(.to)
    frequencies = value(.frequencies)
    snrDb = value(.snrDb, .wireSnrDb)
    levelDb = value(.levelDb, .wireLevelDb)
    widthHz = value(.widthHz, .wireWidthHz)
    seconds = value(.seconds)
    encrypted = value(.encrypted)
    routine = value(.routine)
    messageGroup = value(.messageGroup, .wireMessageGroup)
    mode = value(.mode)
    wire = original.mapValues { WireValue(value: $0) }
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(wire)
  }
}

public struct Search: Sendable {
  public enum Mode: String, Codable, Sendable { case exact, fuzzy }
  public var text: String
  public var mode: Mode {
    get { selectedMode ?? filter.mode ?? .exact }
    set { selectedMode = newValue }
  }
  private var selectedMode: Mode?
  public var zone: String?
  public var filter: Filter
  public var limit: Int
  /// Nil requests the viewer's default, including on older viewers without a sort echo.
  public var sort: ResultOrder?

  public init(
    _ text: String = "", filter: Filter = Filter(), limit: Int = 50,
    mode: Mode? = nil, zone: String? = nil, sort: ResultOrder? = nil
  ) {
    self.text = text
    self.filter = filter
    self.limit = limit
    self.selectedMode = mode
    self.zone = zone
    self.sort = sort
  }

  func parameters() throws -> [String: String?] {
    let encoder = JSONEncoder()
    encoder.keyEncodingStrategy = .convertToSnakeCase
    encoder.outputFormatting = [.sortedKeys]
    encoder.dateEncodingStrategy = .custom { date, encoder in
      var container = encoder.singleValueContainer()
      try container.encode(timestamp(date))
    }
    var outgoing = filter
    if selectedMode != nil { outgoing.mode = nil }
    // If the filter has a newer mode, let the viewer read it from the filter instead
    // of supplying an explicit default that can change how the viewer reads the query.
    let queryMode =
      selectedMode?.rawValue ?? filter.mode?.rawValue
      ?? (filter.hasWireMode ? nil : Mode.exact.rawValue)
    let json = String(decoding: try encoder.encode(outgoing), as: UTF8.self)
    return ["q": text, "zone": zone, "mode": queryMode, "filter": json]
  }

  func page(_ after: String?) throws -> [String: String?] {
    guard (1...200).contains(limit) else { throw ViewerError.invalidRequest }
    var values = try parameters()
    values["limit"] = String(limit)
    values["sort"] = sort?.rawValue
    values["after"] = after
    return values
  }
}

func timestamp(_ date: Date) -> String {
  // The standard fractional style prints milliseconds. Filter edges need the viewer's microseconds.
  let seconds = date.timeIntervalSince1970
  let whole = seconds.rounded(.down)
  let micros = ((seconds - whole) * 1_000_000).rounded()
  let carry = micros == 1_000_000
  let instant = Date(timeIntervalSince1970: whole + (carry ? 1 : 0))
  let fraction = carry ? 0 : micros
  return String(instant.ISO8601Format().dropLast()) + String(format: ".%06.0fZ", fraction)
}

/// Only a nil after token ends the list. An empty page can have a continuation.
public struct Page<Element: Decodable & Sendable>: Decodable, Sendable {
  public let items: [Element]
  /// Includes parsed search terms and implicit restrictions such as the messages group.
  public let filter: Filter
  public let after: String?
  public let marker: String
  public let complete, loading, indexing: Bool
  public let empty: String?
  public internal(set) var notes: [String]
  public let searchedBackTo, refreshed: Date?
  public let sort: String?
}

public struct Count: Decodable, Sendable {
  public let count: Int
  public let state: String
  public let after: String?
}

public enum ListKind: String, Sendable {
  case search
  case conversations = "calls/conversations"
}

extension Viewer {
  public func search(_ query: Search = Search(), after: String? = nil) async throws -> Page<Hit> {
    try await orderedPage(query, in: .search, after: after)
  }

  /// Individual calls, including duplicate receptions. Use conversations for grouped playback.
  public func calls(_ query: Search = Search(), after: String? = nil) async throws -> Page<Hit> {
    var calls = query
    calls.filter.kinds = [.call]
    return try await search(calls, after: after)
  }

  public func messages(_ query: Search = Search(), after: String? = nil) async throws -> Page<Hit> {
    try await json("/api/v1/messages", query.page(after))
  }

  public func conversations(_ query: Search = Search(), after: String? = nil) async throws -> Page<
    ConversationCard
  > {
    try await orderedPage(query, in: .conversations, after: after)
  }

  /// Continue a count with its own cursor, separate from the results cursor.
  public func count(
    _ query: Search, in list: ListKind = .search, marker: String? = nil, after: String? = nil
  ) async throws -> Count {
    var values = try query.parameters()
    values["marker"] = marker
    values["after"] = after
    return try await json("/api/v1/\(list.rawValue)/count", values)
  }

  /// Pass the marker of the first page to include late imports.
  public func arrivals(_ query: Search, in list: ListKind = .search, since marker: String)
    async throws -> Count
  {
    var values = try query.parameters()
    values["marker"] = marker
    return try await json("/api/v1/\(list.rawValue)/arrivals", values)
  }
}
