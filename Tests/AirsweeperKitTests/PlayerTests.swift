import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

private let calls = ["a", "b", "c"].map {
  ItemRef(key: String(repeating: $0, count: 32), recording: String(repeating: "d", count: 32))
}

private func queueViewer() throws -> Viewer {
  Viewer(server: try Server("https://fixture.invalid")) { request in
    let url = try #require(request.url)
    let status = url.path.contains(calls[1].key) ? 404 : 200
    let response = try #require(
      HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    return (
      Data(#"{"original":{"state":"available"},"cleaned":{"state":"missing"}}"#.utf8), response
    )
  }
}

@Test func skipFailedCall() async throws {
  let queue = Playback(calls)
  let track = try await queue.next(from: 1, using: queueViewer())
  #expect(track?.id == calls[2])
  let previous = try await queue.track(
    from: 1, using: queueViewer(), backwards: true, fallback: true)
  #expect(previous?.index == 0)
  let cleaned = Playback(calls, copy: .cleaned)
  let fallback = try await cleaned.track(
    from: 0, using: queueViewer(), backwards: false, fallback: true)
  #expect(fallback?.copy == .original)
  #expect(try await queue.next(from: 3, using: queueViewer()) == nil)
  let cancelled = Viewer(server: try Server("https://fixture.invalid")) { _ in
    throw CancellationError()
  }
  await #expect(throws: CancellationError.self) { try await queue.next(from: 0, using: cancelled) }
}

private actor TailPages {
  private(set) var requests = 0
  func read() -> [ItemRef]? {
    defer { requests += 1 }
    switch requests {
    case 0: return []
    case 1, 2: return [calls[requests]]
    default: return nil
    }
  }
}

@Test func playbackPullsOnlyOneBatch() async throws {
  let pages = TailPages()
  let stream = AsyncThrowingStream<[ItemRef], Error>(unfolding: { await pages.read() })
  #expect(try await Playback.nextBatch(from: stream) == [calls[1]])
  #expect(await pages.requests == 2)
  #expect(try await Playback.nextBatch(from: stream) == [calls[2]])
  #expect(await pages.requests == 3)
  #expect(try await Playback.nextBatch(from: stream) == nil)
  let feed = AsyncThrowingStream<[ItemRef], Error>.makeStream()
  let read = Task { try await Playback.nextBatch(from: feed.stream) }
  read.cancel()
  await #expect(throws: CancellationError.self) { try await read.value }
  #expect(ViewerError.offline.endsPlayback)
  #expect(!ViewerError.http(404, nil).endsPlayback)
}

@Test func transportInterruption() {
  var transport = Transport()
  transport.play()
  transport.interrupt()
  #expect(!transport.playing)
  transport.endInterruption(shouldResume: true)
  #expect(transport.playing)
  transport.interrupt()
  transport.endInterruption(shouldResume: false)
  #expect(!transport.playing)
  transport.play()
  transport.interrupt()
  transport.pause()  // Headphones disconnected during the interruption.
  transport.endInterruption(shouldResume: true)
  #expect(!transport.playing)
  transport.interrupt()
  transport.play()
  transport.endInterruption(shouldResume: true)
  #expect(!transport.playing)
}

@Test func transportSeeking() throws {
  #expect(Transport.target(4 - 10, duration: 12) == 0)
  #expect(Transport.target(4 + 10, duration: 12) == 12)
  #expect(Transport.target(5.5, duration: 12) == 5.5)
  #expect(Transport.target(1, duration: .infinity) == nil)
  #expect(Transport.target(.nan, duration: 10) == nil)
  let transcript = try JSONDecoder().decode(
    Transcript.self,
    from: Data(
      #"{"state":"done","segments":[{"start":0,"end":1,"text":"One"},{"start":1,"end":2,"text":"Two"}]}"#
        .utf8))
  #expect(transcript.activeSegment(at: 0) == 0)
  #expect(transcript.activeSegment(at: 1) == 1)
  #expect(transcript.activeSegment(at: 2) == nil)
}
