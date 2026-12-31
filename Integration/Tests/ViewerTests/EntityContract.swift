import AirsweeperKit
import Foundation
import Testing

@Test func entitiesAcrossViewerReports() async throws {
  let address = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_TEST_VIEWER"])
  let server = try Server(address)
  let host = try #require(server.url.host)
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  let viewer = Viewer(server: server)

  let radioID = "dmr-radio::EX-101"
  let groupID = "dmr-group::EX-TG8"
  let radio = try await viewer.identityActivity(radioID)
  #expect(radio.identity.id == radioID && radio.state == "exact" && radio.events == 34)
  let hours = try #require(radio.hoursUTC)
  #expect(hours.count == 24 && hours.reduce(0, +) == radio.events)
  let contact = try #require(radio.met.first { $0.id == groupID })
  #expect(contact.events == 34 && contact.sent == 34)
  let group = try await viewer.identityActivity(contact.id)
  #expect(group.identity.id == groupID && group.met.contains { $0.id == radioID })

  var calls = try #require(radio.callSearch)
  calls.limit = 2
  let first = try await ResultsList(calls, scope: .calls).next(using: viewer)
  #expect(first.rows.count == 2)
  try #require(first.after != nil)
  let next = try await first.next(using: viewer)
  #expect(next.rows.count > first.rows.count)
  let totals = try await viewer.count(calls, marker: first.marker)
  #expect(totals.count == radio.kinds.first { $0.kind == "call" }?.events)

  let day = try await viewer.day()
  let daily = try #require(day.page)
  #expect(daily.conversations.contains { $0.seconds > 0 })
  #expect(daily.bands.contains { $0.seconds > 0 })
  let row = try #require(daily.devices.first { $0.value == "EX-S0" })
  let reports = try await viewer.deviceReports(row.id, from: day.from, to: day.to)
  #expect(reports.map(\.tab) == [.sensors])
  let sensor = try #require(reports.first)
  #expect(sensor.device.device.id == row.id)
  let temperature = try #require(sensor.series.first { $0.name == "temperature" })
  #expect(temperature.segments(recent: sensor.recent).map(\.count) == [12])

  let names = try #require(await viewer.nameSuggestions(for: radioID))
  #expect(names.writable && names.suggestions.isEmpty)
  // The fixture has no imported candidates. A decision for an absent candidate must not write.
  do {
    _ = try await viewer.decideNameSuggestion(UUID(), .refuse)
    Issue.record("The viewer decided a missing suggestion")
  } catch ViewerError.http(409, let problem?) {
    #expect(problem.code == "stale")
  }
}
