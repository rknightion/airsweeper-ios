import AirsweeperKit
import Foundation
import Testing

private func local(_ key: String) throws -> Server {
  let server = try Server(#require(ProcessInfo.processInfo.environment[key]))
  try #require(server.url.host == "127.0.0.1")
  return server
}

@Test func protectedViewer() async throws {
  let server = try local("AIRSWEEPER_PROTECTED")
  do {
    try await Viewer(server: server).checkConnection()
    Issue.record("Missing credential accepted")
  } catch ViewerError.http(401, _) {}
  let path = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_TEST_KEY_PATH"])
  let viewer = Viewer(server: server, token: try String(contentsOfFile: path, encoding: .utf8))
  defer { viewer.close() }
  try await viewer.checkConnection()
  var filter = Filter()
  filter.types = ["dmr"]
  filter.has = [.audio]
  filter.encrypted = false
  let calls = try await viewer.calls(Search(filter: filter))
  let call = try #require(calls.items.first)
  let audio = try await viewer.audio(call.id, range: .bytes(0...63))
  #expect(audio.data.count == 64)
  #expect(try await readyBadge(viewer) >= 0)
  // Replacing a profile must end an already connected stream, not just future requests.
  let retained = viewer
  try await withThrowingTaskGroup(of: Void.self) { group in
    group.addTask {
      do {
        try await retained.events { event in
          if case .ready = event { viewer.close() }
        }
        Issue.record("Closed stream did not report cancellation")
      } catch is CancellationError {
        #expect(throws: CancellationError.self) { try retained.checkActive() }
      }
    }
    group.addTask {
      try await Task.sleep(for: .seconds(10))
      throw ViewerError.timedOut
    }
    defer { group.cancelAll() }
    _ = try await group.next()
  }
}

@Test func redirectBoundary() async throws {
  let id = ItemRef(
    key: String(repeating: "a", count: 32), recording: String(repeating: "b", count: 32))
  let redirect = Viewer(server: try local("AIRSWEEPER_REDIRECT"), token: UUID().uuidString)
  let retained = redirect
  await #expect(throws: ViewerError.http(307, nil)) { try await redirect.checkConnection() }
  await #expect(throws: ViewerError.http(307, nil)) { _ = try await redirect.audio(id) }
  await #expect(throws: ViewerError.http(307, nil)) { try await redirect.events { _ in } }
  redirect.close()
  await #expect(throws: CancellationError.self) { try await retained.checkConnection() }
  await #expect(throws: CancellationError.self) { try await retained.events { _ in } }
}
