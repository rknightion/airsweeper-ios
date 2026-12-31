import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

public struct SavedSearch: Codable, Identifiable, Sendable {
  public let id: UUID
  public let name: String
  public let filters: [String: [String]]
  public let sort: String?

  public var address: SavedSearchAddress { SavedSearchAddress(filters: filters, sort: sort) }
}

public enum SavedSearchRenameError: LocalizedError, Equatable, Sendable {
  case viewerUpdateRequired, missing

  public var errorDescription: String? {
    switch self {
    case .viewerUpdateRequired: "Update the viewer to rename saved searches."
    case .missing: "This saved search is no longer on the viewer."
    }
  }
}

extension Viewer {
  private static let savedSearchPath = "/api/v1/edits/saved-searches"

  public func savedSearches() async throws -> [SavedSearch] {
    struct Reply: Decodable { let searches: [SavedSearch] }
    let reply: Reply = try await json(Self.savedSearchPath)
    return reply.searches
  }

  public func savedSearch(_ id: UUID) async throws -> SavedSearch {
    try await json(Self.savedSearchPath + "/" + id.uuidString.lowercased())
  }

  public func saveSearch(named name: String, address: SavedSearchAddress) async throws
    -> SavedSearch
  {
    struct Draft: Encodable {
      let name: String
      let filters: [String: [String]]
      let sort: String?
    }
    struct Reply: Decodable { let saved: SavedSearch }
    let reply: Reply = try await sharedSearchWrite(
      "POST", Self.savedSearchPath,
      Draft(name: name, filters: address.filters, sort: address.sort))
    return reply.saved
  }

  /// Rename the displayed version in place, including if its filters or order are newer than the app.
  public func renameSearch(_ displayed: SavedSearch, named name: String) async throws -> SavedSearch
  {
    struct Draft: Encodable {
      let name: String
      let previous: Previous
    }
    struct Previous: Encodable {
      let saved: SavedSearch
      enum CodingKeys: CodingKey { case id, name, filters, sort }

      func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(saved.id.uuidString.lowercased(), forKey: .id)
        try fields.encode(saved.name, forKey: .name)
        try fields.encode(saved.filters, forKey: .filters)
        try fields.encode(saved.sort, forKey: .sort)
      }
    }
    struct Reply: Decodable { let saved: SavedSearch }
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name.unicodeScalars.count <= 120 else { throw ViewerError.invalidRequest }
    let reply: Reply
    do {
      reply = try await sharedSearchWrite(
        "POST", Self.savedSearchPath + "/" + displayed.id.uuidString.lowercased() + "/rename",
        Draft(name: name, previous: Previous(saved: displayed)))
    } catch ViewerError.http(404, let problem) {
      switch problem?.code {
      case "no_saved_search": throw SavedSearchRenameError.missing
      case nil, "not_found": throw SavedSearchRenameError.viewerUpdateRequired
      default: throw ViewerError.http(404, problem)
      }
    } catch ViewerError.http(405, _) {
      throw SavedSearchRenameError.viewerUpdateRequired
    } catch ViewerError.http(let status, _) where (500...599).contains(status) {
      throw ViewerError.writeUnconfirmed
    }
    let saved = reply.saved
    guard saved.id == displayed.id, saved.address == displayed.address, saved.name == name else {
      throw ViewerError.writeUnconfirmed
    }
    return saved
  }

  /// Compare the complete displayed value on the server. Do not retry a conflict as a new delete.
  public func deleteSearch(_ displayed: SavedSearch) async throws {
    let _: Change = try await sharedSearchWrite(
      "DELETE", Self.savedSearchPath + "/" + displayed.id.uuidString.lowercased(), displayed)
  }

  // These routes have no idempotency receipt. Do not repeat a write after an ambiguous failure.
  func sharedSearchWrite<T: Decodable>(
    _ method: String, _ path: String, _ body: some Encodable
  ) async throws -> T {
    var request = URLRequest(url: try server.endpoint(path))
    request.httpMethod = method
    request.httpBody = try JSONEncoder().encode(body)
    for (header, value) in [
      "Accept": "application/json", "Content-Type": "application/json",
      "Origin": server.url.absoluteString,
    ] { request.setValue(value, forHTTPHeaderField: header) }
    do {
      let (data, _) = try await send(request, editing: true)
      guard let reply: T = try? Self.decode(data) else { throw ViewerError.writeUnconfirmed }
      return reply
    } catch ViewerError.unexpectedReply {
      throw ViewerError.writeUnconfirmed
    } catch ViewerError.http(let status, nil) where (500...599).contains(status) {
      // A gateway can lose the reply after the viewer committed the write.
      throw ViewerError.writeUnconfirmed
    }
  }
}
