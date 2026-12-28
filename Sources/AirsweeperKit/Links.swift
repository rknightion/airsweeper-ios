import Foundation

/// A link can become ambiguous when another recording has the same key.
public enum LinkStatus: Decodable, Sendable, Equatable {
  case current(ItemRef)
  case moved(ItemRef)
  case gone
  case ambiguous([ItemRef], more: Bool)

  enum CodingKeys: CodingKey { case status, candidates, more }

  public init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    switch try fields.decode(String.self, forKey: .status) {
    case "current": self = .current(try ItemRef(from: decoder))
    case "moved": self = .moved(try ItemRef(from: decoder))
    case "gone": self = .gone
    case "ambiguous":
      self = .ambiguous(
        try fields.decode([ItemRef].self, forKey: .candidates),
        more: try fields.decode(Bool.self, forKey: .more))
    default: throw ViewerError.unexpectedReply
    }
  }
}

extension Viewer {
  /// A read-only POST. Preserve input order and repeats across the viewer's 200-link batches.
  public func resolve(_ links: [ItemRef]) async throws -> [LinkStatus] {
    struct Reply: Decodable { let items: [LinkStatus] }
    var answers: [LinkStatus] = []
    for start in stride(from: 0, to: links.count, by: 200) {
      let batch = Array(links[start...].prefix(200))
      for link in batch { _ = try link.path() }
      let reply: Reply = try await json(
        "/api/v1/items/resolve", body: JSONEncoder().encode(["items": batch]))
      guard reply.items.count == batch.count else { throw ViewerError.unexpectedReply }
      answers += reply.items
    }
    return answers
  }
}

/// The only offline metadata saved with a link. Keep the existing preferences format.
public struct Bookmark: Codable, Identifiable, Sendable {
  public let id: ItemRef
  public let type: String
  public let savedAt: Date

  public init(id: ItemRef, type: String, savedAt: Date = Date()) {
    self.id = id
    self.type = type
    self.savedAt = savedAt
  }

  /// Apply moves to links still saved, keeping the newest bookmark if two converge.
  public static func updated(_ saved: [Bookmark], moves: [ItemRef: ItemRef]) -> [Bookmark] {
    var seen = Set<ItemRef>()
    return saved.compactMap { bookmark in
      let current = moves[bookmark.id] ?? bookmark.id
      guard seen.insert(current).inserted else { return nil }
      return Bookmark(id: current, type: bookmark.type, savedAt: bookmark.savedAt)
    }
  }
}
