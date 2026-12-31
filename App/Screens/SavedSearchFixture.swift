#if DEBUG
  import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  actor SavedSearchFixture {
    static let session = SavedSearchFixture()
    static var enabled: Bool {
      ProcessInfo.processInfo.arguments.contains("-fixture-saved-searches")
    }

    private let searchID = "10000000-0000-4000-8000-000000000001"
    private let newID = "10000000-0000-4000-8000-000000000002"
    private let followID = "20000000-0000-4000-8000-000000000001"
    private let newFollowID = "20000000-0000-4000-8000-000000000002"
    private var added: [String: Value]?
    private var renamedSeed: String?
    private var followed: String?
    private var marked = false
    private var changed = false

    func reply(_ request: URLRequest) throws -> (Data, URLResponse)? {
      guard let url = request.url else { return nil }
      let method = request.httpMethod
      let submittedTest = ProcessInfo.processInfo.arguments.contains(
        "-fixture-save-submitted-search")
      let submittedWords = "example tone"
      let savedPath = "/api/v1/edits/saved-searches"
      let followPath = "/api/v1/follows"
      let key = "0123456789abcdef0123456789abcdef"
      let rec = "abcdef0123456789abcdef0123456789"
      let item = "\"key\":\"\(key)\",\"rec\":\"\(rec)\""
      let sample: [String: Value] = [
        "id": .string(searchID), "name": .string(renamedSeed ?? "Example watch"),
        "filters": .object(["kind": .array([.string("call")])]), "sort": .string("oldest"),
      ]
      var status = 200
      let data: Data
      switch (method, url.path) {
      case ("GET", "/api/v1/search") where submittedTest:
        let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        guard fields?.first(where: { $0.name == "q" })?.value == submittedWords else { return nil }
        let reply = try ViewerFixture.orderReply(url).replacingOccurrences(
          of: #""title":"Test call""#, with: #""title":"Submitted search result""#)
        data = Data(reply.utf8)
      case ("GET", savedPath):
        let payload = [Value.object(sample)] + (added.map { [Value.object($0)] } ?? [])
        data = try JSONEncoder().encode(["searches": payload])
      case ("POST", savedPath):
        guard let body = request.httpBody else { throw ViewerError.invalidRequest }
        var draft = try JSONDecoder().decode([String: Value].self, from: body)
        let conditions = submittedTest ? ["audio", "transcript"] : ["transcript"]
        guard draft["sort"] == .string("longest"), case .object(let filters) = draft["filters"],
          filters["kind"] == .array([.string("call")]),
          filters["has"] == .array(conditions.map(Value.string)),
          filters["call_visibility"] == .array([.string("visible")]),
          !submittedTest || filters["q"] == .array([.string(submittedWords)])
        else { throw ViewerError.invalidRequest }
        draft["id"] = .string(newID)
        added = draft
        status = 201
        data = try JSONEncoder().encode(["saved": draft])
      case ("POST", "\(savedPath)/\(searchID)/rename"):
        guard let body = request.httpBody else { throw ViewerError.invalidRequest }
        let draft = try JSONDecoder().decode([String: Value].self, from: body)
        guard draft["previous"] == .object(sample), case .string(let name) = draft["name"] else {
          throw ViewerError.invalidRequest
        }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-fixture-rename-old-viewer") {
          status = 404
          data = Data(#"{"error":{"code":"not_found","message":"Not found.","retry":false}}"#.utf8)
        } else if arguments.contains("-fixture-rename-stale"), renamedSeed == nil {
          renamedSeed = "Example revised elsewhere"
          status = 409
          data = Data(
            #"{"error":{"code":"changed_meanwhile","message":"Changed.","retry":false}}"#.utf8)
        } else {
          renamedSeed = name
          var saved = sample
          saved["name"] = .string(name)
          data = try JSONEncoder().encode(
            [
              "id": .string("30000000-0000-4000-8000-000000000001"),
              "at": .string("2025-01-02T13:00:00Z"), "source": .string("hand"),
              "summary": .string("Renamed"), "saved": .object(saved),
              "counts": .object([
                "total": .integer(1), "done": .integer(1), "unchanged": .integer(0),
                "undone": .integer(0), "held": .integer(0), "failed": .integer(0),
              ]),
            ] as [String: Value])
        }
      case ("DELETE", "\(savedPath)/\(newID)"):
        guard let body = request.httpBody,
          try JSONDecoder().decode([String: Value].self, from: body) == added
        else { throw ViewerError.invalidRequest }
        added = nil
        data = Data(
          """
          {"id":"\(newID)","at":"2025-01-02T13:00:00Z","source":"hand","summary":"Removed",
           "counts":{"total":1,"done":1,"unchanged":0,"undone":0,"held":0,"failed":0}}
          """.utf8)
      case ("GET", followPath):
        var list = [["id": followID, "name": "Example watch"]]
        if let followed { list.append(["id": newFollowID, "name": followed]) }
        data = try JSONEncoder().encode(["follows": list])
      case ("POST", followPath):
        guard let body = request.httpBody else { throw ViewerError.invalidRequest }
        let draft = try JSONDecoder().decode([String: String].self, from: body)
        guard let name = draft["name"], let filter = draft["filter"],
          try JSONDecoder().decode([String: Value].self, from: Data(filter.utf8))["kinds"]
            == .array([.string("call")])
        else { throw ViewerError.invalidRequest }
        followed = name
        status = 201
        data = Data(#"{"id":"\#(newFollowID)"}"#.utf8)
      case ("GET", "\(followPath)/\(followID)"):
        let marker = changed ? "updated" : "initial"
        let queue = marked ? "[]" : "[{\(item)}]"
        let previews =
          marked
          ? "[]" : "[{\(item),\"kind\":\"call\",\"t\":\"2025-01-02T12:00:00Z\",\"late\":false}]"
        let date = marked ? #""2025-01-02T13:00:00Z""# : "null"
        data = Data(
          """
          {"name":"Example watch","marker":"\(marker)","marked":\(date),"unseen_calls":\(marked ? 0 : 1),
           "audible_calls":\(marked ? 0 : 1),"loading":false,"queue":\(queue),"items":\(previews)}
          """.utf8)
      case ("POST", "\(followPath)/\(followID)/seen"):
        guard let body = request.httpBody,
          let marker = try JSONDecoder().decode([String: String].self, from: body)["marker"]
        else { throw ViewerError.invalidRequest }
        if !changed && marker == "initial" {
          changed = true
          status = 409
          data = Data(
            #"{"error":{"code":"stale","message":"Refresh this list.","retry":false}}"#.utf8)
        } else if changed && marker == "updated" && !marked {
          marked = true
          data = Data(#"{"marked":"2025-01-02T13:00:00Z"}"#.utf8)
        } else {
          throw ViewerError.invalidRequest
        }
      default: return nil
      }
      guard
        let response = HTTPURLResponse(
          url: url, statusCode: status, httpVersion: nil, headerFields: nil)
      else { throw ViewerError.invalidRequest }
      return (data, response)
    }
  }
#endif
