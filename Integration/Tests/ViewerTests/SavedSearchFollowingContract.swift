import AirsweeperKit
import Foundation
import Testing

@Test func followAndMarkSeenOnViewer() async throws {
  let address = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_TEST_VIEWER"])
  let server = try Server(address)
  let host = try #require(server.url.host)
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  let viewer = Viewer(server: server)
  // This is a browser-shaped saved search. Do not write to the shared test history;
  // the parallel history contract asserts that its own change is the latest one.
  let saved = try JSONDecoder().decode(
    SavedSearch.self,
    from: Data(
      """
      {"id":"10000000-0000-4000-8000-000000000001","name":"Invented clear calls","sort":"oldest",
       "filters":{"kind":["call"],"type":["dmr"],"has":["audio"],"encrypted":["no"]}}
      """.utf8))
  let followed = try await viewer.follow(saved)
  #expect(
    try await viewer.followedSearches().contains { $0.id == followed && $0.name == saved.name })
  let before = try await viewer.followReport(followed)
  try #require(before.unseenCalls >= before.audibleCalls && before.audibleCalls > 0)
  let queue = before.queue.map(\.id)
  let ready = try await Playback(queue).next(from: 0, using: viewer)
  let track = try #require(ready)
  #expect(queue.contains(track.id))
  let audio = try await viewer.audio(track.id, range: .bytes(0...31))
  #expect(audio.data.count == 32 && audio.range == 0...31)
  #expect(try await viewer.followReport(followed).marked == nil)
  let marked = try await viewer.markFollowSeen(followed, marker: before.marker)
  let after = try await viewer.followReport(followed)
  #expect(after.marked == marked)
  #expect(after.unseenCalls == 0 && after.audibleCalls == 0 && after.queue.isEmpty)
  do {
    _ = try await viewer.markFollowSeen(followed, marker: before.marker)
    Issue.record("The viewer accepted a marker from before the mark")
  } catch ViewerError.http(409, let problem?) {
    #expect(problem.code == "stale")
  }
}
