import AirsweeperKit
import Testing

/// Run after reportsAndLinks has checked that opening an example is read-only. The disposable
/// fixture has one shared inbox, so an independent, parallel test would race that assertion.
func checkAlertActions(_ viewer: Viewer) async throws {
  #expect(try await viewer.unreadAlerts() == 1)
  let inbox = try await viewer.alerts()
  let rule = try #require(inbox.alerts.first { $0.enabled && $0.unread != nil })
  let displayedRevision = try #require(rule.revision)
  let marker = try #require(rule.unread?.marker)
  try await viewer.snoozeAlert(rule, minutes: 60)
  do {
    try await viewer.snoozeAlert(rule, minutes: 0)
    Issue.record("A stale revision ended the snooze")
  } catch ViewerError.http(409, let problem) {
    #expect(problem?.code == "stale_preview")
  }
  let supportsGuardedTurnOff: Bool
  do {
    try await viewer.turnOffAlert(rule)
    Issue.record("A stale revision turned off the alert")
    supportsGuardedTurnOff = true
  } catch ViewerError.http(409, let problem) {
    #expect(problem?.code == "stale_preview")
    supportsGuardedTurnOff = true
  } catch AlertActionError.turnOffRequiresUpdate {
    supportsGuardedTurnOff = false
  }
  let updated = try #require(try await viewer.alerts().alerts.first { $0.id == rule.id })
  try #require(updated.enabled)
  #expect(updated.snoozedUntil != nil)
  #expect(updated.revision != displayedRevision)
  #expect(updated.unread?.marker == marker)
  #expect(try await viewer.unreadAlerts() == 1)
  try await viewer.markAlertSeen(updated)
  #expect(try await viewer.unreadAlerts() == 0)
  let cleared = try #require(try await viewer.alerts().alerts.first { $0.id == rule.id })
  #expect(cleared.unread == nil)
  #expect(cleared.seen?.marker == marker)
  if supportsGuardedTurnOff {
    try await viewer.turnOffAlert(cleared)
    let stopped = try #require(try await viewer.alerts().alerts.first { $0.id == rule.id })
    #expect(!stopped.enabled)
    #expect(stopped.seen?.marker == marker)
    print("Viewer contract: guarded turn-off checked")
  } else {
    print("Viewer contract: older Viewer rejected guarded turn-off; alert remained enabled")
  }
}
