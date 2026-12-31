import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

struct ConversationFeatureTests {
  @Test func foldsReceptionsInViewerOrderAndKeepsLabelsAndPauses() async throws {
    let first = reference("1")
    let duplicate = reference("2")
    let middle = reference("3")
    let overlap = reference("4")
    let viewer = Viewer(server: try Server(origin)) { request in
      try reply(
        request,
        page(
          anchor: duplicate,
          calls: [
            call(first, at: "00", duration: "3"),
            call(duplicate, at: "01", copyOf: first.key),
            call(
              middle, at: "09", duration: "4",
              extras:
                #""joined":{"gap":2.5},"turns":[{"label":"Voice A","name":"Example voice"},{"label":"Voice A","name":"Example voice"}],"#
            ),
            call(overlap, at: "12", extras: #""turns":[{"label":"Voice B"}],"#),
          ]))
    }
    let window = try await ConversationWindow(duplicate).load(.around, using: viewer)
    let lines = window.lines
    #expect(window.focus == duplicate)
    #expect(lines.map(\.reception.id) == [first, middle, overlap])
    #expect(lines[0].contains(duplicate) && lines[0].receptions.count == 2)
    #expect(lines[0].startsConversation && lines[0].pause == nil)
    #expect(lines[1].reception.call.seconds == 4 && lines[1].pause == 2.5)
    #expect(lines[1].voiceLabels == ["Example voice"] && lines[2].voiceLabels == ["Voice B"])
    #expect(lines[2].pause == 0)
    #expect(lines[1].reception.alternative?.text == "Another example")
  }

  @Test func startsFromMiddleBeforeRequestingLaterPages() async throws {
    let first = reference("1")
    let middle = reference("2")
    let middleCopy = reference("3")
    let lastInWindow = reference("4")
    let firstCopy = reference("5")
    let later = reference("6")
    let requests = RecordedCalls()
    let viewer = Viewer(server: try Server(origin)) { request in
      let url = try #require(request.url)
      let side = try #require(
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
          .first { $0.name == "side" }?.value)
      await requests.record(side)
      if side == "around" {
        #expect(url.path.contains(middleCopy.key))
        return try reply(
          request,
          page(
            anchor: middleCopy, earlier: 1, later: 2,
            calls: [
              call(first, at: "05", duration: "3"), call(middle, at: "09"),
              call(middleCopy, at: "10", copyOf: middle.key),
              call(lastInWindow, at: "12", encrypted: true),
            ]))
      }
      #expect(side == "after")
      if url.path.contains(lastInWindow.key) {
        return try reply(
          request,
          page(
            anchor: lastInWindow, later: 1, calls: [call(firstCopy, at: "14", copyOf: first.key)]))
      }
      #expect(url.path.contains(firstCopy.key))
      return try reply(request, page(anchor: firstCopy, calls: [call(later, at: "18")]))
    }
    let window = try await ConversationWindow(middleCopy).load(.around, using: viewer)
    #expect(window.lines[1].pause == 1)
    let plan = try #require(window.playback(from: middleCopy, using: viewer))
    #expect(plan.initial.items == [middle])
    #expect(await requests.sides == ["around"])
    let updates = try #require(plan.updates)
    var iterator = updates.makeAsyncIterator()
    #expect(try await iterator.next() == [later])
    #expect(try await iterator.next() == nil)
    #expect(await requests.sides == ["around", "after", "after"])
  }

  @Test func preservesDistinctOriginalsAndOlderReplies() async throws {
    let first = reference("1")
    let separate = reference("1", recordingDigit: "b")
    let unknownGap = reference("2")
    let viewer = Viewer(server: try Server(origin)) { request in
      try reply(
        request,
        page(
          anchor: first,
          calls: [
            call(first, at: "00"), call(separate, at: "00"),
            call(unknownGap, at: "09", extras: "", alternative: false),
          ]))
    }
    let window = try await ConversationWindow(first).load(.around, using: viewer)
    #expect(window.lines.map(\.reception.id) == [first, separate, unknownGap])
    #expect(window.lines[2].pause == nil && window.lines[2].voiceLabels.isEmpty)
    #expect(window.lines[2].reception.alternative == nil)
    let plan = try #require(window.playback(from: separate, using: viewer))
    #expect(plan.initial.items == [separate, unknownGap] && plan.updates == nil)
  }

  @Test func refusesToAppendARegroupedPageAndPreservesRecordingChoices() async throws {
    let first = reference("1")
    let other = reference("2")
    let grouped = Viewer(server: try Server(origin)) { request in
      if request.url?.query()?.contains("side=around") == true {
        return try reply(request, page(anchor: first, later: 2, calls: [call(first, at: "05")]))
      }
      return try reply(request, page(anchor: first, calls: [call(other, at: "09")]))
    }
    let window = try await ConversationWindow(first).load(.around, using: grouped)
    let plan = try #require(window.playback(using: grouped))
    let updates = try #require(plan.updates)
    var iterator = updates.makeAsyncIterator()
    await #expect(throws: ViewerError.conversationChanged) { try await iterator.next() }
    #expect(plan.initial.items == [first])

    let choices = Viewer(server: try Server(origin)) { request in
      try reply(
        request,
        #"{"several":true,"items":[{"key":"\#(other.key)","recording":"\#(other.recording)"}]}"#)
    }
    await #expect(throws: ViewerError.several([other])) {
      try await ConversationWindow(first).load(.around, using: choices)
    }
  }

  private actor RecordedCalls {
    private(set) var sides: [String] = []
    func record(_ side: String) { sides.append(side) }
  }

  private func reference(_ digit: String, recordingDigit: String = "a") -> ItemRef {
    ItemRef(
      key: String(repeating: digit, count: 64),
      recording: String(repeating: recordingDigit, count: 32))
  }

  private func page(anchor: ItemRef, earlier: Int = 0, later: Int = 0, calls: [String]) -> String {
    #"{"several":false,"kind":"call","key":"\#(anchor.key)","recording":"\#(anchor.recording)","earlier":\#(earlier),"later":\#(later),"calls":[\#(calls.joined(separator: ","))]}"#
  }

  private func call(
    _ id: ItemRef, at second: String, duration: String = "null", copyOf: String? = nil,
    encrypted: Bool = false, extras: String = "", alternative: Bool = true
  ) -> String {
    let original = copyOf.map { "\"\($0)\"" } ?? "null"
    let other = alternative ? #", "alternative":{"text":"Another example"}"# : ""
    return
      #"{"key":"\#(id.key)","recording":"\#(id.recording)","title":"Example call","status":"ok","audio":"stored","t":"2025-01-02T12:00:\#(second)Z","seconds":\#(duration),"freq_hz":1000000,"encrypted":\#(encrypted),"copy_of":\#(original),\#(extras)"transcript":{"state":"done","text":"Example"\#(other)}}"#
  }
}
