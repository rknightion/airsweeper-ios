import Foundation

/// The three message lists share the viewer's cursor and disclosure rules.
public enum MessageSection: String, CaseIterable, Sendable {
  case messages, pages, reports

  public var title: String {
    switch self {
    case .messages: "Messages"
    case .pages: "Pages without text"
    case .reports: "Protocol reports"
    }
  }
}

public struct MessageRow: Located, Decodable {
  private let hit: Hit
  private let report: String?
  public var key: String { hit.key }
  public var recording: String { hit.recording }
  public var title: String { hit.title }
  public var time: Date { hit.t }
  public var frequency: Int { hit.freqHz }
  public var checked: Check { hit.checked }
  public var encrypted: Bool { hit.encrypted || hit.payloadState == "encrypted" }
  public var identities: [Identity] { encrypted ? [] : hit.identities }

  private enum Keys: CodingKey { case report }

  public init(from decoder: Decoder) throws {
    hit = try Hit(from: decoder)
    report = try decoder.container(keyedBy: Keys.self).decodeIfPresent(String.self, forKey: .report)
  }

  // Never turn a withholding decision into a preview, even on an inconsistent reply.
  public var text: String? {
    guard !encrypted, hit.textState == nil || hit.textState == "available",
      let text = hit.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    return text
  }
  public var summary: String? {
    guard !encrypted, hit.textState != "hidden", let report, !report.isEmpty else { return nil }
    return report
  }
  public var textStatus: String {
    if encrypted || hit.textState == "hidden" { return "Withheld" }
    if text != nil { return "Available" }
    switch hit.textState {
    case "absent": return "Not available"
    case nil: return "Not reported"
    default: return "Unknown"
    }
  }
  public var payloadStatus: String {
    if encrypted { return "Encrypted" }
    switch hit.payloadState {
    case "complete": return "Complete"
    case "incomplete": return "Incomplete"
    case nil: return "Not reported"
    default: return "Unknown"
    }
  }
  public var checkStatus: String {
    switch hit.checked {
    case .passed: hit.payloadState == "incomplete" ? "Header check passed" : "Check passed"
    case .failed: "Check failed"
    case .none: "No check"
    }
  }
}

/// Keep the selected list and date bounds together with its continuation.
public struct MessagesList: Sendable {
  public let query: Search
  public private(set) var rows: [MessageRow] = []
  public private(set) var page: Page<MessageRow>?

  public init(
    _ section: MessageSection, from: Date, to: Date, checkedAndClear: Bool = false, limit: Int = 50
  ) {
    var filter = Filter()
    filter.from = from
    filter.to = to
    switch section {
    case .messages: filter.messageGroup = .messages
    case .pages: filter.messageGroup = .pages
    case .reports: filter.messageGroup = .reports
    }
    if checkedAndClear {
      // In the viewer these predicates are exactly checked_clear, and older releases know both.
      filter.checks = [.passed]
      filter.encrypted = false
    }
    query = Search(filter: filter, limit: limit)
  }

  public func next(using viewer: Viewer) async throws -> Self {
    if let page, page.after == nil { return self }
    let reply: Page<MessageRow> = try await viewer.json("/api/v1/messages", query.page(page?.after))
    var result = self
    var seen = Set(rows.map(\.id))
    result.rows += reply.items.filter { seen.insert($0.id).inserted }
    result.page = reply
    return result
  }
}
