import Foundation
import XCTest

@testable import Airsweeper
@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

final class ListLifecycleTests: XCTestCase {
  @MainActor func testReconnectsThroughFallback() async {
    let notices = ViewerNotices()
    let attempts = Attempts()
    var badges: [Int] = []
    await notices.listen(
      connect: { receive in
        switch await attempts.next() {
        case 1:
          await receive(.ready(unread: 1))
          await receive(.arrival)
          await receive(.alert(unread: 2))
        case 2:
          throw ViewerError.http(404, nil)
        default:
          await receive(.ready(unread: 4))
        }
      },
      poll: { try await attempts.poll() },
      wait: { try await attempts.wait($0) },
      badge: { badges.append($0) }
    )
    XCTAssertEqual(badges, [1, 2, 3, 3, 4])
    XCTAssertEqual(notices.revision, 3)
    XCTAssertFalse(notices.connected)
    let delays = await attempts.delays
    XCTAssertEqual(delays, [.seconds(2), .seconds(4), .seconds(2)])
  }

  @MainActor func testRepeatedCursorStops() async {
    let state = ListLifecycle()
    let script = ListScript(pages: [page([], after: "again"), page([], after: "again")])
    await state.load(.refresh(nil), query: Search(), scope: .everything, viewer: script.viewer)
    XCTAssertTrue(state.needsRestart)
    XCTAssertFalse(state.loading)
    XCTAssertFalse(state.continuing)
    let cursors = await script.cursors
    XCTAssertEqual(cursors, [nil, "again"])
  }

  @MainActor func testUnsupportedOrderCanRecoverWithViewerOrder() async {
    let state = ListLifecycle()
    let script = ListScript(pages: [page(["older viewer"]), page(["older viewer"])])
    await state.load(
      .refresh(nil), query: Search(sort: .oldest), scope: .everything, viewer: script.viewer)
    XCTAssertNotNil(state.updateRequired)
    XCTAssertNil(state.error, "An unsupported order is not a retryable list error")
    XCTAssertNil(state.page)

    await state.load(.refresh(nil), query: Search(), scope: .everything, viewer: script.viewer)
    XCTAssertNil(state.updateRequired)
    XCTAssertNil(state.error)
    XCTAssertEqual(state.page?.rows.count, 1)
  }

  @MainActor func testRefreshFindsAnchorOnLaterPage() async throws {
    let state = ListLifecycle()
    let script = ListScript(pages: [
      page(["first"], after: "before"), page(["anchor"]),
      page(["new"], after: "after"), page(["first", "anchor"]),
    ])
    let viewer = script.viewer
    await state.load(.refresh(nil), query: Search(), scope: .everything, viewer: viewer)
    await state.load(.next, query: Search(), scope: .everything, viewer: viewer)
    let anchor = try XCTUnwrap(state.page?.rows.last?.id)
    let original = state.snapshot
    await state.load(.refresh(anchor), query: Search(), scope: .everything, viewer: viewer)
    XCTAssertNotEqual(state.snapshot, original)
    XCTAssertEqual(state.page?.rows.last?.id, anchor)
    XCTAssertEqual(state.restore?.row, anchor)
    let cursors = await script.cursors
    XCTAssertEqual(cursors, [nil, "before", nil, "after"])
  }

  @MainActor func testRefreshKeepsLoadedRowsBeyondTheAnchor() async throws {
    let state = ListLifecycle()
    let script = ListScript(pages: [
      page(["first", "anchor"], after: "before"), page(["visible", "last"]),
      page(["first", "anchor"], after: "after"), page(["visible", "last"]),
    ])
    let viewer = script.viewer
    await state.load(.refresh(nil), query: Search(), scope: .everything, viewer: viewer)
    await state.load(.next, query: Search(), scope: .everything, viewer: viewer)
    let anchor = try XCTUnwrap(state.page?.rows.last { $0.id.key == "anchor" }?.id)
    await state.load(.refresh(anchor), query: Search(), scope: .everything, viewer: viewer)
    XCTAssertEqual(state.page?.rows.map(\.id.key), ["first", "anchor", "visible", "last"])
    XCTAssertNil(state.restore, "Stable rows should keep List's offset rather than force a scroll")
    let cursors = await script.cursors
    XCTAssertEqual(cursors, [nil, "before", nil, "after"])
  }

  private func page(_ keys: [String], after: String? = nil) -> String {
    let items = keys.map { key in
      """
      {"key":"\(key)","recording":"fixture-recording","title":"Example","type":"example",
       "t":"2025-01-02T12:00:00Z","kind":"call","freq_hz":1000000,"checked":"none",
       "encrypted":false,"identities":[],"tags":[]}
      """
    }.joined(separator: ",")
    let token = after.map { "\"\($0)\"" } ?? "null"
    return """
      {"items":[\(items)],"filter":{},"marker":"example-marker","after":\(token),
       "complete":\(after == nil),"loading":false,"indexing":false,"notes":[]}
      """
  }
}

private actor Attempts {
  private var attempts = 0
  private(set) var delays: [Duration] = []

  func next() -> Int {
    attempts += 1
    return attempts
  }

  func poll() throws -> Int {
    if attempts == 3 { throw ViewerError.offline }
    return 3
  }

  func wait(_ duration: Duration) throws {
    delays.append(duration)
    if attempts == 3 { throw CancellationError() }
  }
}

private actor ListScript {
  var pages: [String]
  private(set) var cursors: [String?] = []

  init(pages: [String]) { self.pages = pages }

  nonisolated var viewer: Viewer {
    Viewer(server: ViewerFixture.server) { request in
      guard let url = request.url else { throw ViewerError.invalidRequest }
      let data = try await self.take(url)
      guard
        let response = HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
      else { throw ViewerError.invalidRequest }
      return (data, response)
    }
  }

  private func take(_ url: URL) throws -> Data {
    cursors.append(
      URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
        .first { $0.name == "after" }?.value)
    guard !pages.isEmpty else { throw ViewerError.invalidRequest }
    return Data(pages.removeFirst().utf8)
  }
}
