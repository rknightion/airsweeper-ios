#if DEBUG
  import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  actor ItemEditFixture {
    private static let fixture = ItemEditFixture()
    private static let key = String(repeating: "ab", count: 32)
    private static let recording = String(repeating: "cd", count: 16)
    private let readOnly = ProcessInfo.processInfo.arguments.contains("-edits-read-only")
    private let lostReply = ProcessInfo.processInfo.arguments.contains("-edits-lost-reply")
    private var conflict = ProcessInfo.processInfo.arguments.contains("-edits-conflict")
    private var note = "Note from the phone"
    private var starred = false
    private var records = [
      Record(id: UUID(), kind: "note", before: .null, after: .string("Note from the phone"))
    ]
    private var receipts: [String: Receipt] = [:]

    private struct Record {
      let id: UUID
      let kind: String
      let before, after: Value
      var undone = false

      var summary: [String: Any] {
        [
          "id": id.uuidString.lowercased(), "at": "2025-01-02T12:00:00Z",
          "source": "hand", "edit": ["kind": kind],
          "summary": undone ? "1 of 1 undone" : "1 of 1 changed",
          "counts": [
            "total": 1, "done": undone ? 0 : 1, "unchanged": 0,
            "undone": undone ? 1 : 0, "held": 0, "failed": 0,
          ],
        ]
      }
    }

    private struct Receipt {
      let path: String
      let request: [String: Value]
      let response: Data
    }

    static func reply(to request: URLRequest) async throws -> (Data, URLResponse)? {
      guard ProcessInfo.processInfo.arguments.contains("-fixture-edits") else { return nil }
      return try await fixture.handle(request)
    }

    private func handle(_ request: URLRequest) throws -> (Data, URLResponse)? {
      guard let url = request.url else { throw ViewerError.invalidRequest }
      let item = "/api/v1/items/" + Self.key
      let changes = "/api/v1/changes"
      let data: Data
      var status = 200
      switch (request.httpMethod, url.path) {
      case ("GET", "/api/v1/search"):
        data = Data(
          """
          {"items":[{"key":"\(Self.key)","recording":"\(Self.recording)","title":"Edit fixture call",
           "type":"Example","t":"2025-01-02T12:00:00Z","kind":"call","freq_hz":1000000,
           "checked":"none","encrypted":false,"identities":[],"tags":[]}],"filter":{},"marker":"start",
           "complete":true,"loading":false,"indexing":false,"notes":[]}
          """.utf8)
      case ("GET", item):
        data = Data(
          """
          {"key":"\(Self.key)","recording":"\(Self.recording)","several":false,"type":"Example",
           "kind":"call","moved":false,"encrypted":false,"texts":[],
           "transcripts":[{"state":"done","text":"A parcel arrived today"}],"identities":[
             {"id":"dmr-radio::EX-A","value":"EX-A","scheme":"dmr-radio","role":"sender"},
             {"id":"dmr-group::EX-B","value":"EX-B","scheme":"dmr-group","role":"group"}],
           "heard":[],"call":[],"readings":[],"signal":[],"fields":[],"source":[],
           "position":[],"setup":[],"runs":[],"copies":[],
           "checks":{"payload":[],"corrected":[],"certainty":[],"other":[]},"corrections":[]}
          """.utf8)
      case ("GET", item + "/audio/state"):
        data = Data(#"{"original":{"state":"missing"},"cleaned":{"state":"missing"}}"#.utf8)
      case ("GET", "/api/v1/edits/items/" + Self.key):
        data = try JSONSerialization.data(withJSONObject: [
          "available": true, "writable": !readOnly, "favourite": starred, "note": note,
          "tags": [
            [
              "id": "00000000-0000-4000-8000-000000000001", "name": "Example tag", "manual": true,
              "automatic": true,
            ]
          ],
        ])
      case ("GET", "/api/v1/openapi.json"):
        data = Data(
          """
          {"paths":{
           "/api/v1/changes":{"post":{"parameters":[{"in":"header","name":"Idempotency-Key"}]}},
           "/api/v1/changes/{id}/undo":{"post":{"parameters":[{"in":"header","name":"Idempotency-Key"}]}}
          }}
          """.utf8)
      case ("GET", changes):
        data = try JSONSerialization.data(withJSONObject: ["changes": records.map(\.summary)])
      case ("GET", _) where url.path.hasPrefix(changes + "/"):
        let id = UUID(uuidString: url.lastPathComponent)
        guard let record = records.first(where: { $0.id == id }) else {
          throw ViewerError.invalidRequest
        }
        data = try details(record)
      case ("POST", _) where url.path == changes || url.path.hasPrefix(changes + "/"):
        (data, status) = try write(request, path: url.path, changes: changes)
      default: return nil
      }
      let response = HTTPURLResponse(
        url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
      return (data, response)
    }

    private func write(_ request: URLRequest, path: String, changes: String) throws -> (Data, Int) {
      guard !readOnly, let key = request.value(forHTTPHeaderField: "Idempotency-Key"),
        let body = request.httpBody
      else { throw ViewerError.invalidRequest }
      let fields = try JSONDecoder().decode([String: Value].self, from: body)
      if let receipt = receipts[key] {
        guard receipt.path == path, receipt.request == fields else {
          throw ViewerError.invalidRequest
        }
        return (receipt.response, 200)
      }
      let record: Record
      if path == changes, case .string(let kind) = fields["kind"], let value = fields["value"] {
        let before: Value
        switch kind {
        case "note":
          if conflict {
            conflict = false
            note = "Note from the viewer"
          }
          before = .string(note)
          guard fields["was"] == before else {
            let problem: [String: Value] = [
              "code": .string("changed_meanwhile"), "message": .string("Changed"),
              "retry": .bool(false), "current": before, "yours": value,
            ]
            return (try JSONEncoder().encode(["error": problem]), 409)
          }
          note = value == .null ? "" : value.display
        case "favourite":
          // In the lost reply scenario only the original key can confirm the write.
          if lostReply && !receipts.isEmpty { throw ViewerError.invalidRequest }
          before = starred ? .bool(true) : .null
          starred = value == .bool(true)
        default: throw ViewerError.invalidRequest
        }
        record = Record(id: UUID(), kind: kind, before: before, after: value)
        records.insert(record, at: 0)
      } else if path.hasSuffix("/undo"),
        let id = UUID(
          uuidString: String(path.dropLast("/undo".count).split(separator: "/").last ?? "")),
        let index = records.firstIndex(where: { $0.id == id && !$0.undone })
      {
        records[index].undone = true
        record = records[index]
        if record.kind == "favourite" { starred = record.before == .bool(true) }
        if record.kind == "note" { note = record.before == .null ? "" : record.before.display }
      } else {
        throw ViewerError.invalidRequest
      }
      let response = try details(record)
      receipts[key] = Receipt(path: path, request: fields, response: response)
      if lostReply && path == changes { throw URLError(.networkConnectionLost) }
      return (response, 200)
    }

    private func details(_ record: Record) throws -> Data {
      let fields: [String: Value] = [
        "kind": .string(record.kind), "subject": .string(""),
        "result": .string(record.undone ? "undone" : "done"),
        "before": record.before, "after": record.after,
      ]
      let outcome = try JSONSerialization.jsonObject(with: JSONEncoder().encode(fields))
      var result = record.summary
      result["changes"] = [outcome]
      return try JSONSerialization.data(withJSONObject: result)
    }
  }
#endif
