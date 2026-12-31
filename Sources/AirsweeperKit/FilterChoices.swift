import Foundation

/// The displayed name is not necessarily the value sent in a filter.
public struct FilterChoice: Sendable, Hashable, Identifiable {
  public let id, title: String
  public let detail: String?

  public init(_ id: String, title: String? = nil, detail: String? = nil) {
    self.id = id
    self.title = title ?? id
    self.detail = detail
  }
}

public enum CallIdentityKind: String, Sendable { case talkgroup, radio }

public struct SearchFilterChoices: Decodable, Sendable {
  public struct SignalType: Decodable, Sendable {
    public let type, title: String
    public var choice: FilterChoice { FilterChoice(type, title: title) }
  }

  public struct Receiver: Decodable, Sendable {
    public let receiver: String
    public var choice: FilterChoice { FilterChoice(receiver) }
  }

  public let types: [SignalType]
  public let receivers: [Receiver]
}

public struct CallFilterChoices: Decodable, Sendable {
  public struct Identity: Decodable, Sendable {
    public let id, value, scheme: String
    public let name: String?

    public var choice: FilterChoice {
      FilterChoice(id, title: name ?? value, detail: name == nil ? scheme : "\(value) · \(scheme)")
    }
  }

  public let types: [SearchFilterChoices.SignalType]?
  public let talkgroups, radios: [Identity]?
  public let loading: Bool

  public func identities(_ kind: CallIdentityKind) -> [FilterChoice] {
    ((kind == .talkgroup ? talkgroups : radios) ?? []).map(\.choice)
  }
}

extension Viewer {
  public func searchFilterChoices() async throws -> SearchFilterChoices {
    try await json("/api/v1/search/choices")
  }

  /// Omit the lookup for both initial identity lists and the types. A lookup searches one list.
  public func callFilterChoices(_ kind: CallIdentityKind? = nil, matching text: String = "")
    async throws -> CallFilterChoices
  {
    let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard term.unicodeScalars.count <= 500, !term.contains("\0") else {
      throw ViewerError.invalidRequest
    }
    let query = kind.flatMap { term.isEmpty ? nil : [$0.rawValue: Optional(term)] } ?? [:]
    return try await json("/api/v1/calls/choices", query)
  }

  public func filterTagChoices() async throws -> [FilterChoice] {
    struct Reply: Decodable {
      struct Tag: Decodable { let name: String }
      let tags: [Tag]
    }
    let reply: Reply = try await json("/api/v1/edits/tags")
    return reply.tags.map { FilterChoice($0.name) }
  }
}
