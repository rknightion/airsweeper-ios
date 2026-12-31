import Foundation

public enum SavedSearchError: LocalizedError, Equatable, Sendable {
  case unsupportedFilter, unsupportedOrder

  public var errorDescription: String? {
    switch self {
    case .unsupportedFilter:
      "This search contains filters the app cannot exchange with the viewer. Open it in the web viewer."
    case .unsupportedOrder:
      "The app cannot use this saved order. Open the search in the web viewer."
    }
  }
}

/// Saved filters are the repeated strings of a viewer link, not the search service's JSON.
/// Translate the viewer's address grammar; never drop a filter or approximate a boundary.
public struct SavedSearchAddress: Codable, Equatable, Sendable {
  public let filters: [String: [String]]
  public let sort: String?

  public init(filters: [String: [String]], sort: String? = nil) {
    self.filters = filters
    self.sort = sort
  }

  public init(_ query: Search) throws {
    let parameters = try query.parameters()
    if !query.text.isEmpty, let zone = query.zone, zone != "Europe/London" {
      // Viewer saved addresses do not have a time-zone field for the typed query.
      throw SavedSearchError.unsupportedFilter
    }
    guard query.sort != .mostCalls else { throw SavedSearchError.unsupportedOrder }
    guard let json = parameters["filter"] ?? nil else { throw SavedSearchError.unsupportedFilter }
    let fields = try JSONDecoder().decode([String: Value].self, from: Data(json.utf8))
    var address: [String: [String]] = [:]
    func put(_ name: String, _ values: [String]) {
      if !values.isEmpty { address[name, default: []] += values }
    }
    if !query.text.isEmpty { put("q", [query.text]) }
    if let mode = parameters["mode"] ?? nil, mode != "exact" { put("mode", [mode]) }
    for (name, value) in fields {
      if let pair = Self.lists.first(where: { $0.value == name }), case .array(let values) = value {
        put(pair.key, try values.map(Self.string))
      } else if let pair = Self.ranges.first(where: { $0.value == name }) {
        put(pair.key, [try Self.rangeText(value)])
      } else if Self.flags.contains(name), case .bool(let flag) = value {
        put(name, [flag ? "yes" : "no"])
      } else if Self.scalars.contains(name) {
        put(name, [try Self.string(value)])
      } else if name == "mode", let mode = parameters["mode"] ?? nil,
        value == .string(mode)
      {
        continue  // Already encoded as the address mode.
      } else if name == "frequencies", case .array(let values) = value {
        put("freq", try values.map(Self.frequencyText))
      } else if name == "identities", case .array(let values) = value {
        for value in values {
          guard case .object(let identity) = value, identity.count == 1 else {
            throw SavedSearchError.unsupportedFilter
          }
          if let id = identity["id"], try Self.isIdentity(Self.string(id)) {
            put("id", [try Self.string(id)])
          } else if let label = identity["value"], try !Self.isIdentity(Self.string(label)) {
            put("id", [try Self.string(label)])
          } else {
            throw SavedSearchError.unsupportedFilter
          }
        }
      } else if name == "fields", case .array(let values) = value {
        for value in values {
          guard case .object(let field) = value, field.count == 2,
            let key = field["name"], let content = field["value"]
          else { throw SavedSearchError.unsupportedFilter }
          let fieldName = try Self.string(key)
          put("field." + fieldName, [try Self.fieldText(content, name: fieldName)])
        }
      } else if name == "words", case .array(let values) = value {
        for value in values {
          guard case .object(let word) = value, word.count == 2,
            case .string(let place) = word["place"], Self.places.contains(place),
            let text = word["text"]
          else { throw SavedSearchError.unsupportedFilter }
          put(place, [try Self.string(text)])
        }
      } else {
        throw SavedSearchError.unsupportedFilter
      }
    }
    self.init(filters: address, sort: query.sort?.rawValue)
  }

