import Foundation

public struct RecentEdits: Decodable, Sendable {
  public let changes: [Entry]
  public let after: UUID?

  public struct Entry: Decodable, Sendable, Identifiable {
    public let change: Change
    public let kind, tag: String?
    public var id: UUID { change.id }

    public var canUndo: Bool {
      change.source == "hand" && change.counts.done > 0
        && ["note", "favourite", "tag", "name", "correction"].contains(kind ?? "")
    }

    private enum CodingKeys: CodingKey { case edit }
    private struct EditInfo: Decodable { let kind, tag: String? }

    public init(from decoder: Decoder) throws {
      change = try Change(from: decoder)
      let fields = try decoder.container(keyedBy: CodingKeys.self)
      let edit = try fields.decodeIfPresent(EditInfo.self, forKey: .edit)
      kind = edit?.kind
      tag = edit?.tag
    }
  }
}

extension Viewer {
  public func recentEdits(after: UUID? = nil) async throws -> RecentEdits {
    try await json("/api/v1/changes", ["after": after?.uuidString.lowercased()])
  }
}

extension Item {
  /// The automatic text is not the `was` value. The guard compares the saved correction slot.
  public var transcriptEdit: TranscriptEdit? {
    guard kind == .call, !encrypted,
      let original = transcripts.first(where: { $0.state == "done" && $0.text?.isEmpty == false })?
        .text, original != "It names a stored file."
    else { return nil }
    let saved: String?
    if let correction = corrections.first(where: { $0.field == "transcript" }) {
      guard case .string(let text) = correction.corrected, text != "It names a stored file."
      else { return nil }
      saved = text
    } else {
      saved = nil
    }
    return TranscriptEdit(item: id, original: original, saved: saved)
  }
}

public struct TranscriptEdit: Sendable {
  public let item: ItemRef
  public let original: String
  public let saved: String?

  public func correction(to value: String?) -> Edit {
    .correction(
      item, field: "transcript", was: saved.map(Value.string) ?? .null,
      value: value.map(Value.string) ?? .null)
  }
}

extension Identity {
  public enum NameRole: String, Sendable { case radio, talkgroup }

  /// The UI edits names on public identity IDs, not links to entities or unclassified signals.
  public var nameRole: NameRole? {
    guard let id, !id.isEmpty, let scheme else { return nil }
    if scheme.hasSuffix("-radio") { return .radio }
    if scheme.hasSuffix("-group") { return .talkgroup }
    return nil
  }
}
