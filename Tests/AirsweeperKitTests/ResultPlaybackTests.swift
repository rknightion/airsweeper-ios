import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

private let recording = String(repeating: "0", count: 32)
private func call(_ key: Character) -> ItemRef {
  ItemRef(key: String(repeating: key, count: 32), recording: recording)
}

private func row(
  _ key: Character, kind: String = "call", sound: Bool? = true, encrypted: Bool = false
) -> String {
  """
  {"key":"\(call(key).key)","recording":"\(recording)","title":"Example","type":"example",
   "kind":"\(kind)","t":"2025-01-02T12:00:00Z","freq_hz":1000000,"checked":"none",
   "encrypted":\(encrypted),"sound":\(sound.map(String.init) ?? "null"),"identities":[],"tags":[]}
  """
}

private actor PageReads {
  private(set) var cursors: [String] = []
  func append(_ cursor: String) { cursors.append(cursor) }
}

private func playbackQuery() throws -> Search {
  var options = SearchOptions()
  options.typeChoices = [FilterChoice("sample", title: "Example type")]
  options.frequencyMHz = "1"
  return try options.search("example words", scope: .calls)
    .ordered(.longest, scope: .calls, speech: true)
}

private func orderedViewer(_ reads: PageReads, badMarker: Bool = false, loop: Bool = false) throws
  -> Viewer
{
  Viewer(server: try Server("https://fixture.invalid")) { request in
    let url = try #require(request.url)
    let args = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    let filter = try #require(args.first { $0.name == "filter" }?.value)
    let decoded: Filter = try Viewer.decode(Data(filter.utf8))
    #expect(
      url.path == "/api/v1/search" && args.contains(URLQueryItem(name: "sort", value: "longest")))
    #expect(args.contains(URLQueryItem(name: "q", value: "example words")))
    #expect(decoded.has == [.transcript] && decoded.kinds == [.call] && decoded.types == ["sample"])
    if case .exact(let hz, 0)? = decoded.frequencies?.first {
      #expect(hz == 1_000_000)
    } else {
      Issue.record("Playback dropped the selected frequency")
    }
    let cursor = args.first { $0.name == "after" }?.value ?? "first"
    await reads.append(cursor)
    let rows: [String]
    let next: String
    switch cursor {
    case "first":
      rows = [row("a"), row("b", sound: false), row("c", kind: "message")]
      next = #""slice""#
    case "slice":
      rows = [row("a"), row("d"), row("e", encrypted: true)]
      next = loop ? #""slice""# : #""last""#
    case "last":
      rows = [row("f", sound: nil), row("7")]
      next = "null"
    default: throw ViewerError.unexpectedReply
    }
    let marker = badMarker && cursor != "first" ? "changed" : "start"
    let page = """
      {"items":[\(rows.joined(separator: ","))],"filter":\(filter),"sort":"longest",
       "marker":"\(marker)","after":\(next),"complete":true,"loading":false,"indexing":false,"notes":[]}
      """
    let response = try #require(
      HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
    return (Data(page.utf8), response)
  }
}

@Suite struct ResultPlaybackTests {
  @MainActor @Test func currentSnapshotThenDemandPagedInOrder() async throws {
    let reads = PageReads()
    let viewer = try orderedViewer(reads)
    let snapshot = try await ResultsList(playbackQuery(), scope: .calls).next(using: viewer)
    let playback = ResultPlayback(snapshot, using: viewer, excluding: [call("d"), call("7")])
    let feed = playback.updates
    #expect(await reads.cursors == ["first"])
    #expect(try await Playback.nextBatch(from: feed) == [call("a")])
    #expect(await reads.cursors == ["first"])
    #expect(playback.channel(call("a")) == 1_000_000)
    #expect(try await Playback.nextBatch(from: feed) == [call("f")])
    #expect(await reads.cursors == ["first", "slice", "last"])
    #expect(try await Playback.nextBatch(from: feed) == nil)
    #expect(playback.channel(call("d")) == nil)
  }

  @MainActor @Test func cancelledDemandDoesNotReadMorePages() async throws {
    let reads = PageReads()
    let viewer = try orderedViewer(reads)
    let snapshot = try await ResultsList(playbackQuery(), scope: .calls).next(using: viewer)
    let feed = ResultPlayback(snapshot, using: viewer).updates
    #expect(try await Playback.nextBatch(from: feed) == [call("a")])
    let demand = Task { try await Playback.nextBatch(from: feed) }
    demand.cancel()
    await #expect(throws: CancellationError.self) { try await demand.value }
    #expect(await reads.cursors == ["first"])
  }

