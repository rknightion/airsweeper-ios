import Foundation

public struct Edits: Decodable, Sendable {
  public let available: Bool
  public let writable, favourite: Bool?
  public let note: String?
  public let tags: [Tag]?

  public struct Tag: Decodable, Sendable {
    public let id: UUID
    public let name: String
    public let manual, automatic: Bool
  }
}

/// Supply the previously displayed value for guarded edits. A nil note or name removes it.
public enum Edit: Encodable, Sendable {
  case note(ItemRef, was: String?, value: String?)
  case favourite(ItemRef, Bool)
  case tag(ItemRef, name: String, enabled: Bool)
  case correction(ItemRef, field: String, was: Value, value: Value)
  case name(identity: String, was: String?, value: String?)
  case groupName(group: UUID, was: String?, value: String?)
  case signalGroup(ItemRef, group: UUID?)

  enum CodingKeys: CodingKey { case items, kind, value, was, subject, tag }

  public func encode(to encoder: Encoder) throws {
    var fields = encoder.container(keyedBy: CodingKeys.self)
    func item(_ id: ItemRef, _ kind: String) throws {
      try fields.encode([id], forKey: .items)
      try fields.encode(kind, forKey: .kind)
    }
    switch self {
    case .note(let id, let was, let value):
      try item(id, "note")
      try fields.encode(was, forKey: .was)
      try fields.encode(value, forKey: .value)
    case .favourite(let id, let enabled):
      try item(id, "favourite")
      try fields.encode(enabled ? true : nil, forKey: .value)
    case .tag(let id, let name, let enabled):
      try item(id, "tag")
      try fields.encode(name, forKey: .tag)
      try fields.encode(enabled ? true : nil, forKey: .value)
    case .correction(let id, let field, let was, let value):
      try item(id, "correction")
      try fields.encode(field, forKey: .subject)
      try fields.encode(was, forKey: .was)
      try fields.encode(value, forKey: .value)
    case .name(let identity, let was, let value):
      try fields.encode("name", forKey: .kind)
      try fields.encode(identity, forKey: .subject)
      try fields.encode(was, forKey: .was)
      try fields.encode(value, forKey: .value)
    case .groupName(let group, let was, let value):
      try fields.encode("group_name", forKey: .kind)
      try fields.encode(group.uuidString.lowercased(), forKey: .subject)
      try fields.encode(was, forKey: .was)
      try fields.encode(value, forKey: .value)
    case .signalGroup(let id, let group):
      try item(id, "signal_group")
      try fields.encode(group?.uuidString.lowercased(), forKey: .value)
    }
  }
}

public struct History: Decodable, Sendable {
  public let changes: [Change]
  public let after: UUID?
}

/// History entries omit the per-item results. Fetch a single change for those.
public struct Change: Decodable, Sendable, Identifiable {
  public let id: UUID
  public let at: Date
  public let summary, source: String
  public let counts: Counts
  public let job: UUID?
  public let retry: Bool?
  public let changes: [Outcome]?
  public let failures: [Failure]?

  public struct Counts: Decodable, Sendable {
    public let total, done, unchanged, undone, held, failed: Int
  }
  public struct Outcome: Decodable, Sendable {
    public let item: ItemRef?
    public let kind, subject, result: String
    public let before, after: Value
    public let problem: String?
  }
  public struct Failure: Decodable, Sendable {
    public let key, recording, problem: String
    public let current: Value
  }
}

/// Large undo and redo requests can be accepted for later processing.
public enum ChangeResult: Decodable, Sendable {
  case completed(Change)
  case queued(id: UUID, job: UUID)

  enum CodingKeys: CodingKey { case counts, id, job }

  public init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    if fields.contains(.counts) {
      self = .completed(try Change(from: decoder))
    } else {
      self = .queued(
        id: try fields.decode(UUID.self, forKey: .id),
        job: try fields.decode(UUID.self, forKey: .job))
    }
  }
}

public struct Job: Decodable, Sendable {
  public let id: UUID
  public let state, kind: String
  public let progress: Int
  public let total: Int?
  public let error: String?
}

extension Viewer {
  public func edits(_ id: ItemRef) async throws -> Edits {
    _ = try id.path()
    return try await json("/api/v1/edits/items/" + id.key, ["recording": id.recording])
  }

  /// On HTTP 409 inspect the problem's current and yours before offering to save again.
  public func save(_ edit: Edit, idempotencyKey: UUID = UUID()) async throws -> Change {
    try await json(
      "/api/v1/changes", body: JSONEncoder().encode(edit), idempotencyKey: idempotencyKey)
  }

  public func history(after: UUID? = nil) async throws -> History {
    try await json("/api/v1/changes", ["after": after?.uuidString.lowercased()])
  }

  public func change(_ id: UUID, skip: Int = 0, failureSkip: Int = 0) async throws -> Change {
    try await json(
      "/api/v1/changes/" + id.uuidString.lowercased(),
      ["skip": String(skip), "failure_skip": String(failureSkip)])
  }

  public func undo(_ id: UUID, idempotencyKey: UUID = UUID()) async throws -> ChangeResult {
    try await json(
      "/api/v1/changes/\(id.uuidString.lowercased())/undo", body: Data("{}".utf8),
      idempotencyKey: idempotencyKey)
  }

  public func redo(_ id: UUID, idempotencyKey: UUID = UUID()) async throws -> ChangeResult {
    try await json(
      "/api/v1/changes/\(id.uuidString.lowercased())/redo", body: Data("{}".utf8),
      idempotencyKey: idempotencyKey)
  }

  public func job(_ id: UUID) async throws -> Job {
    try await json("/api/v1/jobs/" + id.uuidString.lowercased())
  }
}
