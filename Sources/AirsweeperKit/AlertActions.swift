import Foundation

extension Alerts {
  public var unreadCount: Int { alerts.filter { $0.enabled && $0.unread != nil }.count }
}

public enum AlertActionError: LocalizedError, Sendable {
  case turnOffRequiresUpdate

  public var errorDescription: String? {
    "Update the viewer to turn off alerts in the app."
  }
}

extension Viewer {
  /// Acknowledge only the unread summary that was displayed. This never changes the rule.
  public func markAlertSeen(_ rule: Alerts.Rule) async throws {
    guard rule.enabled, let marker = rule.unread?.marker else { throw ViewerError.invalidRequest }
    struct Body: Encodable { let marker: String }
    try await alertAction(rule.id, "seen", body: Body(marker: marker.uuidString.lowercased()))
  }

  /// Silence future matches without clearing the unread summary. Zero ends a snooze.
  public func snoozeAlert(_ rule: Alerts.Rule, minutes: Int) async throws {
    guard rule.enabled, let revision = rule.revision, (0...525_600).contains(minutes) else {
      throw ViewerError.invalidRequest
    }
    struct Body: Encodable {
      let revision: String
      let minutes: Int
    }
    try await alertAction(rule.id, "snooze", body: Body(revision: revision, minutes: minutes))
  }

  /// Turn off only the displayed revision. Older viewers must never receive an unchecked write.
  public func turnOffAlert(_ rule: Alerts.Rule) async throws {
    guard rule.enabled, let revision = rule.revision else { throw ViewerError.invalidRequest }
    struct Body: Encodable { let revision: String }
    do {
      try await alertAction(rule.id, "off-if-current", body: Body(revision: revision))
    } catch ViewerError.http(let status, _) where status == 404 || status == 405 {
      throw AlertActionError.turnOffRequiresUpdate
    }
  }

  private func alertAction(_ id: UUID, _ action: String, body: some Encodable) async throws {
    do {
      let _: [String: Value] = try await json(
        "/api/v1/alerts/\(id.uuidString.lowercased())/\(action)", body: JSONEncoder().encode(body))
    } catch ViewerError.offline, ViewerError.timedOut, ViewerError.network(_),
      ViewerError.unexpectedReply
    {
      // These routes are not journalled. Read back the inbox; never replay a lost reply.
      throw ViewerError.writeUnconfirmed
    }
  }
}