  public func search() throws -> Search {
    var fields: [String: Value] = [:]
    func add(_ name: String, _ value: Value) {
      if case .array(let existing) = fields[name] {
        fields[name] = .array(existing + [value])
      } else {
        fields[name] = .array([value])
      }
    }
    // Mirror the viewer link parser's treatment of empty values.
    let address = filters.mapValues { $0.filter { !$0.isEmpty } }
    let mode: Search.Mode
    if let raw = address["mode"]?.first {
      guard let chosen = Search.Mode(rawValue: raw) else {
        throw SavedSearchError.unsupportedFilter
      }
      mode = chosen
    } else {
      mode = .exact
    }
    for name in address.keys.sorted() where !["q", "mode"].contains(name) {
      guard let values = address[name], !values.isEmpty else { continue }
      for value in values {
        if let key = Self.lists[name] {
          add(key, .string(value))
        } else if name == "freq" {
          let parts = value.split(separator: "~", omittingEmptySubsequences: false)
          if value.range(of: #"^[0-9]+(~[0-9]+)?\z"#, options: .regularExpression) != nil,
            let hz = Int64(parts[0]), let tolerance = parts.count == 1 ? 0 : Int64(parts[1])
          {
            add("frequencies", .object(["hz": .integer(hz), "tolerance": .integer(tolerance)]))
          } else {
            add("frequencies", try Self.range(value))
          }
        } else if name == "id" {
          add("identities", .object([Self.isIdentity(value) ? "id" : "value": .string(value)]))
        } else if name.hasPrefix("field."), name.count > 6 {
          add(
            "fields",
            .object(["name": .string(String(name.dropFirst(6))), "value": .string(value)]))
        } else if Self.places.contains(name) {
          add("words", .object(["place": .string(name), "text": .string(value)]))
        } else {
          let key = Self.ranges[name] ?? name
          guard fields[key] == nil else { throw SavedSearchError.unsupportedFilter }
          if Self.ranges[name] != nil {
            fields[key] = try Self.range(value)
          } else if Self.scalars.contains(name) {
            fields[key] = .string(value)
          } else if Self.flags.contains(name), let flag = Self.boolean[value] {
            fields[key] = .bool(flag)
          } else {
            throw SavedSearchError.unsupportedFilter
          }
        }
      }
    }
    let order: ResultOrder?
    if let sort, !sort.isEmpty, sort != "-t" {
      guard let chosen = ResultOrder(rawValue: sort), chosen != .mostCalls else {
        throw SavedSearchError.unsupportedOrder
      }
      order = chosen
    } else {
      order = nil  // "-t" is the viewer's old spelling of its default (newest).
    }
    let filter: Filter = try Viewer.decode(JSONEncoder().encode(fields))
    let text = (address["q"] ?? []).joined(separator: " ").trimmingCharacters(
      in: .whitespacesAndNewlines)
    return Search(text, filter: filter, mode: mode, sort: order)
  }

  private static let lists = [
    "kind": "kinds", "type": "types", "check": "checks", "receiver": "receivers",
    "recording": "recordings", "decoder": "decoders", "frame": "frame_types",
    "modulation": "modulations", "signal_group": "signal_groups", "role": "roles", "tag": "tags",
    "has": "has",
  ]
  private static let ranges = [
    "snr": "snr_db", "level": "level_db", "width": "width_hz", "length": "seconds",
  ]
  private static let flags: Set = ["encrypted", "routine", "historical", "checked_clear"]
  private static let scalars: Set = ["from", "to", "message_group", "call_visibility"]
  private static let boolean = ["yes": true, "true": true, "no": false, "false": false]
  private static let places: Set = ["text", "said", "note", "name", "place", "correction"]

  private static func isIdentity(_ text: String) -> Bool {
    text.split(separator: ":", omittingEmptySubsequences: false).count == 3
  }

  private static func string(_ value: Value) throws -> String {
    guard case .string(let text) = value, !text.isEmpty else {
      throw SavedSearchError.unsupportedFilter
    }
    return text
  }

  private static func range(_ text: String) throws -> Value {
    func number(_ part: String) throws -> Value {
      guard part.range(of: #"^-?[0-9]+(\.[0-9]+)?\z"#, options: .regularExpression) != nil,
        let value = Double(part), value.isFinite
      else { throw SavedSearchError.unsupportedFilter }
      return .number(value)
    }
    let parts = text.components(separatedBy: "..")
    if parts.count == 1 {
      let exact = try number(text)
      return .object(["low": exact, "upto": exact])
    }
    guard parts.count == 2, parts.contains(where: { !$0.isEmpty }) else {
      throw SavedSearchError.unsupportedFilter
    }
    var bounds: [String: Value] = [:]
    if !parts[0].isEmpty { bounds["low"] = try number(parts[0]) }
    if !parts[1].isEmpty { bounds["high"] = try number(parts[1]) }
    return .object(bounds)
  }

  private static func fieldText(_ value: Value, name: String) throws -> String {
    // The viewer matches these digital fields against both their integer and text forms.
    // Do not generalise the conversion to unknown fields or JSON types.
    if case .integer(let number) = value,
      (name == "slot" && (1...2).contains(number))
        || (name == "colour" && (0...15).contains(number))
    {
      return String(number)
    }
    return try string(value)
  }

  private static func decimal(_ value: Value) throws -> String {
    switch value {
    case .integer(let integer): return String(integer)
    case .number(let number) where number.isFinite:
      // The browser accepts plain decimals, not exponents. Expand Swift's shortest
      // round-tripping spelling without rounding a saved edge to a different value.
      let text = String(number)
      guard let e = text.firstIndex(of: "e"), let exponent = Int(text[text.index(after: e)...])
      else { return text }
      let sign = text.hasPrefix("-") ? "-" : ""
      let parts = text[..<e].dropFirst(sign.count).split(separator: ".")
      let digits = parts.joined()
      let point = parts[0].count + exponent
      if point <= 0 { return sign + "0." + String(repeating: "0", count: -point) + digits }
      if point >= digits.count {
        return sign + digits + String(repeating: "0", count: point - digits.count)
      }
      return sign + digits.prefix(point) + "." + digits.dropFirst(point)
    default: throw SavedSearchError.unsupportedFilter
    }
  }

  private static func rangeText(_ value: Value) throws -> String {
    guard case .object(let bounds) = value, !bounds.isEmpty else {
      throw SavedSearchError.unsupportedFilter
    }
    if bounds.count == 2, let low = bounds["low"], low == bounds["upto"] { return try decimal(low) }
    guard bounds.keys.allSatisfy({ ["low", "high"].contains($0) }) else {
      throw SavedSearchError.unsupportedFilter
    }
    return try (bounds["low"].map(decimal) ?? "") + ".." + (bounds["high"].map(decimal) ?? "")
  }

  private static func frequencyText(_ value: Value) throws -> String {
    guard case .object(let fields) = value, case .integer(let hz) = fields["hz"] else {
      // A single number in a frequency address means exact Hertz, not a closed decimal range.
      let text = try rangeText(value)
      guard text.contains("..") else { throw SavedSearchError.unsupportedFilter }
      return text
    }
    guard hz >= 0, fields.keys.allSatisfy({ ["hz", "tolerance"].contains($0) }),
      case .integer(let tolerance) = fields["tolerance"] ?? .integer(0), tolerance >= 0
    else { throw SavedSearchError.unsupportedFilter }
    return tolerance == 0 ? String(hz) : "\(hz)~\(tolerance)"
  }
}
