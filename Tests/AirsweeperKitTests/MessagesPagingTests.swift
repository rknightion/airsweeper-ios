import Foundation
import Testing

@testable import AirsweeperKit

@MainActor @Suite struct MessagesPagingTests {
  @Test func walksEmptyAndDuplicateSlicesButWaitsAfterNewRows() async throws {
    let script = Script([
      .init(nil, "one"), .init("one", "two", row: "b"),
      .init("two", "three", row: "b"), .init("three", nil, row: "c"),
    ])
    let viewer = try viewer(script)
    let state = MessagesPaging()
    await state.load(.refresh, request: UUID(), initial: initial, using: viewer)
    #expect(state.result?.rows.count == 1)
    #expect(state.result?.page?.after == "two")
    #expect(await script.calls == 2)
    await state.load(.next, request: UUID(), initial: initial, using: viewer)
    #expect(state.result?.rows.count == 2)
    #expect(state.result?.page?.after == nil && state.error == nil)
    #expect(await script.calls == 4)
  }

  @Test func detectsACursorCycleAndRestartsWithoutBadRows() async throws {
    let script = Script([
      .init(nil, "one"), .init("one", "two"), .init("two", "one", row: "b"),
      .init(nil, nil, row: "c"),
    ])
    let viewer = try viewer(script)
    let state = MessagesPaging()
    await state.load(.refresh, request: UUID(), initial: initial, using: viewer)
    #expect(state.error == .unexpectedReply && state.retryAction == .refresh)
    #expect(state.result?.rows.isEmpty == true && state.result?.page?.after == "two")
    await state.load(state.retryAction, request: UUID(), initial: initial, using: viewer)
    #expect(state.error == nil && state.result?.rows.count == 1)
    #expect(state.result?.rows.first?.key == String(repeating: "c", count: 32))
    #expect(await script.calls == 4)
  }

  @Test func retriesTransientErrorsButRestartsExpiredCursors() async throws {
    let script = Script([
      .init(nil, "one", row: "b"), .init("one", nil, status: 503),
      .init("one", nil, status: 410), .init(nil, nil, row: "c"),
    ])
    let viewer = try viewer(script)
    let state = MessagesPaging()
    await state.load(.refresh, request: UUID(), initial: initial, using: viewer)
    await state.load(.next, request: UUID(), initial: initial, using: viewer)
    #expect(state.error == .http(503, nil) && state.retryAction == .next)
    #expect(state.result?.rows.count == 1 && state.result?.page?.after == "one")
    await state.load(state.retryAction, request: UUID(), initial: initial, using: viewer)
    #expect(state.error != nil && state.retryAction == .refresh)
    await state.load(state.retryAction, request: UUID(), initial: initial, using: viewer)
    #expect(state.error == nil && state.result?.rows.count == 1)
    #expect(state.result?.rows.first?.key == String(repeating: "c", count: 32))
    #expect(await script.calls == 4)
  }

  @Test(arguments: [false, true])
  func resumesThePendingCursorAfterCancellation(userStopped: Bool) async throws {
    let script = Script([
      .init(nil, "one"), .init("one", "two", stall: true), .init("one", nil, row: "c"),
    ])
    let (started, signal) = AsyncStream<Void>.makeStream()
    let viewer = try viewer(script, onStall: { signal.finish() })
    let state = MessagesPaging()
    let list = initial
    let id = UUID()
    let load = Task {
      defer { signal.finish() }
      await state.load(.refresh, request: id, initial: list, using: viewer)
    }
    for await _ in started {}
    if userStopped { state.stop() }
    load.cancel()
    await load.value
    #expect(!state.loading && state.error == nil && state.stopped == userStopped)
    #expect(state.result?.page?.after == "one" && state.retryAction == .next)
    await state.load(
      userStopped ? state.retryAction : .refresh, request: userStopped ? UUID() : id,
      initial: list, using: viewer)
    #expect(!state.loading && !state.stopped && state.result?.rows.count == 1)
    #expect(await script.calls == 3)
  }

  private var initial: MessagesList {
    let from = Date(timeIntervalSince1970: 1_735_689_600)
    return MessagesList(.messages, from: from, to: from.addingTimeInterval(86_400))
  }

  private func viewer(_ script: Script, onStall: @escaping @Sendable () -> Void = {}) throws
    -> Viewer
  {
    Viewer(server: try Server(origin)) { request in
      let url = try #require(request.url)
      #expect(url.path == "/api/v1/messages")
      let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
      let step = try await script.next(parts.queryItems?.first { $0.name == "after" }?.value)
      if step.stall {
        onStall()
        try await Task.sleep(for: .seconds(15))
      }
      if step.status == 503 { return try reply(request, "", status: 503) }
      if step.status == 410 {
        return try reply(
          request, #"{"error":{"code":"list_expired","message":"List expired","retry":false}}"#,
          status: 410)
      }
      let row =
        step.row.map { digit in
          """
          {"key":"\(String(repeating: digit, count: 32))","recording":"\(location.recording)",
           "title":"Example message","kind":"message","type":"example","t":"2025-01-01T12:00:00Z",
           "freq_hz":1000000,"checked":"passed","encrypted":false,"identities":[],"tags":[]}
          """
        } ?? ""
      let after = step.after.map { "\"\($0)\"" } ?? "null"
      return try reply(
        request,
        """
        {"items":[\(row)],"filter":{},"after":\(after),"marker":"invented",
         "complete":\(step.after == nil),"loading":false,"indexing":false,"notes":[]}
        """)
    }
  }

  private actor Script {
    struct Step: Sendable {
      let expected: String?
      let after: String?
      let row: String?
      let status: Int
      let stall: Bool

      init(
        _ expected: String?, _ after: String?, row: String? = nil, status: Int = 200,
        stall: Bool = false
      ) {
        self.expected = expected
        self.after = after
        self.row = row
        self.status = status
        self.stall = stall
      }
    }

    let steps: [Step]
    private(set) var calls = 0

    init(_ steps: [Step]) { self.steps = steps }

    func next(_ cursor: String?) throws -> Step {
      let index = calls
      calls += 1
      let step = try #require(steps.indices.contains(index) ? steps[index] : nil)
      #expect(cursor == step.expected)
      return step
    }
  }
}
