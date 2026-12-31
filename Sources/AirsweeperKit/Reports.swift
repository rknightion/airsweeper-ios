import Foundation

/// A London calendar date as returned by the viewer, independent of the phone's time zone.
public struct Day: Decodable, Sendable {
  public let date: String
  public let calendar: [String]
  public let from, to: Date
  public let built, refreshed: Date?
  public let loading: Bool
  public let history: Int
  public let state: String
  public let page: Summary?

  public struct Summary: Decodable, Sendable {
    public let recordings, incomplete: Int
    public let seconds: Double
    public let counts: Counts
    public let channels: [Channel]
    public let first: First
    public let conversations: [Group]
    public let matches: [Group]?
    public let devices: [Device]
    public let pictures: [Picture]
    public let bands, absent: [Band]
  }

  public struct Counts: Decodable, Sendable {
    public let call, message, signal, frame, positions: Int
  }
  public struct Channel: Decodable, Sendable {
    public let hz, items, past, pastDays, total: Int
    public let seconds, pastSeconds: Double
    public let rate, normal: Double?
  }
  public struct First: Decodable, Sendable {
    public let talkgroup, device, `protocol`, unknown: Sightings
  }
  public struct Sightings: Decodable, Sendable {
    public let total: Int
    public let items: [Sighting]
  }
  public struct Sighting: Decodable, Sendable {
    public let t: Date
    public let hz: Int?
    public let scheme, value, id, group, key, rec: String?
    public var link: ItemRef? {
      guard let key, let rec else { return nil }
      return ItemRef(key: key, recording: rec)
    }
  }
  public struct Group: Located, Decodable {
    public let key, rec: String
    public var recording: String { rec }
    public let t: Date
    public let hz, calls, speakers: Int
    public let seconds: Double
    public let most, longest: Bool
  }
  public struct Device: Decodable, Sendable {
    public let id, scheme, value: String
    public let reports, total: Int
  }
  public struct Picture: Located, Decodable {
    public let key, rec, source: String
    public var recording: String { rec }
    public let total: Int
  }
  public struct Band: Decodable, Sendable {
    public let low, high, total: Int
    public let seconds: Double
    public let heard: Int?
  }
}

/// Opening an alert does not mark it as seen.
public struct Alerts: Decodable, Sendable {
  public let loading, writable: Bool
  public let refreshed: Date?
  public let alerts: [Rule]

  public struct Rule: Decodable, Sendable, Identifiable {
    public let id: UUID
    public let name, when: String
    public let listed, enabled: Bool
    public let revision: String?
    public let snoozedUntil: Date?
    public let word: String?
    public let minutes: Int?
    public let group: UUID?
    public let filter: Filter
    public let unread, seen: Summary?
  }
  public struct Summary: Decodable, Sendable {
    public let marker: UUID
    public let count: Int
    public let items: [Example]
  }
  public struct Example: Located, Decodable {
    public let key, recording, kind: String
    public let t: Date
    public let freqHz: Int
    public let type: String?
    public let first: [String]
  }
}

public struct Catalogue: Decodable, Sendable {
  public let loading, writable: Bool
  public let refreshed: Date?
  public let entries: [Entry]

  public struct Entry: Identifiable, Decodable, Sendable {
    public let id, name, description: String
    public let type, category, reason, source, certainty: String?
    public let count: Int?
    public let bands, methods: [String]?
    public let measurements: [String: String]?
  }
}

extension Viewer {
  /// Omit the date for the latest recording day. Words narrow the matching conversations.
  public func day(date: String? = nil, words: String? = nil) async throws -> Day {
    try await json("/api/v1/day", ["date": date, "words": words])
  }

  public func alerts() async throws -> Alerts { try await json("/api/v1/alerts") }

  public func unreadAlerts() async throws -> Int {
    struct Count: Decodable { let unread: Int }
    let reply: Count = try await json("/api/v1/alerts/count")
    return reply.unread
  }

  public func catalogue() async throws -> Catalogue { try await json("/api/v1/catalogue") }

  /// Use a catalogue entry id, including the type prefix for a guide entry.
  public func entry(_ id: String) async throws -> Catalogue.Entry {
    guard !id.isEmpty, id != ".", id != "..", !id.contains("/") else {
      throw ViewerError.invalidRequest
    }
    return try await json("/api/v1/catalogue/" + id)
  }
}

extension Day {
  /// The picker uses UTC for the date label. Only the server defines the actual London interval.
  public var pickerDate: Date {
    (try? Date.ISO8601FormatStyle().parse(date + "T00:00:00Z")) ?? from
  }

  public static func dateLabel(_ date: Date) -> String {
    String(date.ISO8601Format().prefix(10))
  }

  public func search(kind: Kind? = nil, hz: Int? = nil) -> Search {
    var filter = Filter()
    filter.from = from
    filter.to = to
    filter.kinds = kind.map { [$0] }
    filter.frequencies = hz.map { [.exact(hz: $0)] }
    if kind == .frame { filter.routine = true }
    return Search(filter: filter)
  }
}

extension Alerts.Rule {
  public var condition: String {
    switch when {
    case "match": "Every match"
    case "identity": "New identity"
    case "group": "New talkgroup"
    case "protocol": "New protocol"
    case "rare": "Rare signal type"
    case "word": word.map { "Word or phrase “\($0)”" } ?? "Word or phrase"
    case "pause": minutes.map { "After \($0) minutes of silence" } ?? "After a pause"
    case "similar": "Similar unknown signals"
    default: when
    }
  }
}
