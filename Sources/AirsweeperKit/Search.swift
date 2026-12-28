import Foundation

/// Filter dates include the start and exclude the end. Frequencies are in Hz.
public struct Filter: Codable, Sendable {
  public enum Has: String, Codable, Sendable {
    case audio, note, tag, favourite, correction, position
  }
  public enum MessageGroup: String, Codable, Sendable { case messages, pages, batches }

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

  public var words: [Word]?
  public var identities: [Party]?
  public var kinds: [Kind]?
  public var checks: [Check]?
  public var has: [Has]?
  public var fields: [Field]?
  public var roles, types, receivers, recordings, decoders, frameTypes, modulations, signalGroups,
    tags: [String]?
  public var from, to: Date?
  public var frequencies: [Frequency]?
  public var snrDb, levelDb, widthHz, seconds: Bounds?
  public var encrypted, routine: Bool?
  public var messageGroup: MessageGroup?
  public fileprivate(set) var mode: Search.Mode?

  public init() {}
}

public struct Search: Sendable {
  public enum Mode: String, Codable, Sendable { case exact, fuzzy }
  public var text: String
  public var mode: Mode
  public var zone: String?
  public var filter: Filter
  public var limit: Int

  public init(
    _ text: String = "", filter: Filter = Filter(), limit: Int = 50,
    mode: Mode? = nil, zone: String? = nil
  ) {
    self.text = text
    self.filter = filter
    self.limit = limit
    self.mode = mode ?? filter.mode ?? .exact
    self.filter.mode = nil
    self.zone = zone
  }

  func parameters() throws -> [String: String?] {
    let encoder = JSONEncoder()
    encoder.keyEncodingStrategy = .convertToSnakeCase
    encoder.outputFormatting = [.sortedKeys]
    encoder.dateEncodingStrategy = .custom { date, encoder in
      var container = encoder.singleValueContainer()
      try container.encode(timestamp(date))
    }
    let json = String(decoding: try encoder.encode(filter), as: UTF8.self)
    return ["q": text, "zone": zone, "mode": mode.rawValue, "filter": json]
  }

  func page(_ after: String?) throws -> [String: String?] {
    guard (1...200).contains(limit) else { throw ViewerError.invalidRequest }
    var values = try parameters()
    values["limit"] = String(limit)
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
  public let notes: [String]
  public let searchedBackTo, refreshed: Date?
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
    try await json("/api/v1/search", query.page(after))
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
    try await json("/api/v1/calls/conversations", query.page(after))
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
