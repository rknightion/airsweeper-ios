import Foundation

/// Counts for one public identity, not for every identity with the same number.
public struct IdentityActivity: Decodable, Sendable {
  public let identity: Identity
  public let events: Int
  public let first, last: Date?
  public let kinds: [Total]
  public let met: [Contact]
  public let metCount: Int?
  public let loading: Bool
  public let state: String
  private let hourly: [[Int]]?

  public struct Total: Decodable, Sendable, Identifiable {
    public var id: String { kind }
    public let kind: String
    public let events: Int
  }

  public struct Contact: Decodable, Sendable {
    public let id, value: String
    public let name: String?
    public let events: Int
    public let sent, received, undirected: Int?

    public var display: String { name.map { "\($0) (\(value))" } ?? value }
  }

  /// Sum the seven UTC weekdays without folding the hours into the phone's time zone.
  /// Missing or malformed data is not a report of zero activity.
  public var hoursUTC: [Int]? {
    guard let hourly, hourly.count == 7, hourly.allSatisfy({ $0.count == 24 }) else { return nil }
    var counts = Array(repeating: 0, count: 24)
    for day in hourly {
      for (hour, count) in day.enumerated() {
        guard count >= 0, count <= Int.max - counts[hour] else { return nil }
        counts[hour] += count
      }
    }
    return counts
  }

  public var callSearch: Search? {
    guard let id = identity.id, !id.isEmpty else { return nil }
    var filter = Filter()
    filter.identities = [.id(id)]
    filter.kinds = [.call]
    return Search(filter: filter)
  }
}

public struct NameSuggestions: Decodable, Sendable {
  public let writable: Bool
  public let suggestions: [Suggestion]

  public struct Suggestion: Decodable, Sendable {
    public let subject: String
    public let candidates: [Candidate]?
  }

  public struct Candidate: Decodable, Sendable, Identifiable {
    public let id: UUID
    public let name: String?
    public let source: String
    public let contextOnly: Bool
    public let `for`, against: [String]

    public var canAccept: Bool { !contextOnly && name?.isEmpty == false }
  }
}

public enum SuggestionAction: String, Encodable, Sendable { case accept, refuse }

public enum SuggestionOutcome: Decodable, Sendable {
  case accepted(Change)
  case refused

  private enum CodingKeys: CodingKey { case refused }

  public init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    if try fields.decodeIfPresent(Bool.self, forKey: .refused) == true {
      self = .refused
    } else {
      self = .accepted(try Change(from: decoder))
    }
  }
}

extension Viewer {
  /// Use an exact public id supplied by the viewer. Do not build one from a displayed number.
  public func identityActivity(_ id: String) async throws -> IdentityActivity {
    guard !id.isEmpty else { throw ViewerError.invalidRequest }
    return try await json("/api/v1/identities/one", ["id": id])
  }

  /// On an older viewer or one without suggestion tables, only this feature is unavailable.
  public func nameSuggestions(for subject: String) async throws -> NameSuggestions? {
    guard !subject.isEmpty else { throw ViewerError.invalidRequest }
    do {
      return try await json("/api/v1/edits/suggestions", ["subject": subject])
    } catch ViewerError.http(404, _) {
      return nil
    } catch ViewerError.http(503, let problem) where problem?.code == "not_migrated" {
      return nil
    }
  }

  /// This route does not cache write receipts. Reload the candidates after an uncertain reply;
  /// do not replay the decision. The shared JSON transport supplies the write Origin.
  public func decideNameSuggestion(_ id: UUID, _ action: SuggestionAction) async throws
    -> SuggestionOutcome
  {
    struct Decision: Encodable { let action: SuggestionAction }
    return try await json(
      "/api/v1/edits/suggestions/" + id.uuidString.lowercased(),
      body: JSONEncoder().encode(Decision(action: action)), idempotencyKey: UUID())
  }
}