  @MainActor @Test(arguments: [false, true])
  func invalidContinuationDoesNotRestartTheList(loop: Bool) async throws {
    let reads = PageReads()
    let viewer = try orderedViewer(reads, badMarker: !loop, loop: loop)
    let snapshot = try await ResultsList(playbackQuery(), scope: .calls).next(using: viewer)
    let feed = ResultPlayback(snapshot, using: viewer, excluding: [call("d")]).updates
    _ = try await Playback.nextBatch(from: feed)
    await #expect(throws: ViewerError.unexpectedReply) { try await Playback.nextBatch(from: feed) }
    #expect(await reads.cursors == ["first", "slice"])
  }

  @MainActor @Test func conversationsFollowGroupOrderThenMemberOrder() async throws {
    let viewer = Viewer(server: try Server("https://fixture.invalid")) { request in
      let url = try #require(request.url)
      let params = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
      #expect(url.path == "/api/v1/calls/conversations")
      #expect(params.contains(URLQueryItem(name: "sort", value: "most_calls")))
      let later = params.contains(URLQueryItem(name: "after", value: "next"))
      let members = (later ? [call("b"), call("d")] : [call("b"), call("a")]).map {
        #"{"key":"\#($0.key)","recording":"\#($0.recording)"}"#
      }
      let key = later ? call("d").key : call("b").key
      let reply = """
        {"items":[{"key":"\(key)","recording":"\(recording)","title":"Example","type":"example",
        "start":"2025-01-02T12:00:00Z","seconds":10,"calls":2,"matching":1,"freq_hz":1000000,
        "encrypted":false,"some_encrypted":false,"sound":true,"speakers":[],"more_speakers":0,
        "tags":[],"members":[\(members.joined(separator: ","))]}],"filter":{},"sort":"most_calls",
        "marker":"start","after":\(later ? "null" : #""next""#),"complete":true,
        "loading":false,"indexing":false,"notes":[]}
        """
      let response = try #require(
        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
      return (Data(reply.utf8), response)
    }
    let list = try await ResultsList(Search(sort: .mostCalls), scope: .conversations).next(
      using: viewer)
    let feed = ResultPlayback(list, using: viewer).updates
    #expect(try await Playback.nextBatch(from: feed) == [call("b"), call("a")])
    #expect(try await Playback.nextBatch(from: feed) == [call("d")])
    #expect(try await Playback.nextBatch(from: feed) == nil)
  }

  @Test func temporarySkipsAndAvailabilityDoNotResolveMutedTracks() async throws {
    let first = call("a")
    let missing = call("b")
    let playable = call("c")
    let calls = Playback([first, missing, playable])
    let now = ContinuousClock.now
    var skips = ChannelSkips()
    skips.skip(1_000_000, now: now)
    #expect(skips.contains(1_000_000, now: now.advanced(by: .seconds(899))))
    #expect(!skips.contains(1_000_000, now: now.advanced(by: .seconds(900))))
    #expect(!skips.isActive(now: now.advanced(by: .seconds(900))))
    #expect(!skips.contains(1_000_001, now: now))
    let decision = skips
    let viewer = Viewer(server: try Server("https://fixture.invalid")) { request in
      let url = try #require(request.url)
      #expect(!url.path.contains(first.key))
      let status = url.path.contains(missing.key) ? "missing" : "available"
      let data = Data(
        """
        {"original":{"state":"\(status)"},"cleaned":{"state":"not_made"}}
        """.utf8)
      let response = try #require(
        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
      return (data, response)
    }
    let chosen = try await calls.track(from: 0, using: viewer, backwards: false, fallback: true) {
      !decision.contains($0 == first ? 1_000_000 : 1_000_001, now: now)
    }
    #expect(chosen?.id == playable && chosen?.index == 2)
  }

  @Test func cleanedCopyPostsOnceWithTheViewerOrigin() async throws {
    let id = call("a")
    let reads = PageReads()
    let server = try Server("https://fixture.invalid")
    let viewer = Viewer(server: server) { request in
      let url = try #require(request.url)
      await reads.append(url.path)
      #expect(request.httpMethod == "POST" && url.query == "recording=\(id.recording)")
      #expect(request.httpBody == Data("{}".utf8))
      #expect(request.value(forHTTPHeaderField: "Origin") == server.url.absoluteString)
      #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
      let response = try #require(
        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
      return (
        Data(#"{"original":{"state":"available"},"cleaned":{"state":"available"}}"#.utf8),
        response
      )
    }
    #expect(try await viewer.makeCleanedCopy(id).cleaned.available)
    #expect(await reads.cursors == ["/api/v1/items/\(id.key)/audio/cleaned"])
  }
}
