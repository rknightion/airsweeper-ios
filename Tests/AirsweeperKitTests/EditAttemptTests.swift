import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@Suite struct EditAttemptTests {
  private struct Wire: Equatable, Sendable {
    let key, path: String
    let body: [String: Value]

    init(_ request: URLRequest) throws {
      #expect(request.httpMethod == "POST")
      #expect(request.value(forHTTPHeaderField: "Origin") == origin)
      key = try #require(request.value(forHTTPHeaderField: "Idempotency-Key"))
      path = try #require(request.url?.path)
      body = try JSONDecoder().decode([String: Value].self, from: #require(request.httpBody))
    }
  }

  private actor Requests {
    var writes: [Wire] = []
    func record(_ request: URLRequest) throws -> Int {
      writes.append(try Wire(request))
      return writes.count
    }
  }

  private static let described = """
    {"paths":{
      "/api/v1/changes":{"post":{"parameters":[{"in":"header","name":"Idempotency-Key"}]}},
      "/api/v1/changes/{id}/undo":{"post":{"parameters":[{"in":"header","name":"Idempotency-Key"}]}}
    }}
    """

  @Test func lostEditReusesOriginPathBodyAndKey() async throws {
    let requests = Requests()
    let id = UUID()
    let viewer = Viewer(server: try Server(origin)) { request in
      if request.url?.path == "/api/v1/openapi.json" { return try reply(request, Self.described) }
      if try await requests.record(request) == 1 { throw URLError(.networkConnectionLost) }
      return try reply(request, Self.receipt(id))
    }
    let attempt = EditAttempt(.save(.favourite(location, true)), using: viewer)
    guard case .unconfirmed(canRetry: true) = await attempt.send() else {
      Issue.record("Lost reply was not offered as a same-request retry")
      return
    }
    #expect(await requests.writes.count == 1)
    for _ in 0..<2 {
      guard case .confirmed(.completed(let change)) = await attempt.send() else {
        Issue.record("The receipt was not recovered")
        return
      }
      #expect(change.id == id)
    }
    let writes = await requests.writes
    #expect(writes.count == 2 && writes.first == writes.last)
  }

  @Test func queuedUndoReusesKeyAfterUnreadableReply() async throws {
    let requests = Requests()
    let id = UUID()
    let job = UUID()
    let viewer = Viewer(server: try Server(origin)) { request in
      if request.url?.path == "/api/v1/openapi.json" { return try reply(request, Self.described) }
      if try await requests.record(request) == 1 { return try reply(request, "not JSON") }
      return try reply(request, #"{"id":"\#(id)","job":"\#(job)"}"#, status: 202)
    }
    let attempt = EditAttempt(.undo(id), using: viewer)
    guard case .unconfirmed(canRetry: true) = await attempt.send(),
      case .confirmed(.queued(let recovered, let pending)) = await attempt.send()
    else {
      Issue.record("A queued undo did not recover its receipt")
      return
    }
    #expect(recovered == id && pending == job)
    let writes = await requests.writes
    #expect(writes.count == 2 && writes.first == writes.last)
    #expect(writes.first?.path == "/api/v1/changes/\(id.uuidString.lowercased())/undo")
    #expect(writes.first?.body.isEmpty == true)
  }

  @Test(arguments: [false, true]) func noReplayWithoutLiveReceiptWindow(expired: Bool) async throws
  {
    let requests = Requests()
    let viewer = Viewer(server: try Server(origin)) { request in
      if request.url?.path == "/api/v1/openapi.json" {
        return try reply(request, expired ? Self.described : #"{"paths":{}}"#)
      }
      _ = try await requests.record(request)
      throw URLError(.timedOut)
    }
    let attempt = EditAttempt(
      .save(.favourite(location, true)), using: viewer, replayFor: .seconds(expired ? -1 : 100))
    for _ in 0..<2 {
      guard case .unconfirmed(canRetry: false) = await attempt.send() else {
        Issue.record("A write was replayable without a live receipt window")
        return
      }
    }
    #expect(await requests.writes.count == 1)
  }

  @Test func downgradeStopsReplay() async throws {
    let requests = Requests()
    let viewer = Viewer(server: try Server(origin)) { request in
      if request.url?.path == "/api/v1/openapi.json" {
        let first = await requests.writes.isEmpty
        return try reply(request, first ? Self.described : #"{"paths":{}}"#)
      }
      _ = try await requests.record(request)
      throw URLError(.networkConnectionLost)
    }
    let attempt = EditAttempt(.save(.favourite(location, true)), using: viewer)
    guard case .unconfirmed(canRetry: true) = await attempt.send(),
      case .unconfirmed(canRetry: false) = await attempt.send()
    else {
      Issue.record("An older viewer did not stop the retry")
      return
    }
    #expect(await requests.writes.count == 1)
  }

  @Test func conflictNeedsExplicitReplacementWithNewBaselineAndKey() async throws {
    let requests = Requests()
    let viewer = Viewer(server: try Server(origin)) { request in
      if request.url?.path == "/api/v1/openapi.json" { return try reply(request, Self.described) }
      if try await requests.record(request) == 1 {
        return try reply(
          request,
          #"{"error":{"code":"changed_meanwhile","message":"Changed","retry":false,"current":"newer","yours":null}}"#,
          status: 409)
      }
      return try reply(request, Self.receipt(UUID()))
    }
    let edit = Edit.note(location, was: "old", value: nil)
    let attempt = EditAttempt(.save(edit), using: viewer)
    guard case .conflict(let versions) = await attempt.send() else {
      Issue.record("The viewer’s versions were not compared")
      return
    }
    #expect(versions.current == .string("newer") && versions.yours == .null)
    _ = await attempt.send()
    #expect(await requests.writes.count == 1)
    let replacement = try #require(edit.confirmedReplacement(versions))
    guard case .confirmed = await EditAttempt(.save(replacement), using: viewer).send() else {
      Issue.record("Explicit replacement was not confirmed")
      return
    }
    let writes = await requests.writes
    #expect(writes.map(\.body["was"]) == [.string("old"), .string("newer")])
    #expect(writes.map(\.body["value"]) == [.null, .null])
    #expect(writes.first?.key != writes.last?.key)
  }

  @Test func onlyAdvertisedWritableItemsCanBeEdited() throws {
    for (body, writable) in [
      (#"{"available":false,"writable":true}"#, false),
      (#"{"available":true}"#, false),
      (#"{"available":true,"writable":false}"#, false),
      (#"{"available":true,"writable":true}"#, true),
    ] {
      let edits: Edits = try Viewer.decode(Data(body.utf8))
      #expect(edits.canWrite == writable)
    }
  }

  @Test func transcriptBaselineAndNamedRoles() throws {
    let body = """
      {"key":"\(location.key)","recording":"\(location.recording)","type":"Example",
       "kind":"call","moved":false,"encrypted":false,"texts":[],
       "transcripts":[{"state":"done","text":"Automatic words"}],"identities":[
         {"id":"dmr-radio::EX-A","value":"EX-A","scheme":"dmr-radio"},
         {"id":"dmr-group::EX-B","value":"EX-B","scheme":"dmr-group"},
         {"id":"device::EX-C","value":"EX-C","scheme":"device"}],
       "heard":[],"call":[],"readings":[],"signal":[],"fields":[],"source":[],
       "position":[],"setup":[],"runs":[],"copies":[],
       "checks":{"payload":[],"corrected":[],"certainty":[],"other":[]},"corrections":[]}
      """
    let automatic: Item = try Viewer.decode(Data(body.utf8))
    let first = try #require(automatic.transcriptEdit)
    #expect(automatic.identities.map(\.nameRole) == [.radio, .talkgroup, nil])
    #expect(first.original == "Automatic words" && first.saved == nil)
    let correctedBody = body.replacingOccurrences(
      of: #""corrections":[]"#,
      with:
        #""corrections":[{"field":"transcript","label":"Transcript","original":"Automatic words","corrected":"Saved words","at":"2025-01-02T12:00:00Z"}]"#
    )
    let corrected: Item = try Viewer.decode(Data(correctedBody.utf8))
    let second = try #require(corrected.transcriptEdit)
    #expect(second.saved == "Saved words")
    for (edit, expectedWas, expectedValue) in [
      (first.correction(to: "New words"), Value.null, Value.string("New words")),
      (second.correction(to: nil), .string("Saved words"), .null),
    ] {
      let fields = try JSONDecoder().decode([String: Value].self, from: JSONEncoder().encode(edit))
      #expect(fields["subject"] == .string("transcript"))
      #expect(fields["was"] == expectedWas && fields["value"] == expectedValue)
    }
  }

  private static func receipt(_ id: UUID) -> String {
    """
    {"id":"\(id)","at":"2025-01-02T12:00:00Z","summary":"1 of 1 changed","source":"hand",
     "counts":{"total":1,"done":1,"unchanged":0,"undone":0,"held":0,"failed":0}}
    """
  }
}
