import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@Test func rangeIntegrity() async throws {
  let server = try Server(origin)
  let original = #""first""#
  let headers = [
    "Content-Type": "audio/mpeg", "Content-Length": "3", "ETag": original,
    "Content-Range": "bytes 4-6/7",
  ]
  let viewer = Viewer(server: server) { request in
    let url = try #require(request.url)
    #expect(url.path == "/api/v1/items/\(location.key)/audio")
    #expect(url.query?.contains("recording=" + location.recording) == true)
    #expect(url.query?.contains("copy=cleaned") == true)
    #expect(request.value(forHTTPHeaderField: "Range") == "bytes=-3")
    #expect(request.value(forHTTPHeaderField: "If-Range") == original)
    return try reply(request, "xyz", status: 206, headers: headers)
  }
  let audio = try await viewer.audio(location, copy: .cleaned, range: .suffix(3), ifRange: original)
  #expect(audio.range == 4...6)
  #expect(audio.size == 7 && audio.data == Data("xyz".utf8))
  for change in [
    ["Content-Range": "bytes 1-3/7"], ["ETag": #""changed""#], ["Content-Length": "20"],
  ] {
    let bad = Viewer(server: server) { request in
      try reply(request, "xyz", status: 206, headers: headers.merging(change) { _, new in new })
    }
    await #expect(throws: ViewerError.unexpectedReply) {
      try await bad.audio(location, range: .from(4), ifRange: original)
    }
  }
  await #expect(throws: ViewerError.invalidRequest) {
    try await viewer.audio(location, range: .suffix(0))
  }
  #expect(throws: ViewerError.invalidRequest) {
    try viewer.audioURL(ItemRef(key: "../edits", recording: location.recording))
  }
}

@Test func removalConflict() async throws {
  let viewer = Viewer(server: try Server(origin + "/")) { request in
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "Idempotency-Key") != nil)
    #expect(request.value(forHTTPHeaderField: "Origin") == origin)
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let body = try #require(request.httpBody)
    let fields = try JSONDecoder().decode([String: Value].self, from: body)
    #expect(fields["kind"] == .string("note"))
    #expect(fields["was"] == .string("earlier"))
    #expect(fields["value"] == .null)
    #expect(
      fields["items"]
        == .array([
          .object(["key": .string(location.key), "recording": .string(location.recording)])
        ]))
    return try reply(
      request,
      #"{"error":{"code":"changed_meanwhile","message":"Changed","retry":false,"current":"later","yours":null}}"#,
      status: 409)
  }
  do {
    _ = try await viewer.save(.note(location, was: "earlier", value: nil))
    Issue.record("A stale note was removed")
  } catch ViewerError.http(409, let problem?) {
    #expect(problem.current == .string("later"))
    #expect(problem.yours == .null)
  }
}

@Test func uncertainWriteIsNotReplayed() async throws {
  actor Counter {
    var count = 0
    func increment() { count += 1 }
  }
  let calls = Counter()
  let viewer = Viewer(server: try Server(origin)) { _ in
    await calls.increment()
    throw URLError(.networkConnectionLost)
  }
  await #expect(throws: ViewerError.writeUnconfirmed) {
    try await viewer.save(.favourite(location, true))
  }
  #expect(await calls.count == 1)
}

@Test func queuedUndo() async throws {
  let id = UUID()
  let job = UUID()
  let viewer = Viewer(server: try Server(origin)) { request in
    #expect(request.url?.path.hasSuffix("/\(id.uuidString.lowercased())/undo") == true)
    #expect(request.httpBody == Data("{}".utf8))
    return try reply(request, #"{"id":"\#(id)","job":"\#(job)"}"#, status: 202)
  }
  guard case .queued(let change, let pending) = try await viewer.undo(id) else {
    Issue.record("A queued change was reported as complete")
    return
  }
  #expect(change == id && pending == job)
}

@Test func recordingChoices() async throws {
  let viewer = Viewer(server: try Server(origin)) { request in
    try reply(
      request,
      #"{"several":true,"items":[{"key":"k","recording":"one"},{"key":"k","recording":"two"}]}"#)
  }
  await #expect(
    throws: ViewerError.several([
      .init(key: "k", recording: "one"), .init(key: "k", recording: "two"),
    ])
  ) {
    try await viewer.item(location)
  }
}
