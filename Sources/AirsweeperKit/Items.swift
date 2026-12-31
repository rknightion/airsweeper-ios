import Foundation

/// A key alone may describe receptions in several recordings.
public struct ItemRef: Codable, Hashable, Sendable {
  public let key, recording: String

  public init(key: String, recording: String) {
    self.key = key
    self.recording = recording
  }

  func path(_ suffix: String = "") throws -> String {
    let hex = "0123456789abcdef".utf8
    guard [32, 64].contains(key.utf8.count), recording.utf8.count == 32,
      key.utf8.allSatisfy(hex.contains), recording.utf8.allSatisfy(hex.contains)
    else { throw ViewerError.invalidRequest }
    return "/api/v1/items/" + key + suffix
  }
}

public protocol Located: Identifiable, Sendable where ID == ItemRef {
  var key: String { get }
  var recording: String { get }
}

extension Located {
  public var id: ItemRef { ItemRef(key: key, recording: recording) }
}

public enum Kind: String, Codable, Sendable, CaseIterable { case message, frame, call, signal }
public enum Check: String, Codable, Sendable { case passed, failed, none }

public struct Identity: Decodable, Sendable {
  public let id: String?
  public let value: String
  public let name, role, scheme: String?
}

/// Search and message previews may omit the text, even on a successful reply.
public struct Hit: Located, Decodable {
  public let key, recording, title, type: String
  public let kind: Kind
  public let t: Date
  public let freqHz: Int
  public let seconds, snrDb: Double?
  public let encrypted: Bool
  public let checked: Check
  public let sound: Bool?
  public let unconfirmed: Bool?
  public let text, receiver, frameType, textState, payloadState: String?
  public let transcript: String?
  public let tags: [String]
  public let identities: [Identity]
}

extension Hit {
  public var transcriptLabel: String {
    if encrypted { return "Encrypted" }
    switch transcript {
    case "waiting": return "Waiting for transcription"
    case "no_speech": return "No speech"
    case "failed": return "Transcription failed"
    case "not_allowed": return "Transcription not allowed"
    case "done":
      if let text, !text.isEmpty { return text }
      return "Transcribed"
    default: return text ?? "Transcript state unavailable"
    }
  }
}

/// A decoder can supply a scalar, a group of fields or a reason for withholding the value.
public struct Part: Decodable, Sendable {
  public let label, name: String
  public let value: Value?
  public let hidden, unit, says, find: String?
  public let `as`: String?
  public let parts: [Part]?
}

/// Present only when the viewer marked the decoded fields as unverified.
public struct PartialDecode: Decodable, Sendable {
  public let reason: String
  public let corrected: Int?
  public let fields: [String]?
}

public struct Item: Located, Decodable {
  public let key, recording, type: String
  public let moved, encrypted: Bool
  public let unconfirmed: Bool?
  public let partialDecode: PartialDecode?
  public let reason: String?
  public let kind: Kind
  public let texts: [TextPart]
  public let transcripts: [Transcript]
  public let identities: [Identity]
  public let heard, call, readings, signal, fields, source: [Part]
  public let corrections: [Correction]
  public let position, setup: [Part]
  public let runs: [[Part]]
  public let raw: String?
  public let checks: Checks
  public let copies: [Copy]

  /// The catalogue id uses the viewer's type value, not the display name in `type`.
  public var guideID: String? {
    for part in source where part.name == "type" && part.hidden == nil {
      if case .string(let name) = part.value, !name.isEmpty { return "type:" + name }
    }
    return nil
  }

  public struct Checks: Decodable, Sendable {
    public let payload, corrected, certainty, other: [Part]
  }

  public struct Copy: Located, Decodable {
    public let key, recording: String
    public let freqHz: Int
    public let snrDb: Double?
    public let tags: [String]
    public let note, favourite: Bool
  }

  public struct TextPart: Decodable, Sendable {
    public let part: String
    public let text, hidden: String?
  }

  public struct Correction: Decodable, Sendable {
    public let field, label: String
    public let original, corrected: Value
    public let at: Date
  }
}

public struct Transcript: Decodable, Sendable {
  public let state: String
  public let text, model, language, failure: String?
  public let segments: [Segment]?

  public struct Segment: Decodable, Sendable {
    public let start, end: Double
    public let text: String
    public let confidence: Double?
  }
}

/// Opens at the first matching call. Membership can change as the viewer loads new calls.
public struct ConversationCard: Located, Decodable {
  public let key, recording, title, type: String
  public let start: Date
  public let seconds: Double
  /// Total matching call duration used for ranking, not the conversation's elapsed span.
  public let matchingSeconds: Double?
  public let calls, matching, freqHz: Int
  public let encrypted, someEncrypted, sound: Bool
  public let speakers: [Identity]
  public let to: Identity?
  public let firstWords: String?
  public let transcribed: Int?
  public let members: [ItemRef]
  public let tags: [String]
  public let moreSpeakers: Int
  public let found: Match?
  public struct Match: Decodable, Sendable { public let text: String }
}

public struct Conversation: Decodable, Sendable {
  public let kind: Kind
  public let key, recording: String
  public let calls: [Call]
  public let from, to: Date?
  public let earlier, later, copies, total: Int?
  public let start, end: Date?
  public let grouping: Grouping?

  public struct Grouping: Decodable, Sendable {
    public let reason: String
    public let uncertain: Bool
    public let version: Int
    public let limitSeconds: Double?
  }
}

public struct Call: Located, Decodable {
  public let key, recording, title, status, audio: String
  public let t: Date
  public let seconds: Double?
  public let freqHz: Int
  public let encrypted: Bool
  public let receiver, copyOf, type: String?
  public let slot, colour: Int?
  public let transcript: Transcript
  public let speaker, to: Identity?
}

public enum Side: String, Sendable { case around, before, after }

/// Both detail routes can ask for a recording, even when resolving an older link.
private struct Resolution<Detail: Decodable>: Decodable {
  let value: Detail?
  let choices: [ItemRef]
  enum CodingKeys: CodingKey { case several, items }

  init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    if try fields.decode(Bool.self, forKey: .several) {
      value = nil
      choices = try fields.decode([ItemRef].self, forKey: .items)
    } else {
      value = try Detail(from: decoder)
      choices = []
    }
  }

  func resolved() throws -> Detail {
    guard let value else { throw ViewerError.several(choices) }
    return value
  }
}

extension Viewer {
  /// Use the returned item's id for further requests when an old link has moved.
  public func item(_ id: ItemRef) async throws -> Item {
    let reply: Resolution<Item> = try await json(id.path(), ["recording": id.recording])
    return try reply.resolved()
  }

  /// Request more calls using the first or last call of the current window as the new anchor.
  public func conversation(_ id: ItemRef, side: Side = .around, query: Search = Search())
    async throws -> Conversation
  {
    var parameters = try query.parameters()
    parameters["recording"] = id.recording
    parameters["side"] = side.rawValue
    let reply: Resolution<Conversation> = try await json(id.path("/conversation"), parameters)
    return try reply.resolved()
  }
}
