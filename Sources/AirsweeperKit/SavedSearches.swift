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
