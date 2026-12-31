import Foundation

public struct FollowedSearch: Decodable, Identifiable, Sendable {
  public let id: UUID
  public let name: String
}

public struct FollowReport: Decodable, Sendable {
  public let name, marker: String
  public let marked: Date?
  public let unseenCalls, audibleCalls: Int
  public let loading: Bool
  public let queue: [QueueEntry]
  public let items: [Preview]

  public struct QueueEntry: Decodable, Located {
    public let key, recording: String
    enum CodingKeys: String, CodingKey {
      case key
      case recording = "rec"
    }
  }

  public struct Preview: Decodable, Located {
    public let key, recording, kind: String
    public let t: Date
    public let late: Bool
    enum CodingKeys: String, CodingKey {
      case key
      case recording = "rec"
      case kind, t, late
    }
  }
}

extension Viewer {
  private static let followsPath = "/api/v1/follows"

  public func followedSearches() async throws -> [FollowedSearch] {
    struct Reply: Decodable { let follows: [FollowedSearch] }
    let reply: Reply = try await json(Self.followsPath)
    return reply.follows
  }

  /// Following keeps its own copy of the current filters, independent of the saved search.
  public func follow(_ search: SavedSearch) async throws -> UUID {
    struct Reply: Decodable { let id: UUID }
    // Sort does not affect membership. Do not require newer sort support just to follow.
    let query = try SavedSearchAddress(filters: search.filters).search()
    var body = try query.parameters().compactMapValues { $0 }
    body["name"] = search.name
    let reply: Reply = try await sharedSearchWrite("POST", Self.followsPath, body)
    return reply.id
  }

  public func followReport(_ id: UUID) async throws -> FollowReport {
    try await json(Self.followPath(id))
  }

  /// Page the queue within the displayed snapshot, never across a concurrent mark or load.
  public func followQueue(_ id: UUID, after offset: Int, marker: String) async throws
    -> FollowReport
  {
    guard offset > 0, !marker.isEmpty else { throw ViewerError.invalidRequest }
    return try await json(Self.followPath(id), ["queue_offset": String(offset), "marker": marker])
  }

  /// Mark only the snapshot shown. The viewer returns 409 if the snapshot is stale.
  public func markFollowSeen(_ id: UUID, marker: String) async throws -> Date {
    struct Reply: Decodable { let marked: Date }
    guard !marker.isEmpty else { throw ViewerError.invalidRequest }
    let reply: Reply = try await sharedSearchWrite(
      "POST", Self.followPath(id) + "/seen", ["marker": marker])
    return reply.marked
  }

  private static func followPath(_ id: UUID) -> String {
    followsPath + "/" + id.uuidString.lowercased()
  }
}
