import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

private actor Replies {
  enum Last: Sendable { case resume, changed, refused, inconsistent, gone }
  let last: Last
  var requests = 0
  init(_ last: Last) { self.last = last }

  func send(_ request: URLRequest) throws -> (Data, URLResponse) {
    requests += 1
    let url = try #require(request.url)
    #expect(url.path.hasSuffix("/audio"))
    let start = requests == 1
    #expect(request.value(forHTTPHeaderField: "Range") == (start ? "bytes=0-2" : "bytes=3-5"))
    #expect(request.value(forHTTPHeaderField: "If-Range") == (start ? nil : "\"one\""))
    if requests == 2 { throw URLError(.networkConnectionLost) }
    var status = 206
    var tag = "\"one\""
    var body = start ? "abc" : "def"
    if !start {
      switch last {
      case .resume: break
      case .changed:
        status = 200
        tag = "\"two\""
        body = "new!"
      case .refused: status = 403
      case .inconsistent: tag = "\"two\""
      case .gone: status = 416
      }
    }
    let response = try #require(
      HTTPURLResponse(
        url: url, statusCode: status, httpVersion: nil,
        headerFields: [
          "Content-Type": "audio/mpeg", "Content-Length": String(body.utf8.count),
          "ETag": tag, "Content-Range": start ? "bytes 0-2/6" : "bytes 3-5/6",
        ]))
    return (Data(body.utf8), response)
  }
}

private func sample(_ key: String = "a") throws -> OfflineCall {
  let hit: Hit = try Viewer.decode(
    Data(
      """
      {"key":"\(String(repeating: key, count: 32))","recording":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
      "title":"Not persisted","type":"Test","kind":"call","t":"2025-01-02T12:00:00Z",
      "freq_hz":1000000,"seconds":3,"checked":"none","encrypted":false,"identities":[],"tags":[]}
      """.utf8))
  return try #require(OfflineCall(hit: hit))
}

@Test private func offlineBatch() async throws {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let viewer = Viewer(server: try Server("https://fixture.invalid")) { request in
    let url = try #require(request.url)
    let response = try #require(
      HTTPURLResponse(
        url: url, statusCode: 200, httpVersion: nil,
        headerFields: ["Content-Type": "audio/mpeg", "Content-Length": "3", "ETag": "\"one\""]))
    return (Data("abc".utf8), response)
  }
  // An older viewer can ignore Range and return a full 200 without Content-Range.
  let store = OfflineStore(directory: directory, server: viewer.server, limit: 7)
  let calls = try [sample("c"), sample("a")]
  for call in calls { try await store.download(call, using: viewer) }
  await #expect(throws: DownloadFailure.limit) {
    try await store.download(sample("d"), using: viewer)
  }
  let files = try await store.files()
  #expect(files.map(\.id) == calls.map(\.id))
  let urls = files.compactMap(\.url)
  #expect(Set(urls).count == 2)
  for (index, file) in files.enumerated() {
    let track = try #require(file.track(index: index))
    #expect(track.url.isFileURL && track.url == file.url)
    #expect(track.index == index && track.id == calls[index].id)
    #expect(track.state.original.available && !track.state.cleaned.available)
  }
  let closed = Viewer(server: try Server("https://fixture.invalid"))
  closed.close()
  await #expect(throws: CancellationError.self) {
    try await store.download(calls[0], using: closed)
  }
  let other = Viewer(server: try Server("https://other.invalid"))
  await #expect(throws: ViewerError.invalidRequest) {
    try await store.download(calls[0], using: other)
  }
  try await store.removeAll()
  #expect(urls.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
}

@Test private func offlineTransfers() async throws {
  for last in [Replies.Last.resume, .changed, .refused, .inconsistent, .gone] {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let replies = Replies(last)
    let viewer = Viewer(server: try Server("https://fixture.invalid")) {
      try await replies.send($0)
    }
    let store = OfflineStore(directory: directory, server: viewer.server, chunk: 3)
    let call = try sample()
    #expect(try await store.files().isEmpty)
    #expect(await replies.requests == 0)
    await #expect(throws: ViewerError.offline) { try await store.download(call, using: viewer) }
    let partial = try #require(try await store.files().first)
    #expect(partial.url == nil && partial.bytes == 3)
    #expect(partial.track(index: 0) == nil)
    let reopened = OfflineStore(directory: directory, server: viewer.server, chunk: 3)
    switch last {
    case .resume, .changed:
      try await reopened.download(call, using: viewer)
      let ready = try #require(try await reopened.files().first)
      let url = try #require(ready.url)
      #expect(try Data(contentsOf: url) == Data((last == .resume ? "abcdef" : "new!").utf8))
      #expect(ready.call.type == "Test" && ready.call.length == "3 s")
      #expect(ready.call.frequency == "1 MHz" && !ready.call.time.isEmpty)
      #if canImport(Darwin)
        for path in [directory, url, directory.appendingPathComponent("index.json")] {
          #expect(
            try path.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
              == true)
        }
      #endif
      try await reopened.download(call, using: viewer)
    default:
      await #expect(throws: ViewerError.self) { try await reopened.download(call, using: viewer) }
      #expect(try await reopened.files().isEmpty)
    }
    #expect(await replies.requests == 3)
    try await reopened.removeAll()
    #expect(!FileManager.default.fileExists(atPath: directory.path))
  }
}

@Test private func offlineLimitAndDay() async throws {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let replies = Replies(.resume)
  let viewer = Viewer(server: try Server("https://fixture.invalid")) { try await replies.send($0) }
  let store = OfflineStore(directory: directory, server: viewer.server, limit: 5, chunk: 3)
  await #expect(throws: DownloadFailure.limit) { try await store.download(sample(), using: viewer) }
  #expect(try await store.files().isEmpty)
  let empty = #"{"items":[],"total":0}"#
  let day: Day = try Viewer.decode(
    Data(
      """
      {"date":"2025-01-02","calendar":[],"from":"2025-01-02T00:00:00Z","to":"2025-01-03T00:00:00Z",
      "loading":false,"history":0,"state":"ready","page":{"recordings":2,"seconds":3,"incomplete":0,
      "counts":{"call":7,"message":0,"signal":0,"frame":0,"positions":0},"channels":[],
      "first":{"talkgroup":\(empty),"device":\(empty),"protocol":\(empty),"unknown":\(empty)},
      "conversations":[],"devices":[],"pictures":[],"bands":[],"absent":[]}}
      """.utf8))
  try await store.remember(day, using: viewer)
  let reopened = OfflineStore(directory: directory, server: viewer.server)
  #expect(try await reopened.summary()?.calls == 7)
  try await reopened.removeAll(retiring: true)
  await #expect(throws: CancellationError.self) { try await reopened.remember(day, using: viewer) }
  #expect(try await reopened.summary() == nil)
  #expect(!FileManager.default.fileExists(atPath: directory.path))
  #expect(await replies.requests == 1)
}
