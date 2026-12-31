import AirsweeperKit
import Foundation
import Testing

@Test func itemEditComparisonContract() async throws {
  let address = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_TEST_VIEWER"])
  let server = try Server(address)
  let host = try #require(server.url.host)
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  let viewer = Viewer(server: server)
  let calls = try await viewer.calls(Search())
  let id = try #require(calls.items.first?.id)
  #expect(try await viewer.edits(id).canWrite)

  // A stale guard leaves no saved change, so this test does not race the history write test.
  let edits: [Edit] = [
    .correction(id, field: "transcript", was: .string("Older words"), value: .string("New words")),
    .name(identity: "dmr-radio::EX-R", was: "Older radio name", value: "New words"),
    .name(identity: "dmr-group::EX-G", was: "Older group name", value: "New words"),
  ]
  for edit in edits {
    guard case .conflict(let comparison) = await EditAttempt(.save(edit), using: viewer).send()
    else {
      Issue.record("The viewer did not reject a stale value")
      continue
    }
    #expect(comparison.current == .null)
    #expect(comparison.yours == .string("New words"))
  }
  let history = try await viewer.recentEdits()
  for entry in history.changes {
    #expect(entry.kind != nil)
  }
}
