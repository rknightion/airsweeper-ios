#if DEBUG
  import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  actor EntityViewerFixture {
    static let shared = EntityViewerFixture()
    private let radio = "dmr-radio::EX-R1"
    private let group = "dmr-group::EX-G1"
    private let sensor = "example-sensor::EX-S1"
    private let meter = "example-meter::EX-M1"
    private let record = String(repeating: "a", count: 32)
    private let call = String(repeating: "c", count: 64)
    private let first = "00000000-0000-4000-8000-000000000001"
    private let second = "00000000-0000-4000-8000-000000000002"
    private var refused = false
    private var accepted = false
    private var sentTransientError = false
    private var rejectedDirectoryTabs: Set<String> = []

    func reply(to request: URLRequest) throws -> (Data, URLResponse)? {
      guard ProcessInfo.processInfo.arguments.contains("-fixture-entities"),
        let url = request.url
      else { return nil }
      let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
      let text: String
      var status = 200
      switch (request.httpMethod, url.path) {
      case ("GET", "/api/v1/day"):
        text = day
      case ("GET", "/api/v1/identities/one"):
        guard let id = query["id"], id == radio || id == group else {
          throw ViewerError.invalidRequest
        }
        text = activity(id)
      case ("GET", "/api/v1/edits/suggestions"):
        guard let subject = query["subject"], subject == radio || subject == group else {
          return nil
        }
        text = suggestions(subject)
      case ("POST", "/api/v1/edits/suggestions/\(first)"):
        try requireDecision(request, "refuse")
        guard !refused, !accepted else { throw ViewerError.invalidRequest }
        refused = true
        text = #"{"refused":true}"#
      case ("POST", "/api/v1/edits/suggestions/\(second)"):
        try requireDecision(request, "accept")
        guard !accepted else { throw ViewerError.invalidRequest }
        accepted = true
        text = """
          {"id":"\(second)","at":"2025-01-02T12:00:00Z","summary":"Example name","source":"Fixture",
           "counts":{"total":1,"done":1,"unchanged":0,"undone":0,"held":0,"failed":0}}
          """
      case ("GET", "/api/v1/search") where query["filter"]?.contains(radio) == true:
        text = """
          {"items":[{"key":"\(call)","recording":"\(record)","title":"Workshop check", "type":"Example",
           "t":"2025-01-02T12:00:00Z","kind":"call","freq_hz":1000000,"checked":"none",
           "encrypted":false,"identities":[],"tags":[]}],"filter":{},"marker":"start",
           "complete":true,"loading":false,"indexing":false,"notes":[]}
          """
      case ("GET", "/api/v1/devices")
      where query["device"] == nil
        && ProcessInfo.processInfo.arguments.contains("-fixture-device-paging"):
        (text, status) = try directory(tab: query["tab"] ?? "", after: query["after"])
      case ("GET", "/api/v1/devices"):
        let meters = query["tab"] == "meters"
        guard
          query["device"] != sensor || query["from"] == nil
            || query["from"] == "2025-01-02T00:00:00.000000Z",
          query["to"] == nil || query["to"] == "2025-01-03T00:00:00.000000Z"
        else { throw ViewerError.invalidRequest }
        text = devices(meters: meters, requested: query["device"])
      default: return nil
      }
      guard
        let response = HTTPURLResponse(
          url: url, statusCode: status, httpVersion: nil, headerFields: nil)
      else { throw ViewerError.invalidRequest }
      return (Data(text.utf8), response)
    }

    private func requireDecision(_ request: URLRequest, _ action: String) throws {
      guard let body = request.httpBody,
        let fields = try? JSONDecoder().decode([String: String].self, from: body),
        fields == ["action": action],
        request.value(forHTTPHeaderField: "Origin") == "https://fixture.invalid"
      else { throw ViewerError.invalidRequest }
    }

    private var day: String {
      """
      {"date":"2025-01-02","calendar":[],"from":"2025-01-02T00:00:00Z","to":"2025-01-03T00:00:00Z",
       "loading":false,"history":0,"state":"ready","page":{
       "recordings":1,"incomplete":0,"seconds":3600,"counts":{"call":2,"message":0,"signal":0,"frame":4,"positions":0},
       "channels":[],"first":{
       "talkgroup":{"total":1,"items":[{"t":"2025-01-02T12:00:00Z","id":"\(group)","value":"EX-G1"}]},
       "device":{"total":0,"items":[]},"protocol":{"total":0,"items":[]},"unknown":{"total":0,"items":[]}},
       "conversations":[{"key":"\(call)","rec":"\(record)","t":"2025-01-02T12:00:00Z","hz":1000000,
       "seconds":24,"calls":2,"speakers":2,"most":true,"longest":true}],
       "devices":[{"id":"\(sensor)","scheme":"example-sensor","value":"EX-S1","reports":5,"total":1}],
       "pictures":[],"bands":[{"low":950000,"high":1050000,"total":1,"seconds":3600}],"absent":[]}}
      """
    }

    private func activity(_ id: String) -> String {
      let isRadio = id == radio
      let value = isRadio ? "EX-R1" : "EX-G1"
      let name = isRadio && accepted ? #", "name":"Workshop radio""# : ""
      let peer = isRadio ? group : radio
      let values = isRadio ? [3: 1, 9: 1, 12: 2, 17: 1, 20: 1] : [10: 1, 12: 2, 18: 3]
      let hours = (0..<24).map { String(values[$0, default: 0]) }.joined(separator: ",")
      let zero = Array(repeating: "0", count: 24).joined(separator: ",")
      let week = [hours] + Array(repeating: zero, count: 6)
      return """
        {"identity":{"id":"\(id)","value":"\(value)"\(name)},"events":6,
         "kinds":[{"kind":"call","events":2},{"kind":"frame","events":4}],"loading":false,"state":"exact",
         "met":[{"id":"\(peer)","value":"\(isRadio ? "EX-G1" : "EX-R1")","events":2}],"met_count":1,
         "hourly":[\(week.map { "[\($0)]" }.joined(separator: ","))]}
        """
    }

    private func suggestions(_ subject: String) -> String {
      func possible(_ id: String, _ name: String) -> String {
        """
        {"id":"\(id)","name":"\(name)","source":"Invented log","context_only":false,
         "for":["Same workshop task"],"against":["Only one recording"]}
        """
      }
      let choices =
        subject == group
        ? [possible(first, "Example crew")]
        : accepted
          ? []
          : ((refused ? [] : [possible(first, "Garden radio")]) + [
            possible(second, "Workshop radio")
          ])
      return """
        {"writable":\(subject == radio), "suggestions":[{"subject":"\(subject)","candidates":[\(choices.joined(separator: ","))]}]}
        """
    }

    private func directory(tab: String, after: String?) throws -> (String, Int) {
      func page(_ name: String, _ id: String, _ cursor: String? = nil) -> (String, Int) {
        let next = cursor.map { ",\"after\":\"\($0)\"" } ?? ""
        return (
          """
          {"devices":[{"device":{"id":"example-device::\(id)","value":"\(id)","name":"\(name)"},
           "receptions":1,"readings":0,"last_heard":{"key":"\(call)","recording":"\(record)",
           "t":"2025-01-02T16:00:00Z","checked":"passed","reading_state":"missing"}}],
           "recent":[],"series":[],"more_series":false\(next)}
          """, 200
        )
      }
      switch (tab, after) {
      case ("sensors", nil):
        return rejectedDirectoryTabs.contains(tab)
          ? page("Updated workshop sensor", "EX-S3")
          : page("Workshop sensor", "EX-S1", "sensor+two")
      case ("sensors", "sensor+two"):
        if sentTransientError { return page("Extra sensor", "EX-S2", "sensor+three") }
        sentTransientError = true
        return (
          #"{"error":{"code":"unavailable","message":"Sensor page temporarily unavailable","retry":true}}"#,
          503
        )
      case ("sensors", "sensor+three"):
        rejectedDirectoryTabs.insert(tab)
        return (
          #"{"error":{"code":"list_expired","message":"Sensor page expired","retry":false}}"#, 410
        )
      case ("meters", nil):
        return rejectedDirectoryTabs.contains(tab)
          ? page("Updated practice meter", "EX-M2") : page("Practice meter", "EX-M1", "meter+two")
      case ("meters", "meter+two"):
        rejectedDirectoryTabs.insert(tab)
        return (
          #"{"error":{"code":"other_search","message":"Meter page belongs to another search","retry":false}}"#,
          409
        )
      default: throw ViewerError.invalidRequest
      }
    }

    private func devices(meters: Bool, requested: String?) -> String {
      let id = meters ? meter : sensor
      guard requested == nil || requested == id else {
        return #"{"devices":[],"recent":[],"series":[],"more_series":false}"#
      }
      let value = meters ? "EX-M1" : "EX-S1"
      let name = meters ? "Practice meter" : "Workshop sensor"
      let unit = meters ? "Wh" : "°C"
      let reading = meters ? "energy" : "temperature"
      let last = """
        {"key":"\(call)","recording":"\(record)","t":"2025-01-02T16:00:00Z","checked":"passed",
         "reading_state":"measured","name":"\(reading)","unit":"\(unit)","value":12}
        """
      let missing = """
        {"key":"\(call)","recording":"\(record)","t":"2025-01-02T11:00:00Z","checked":"passed","reading_state":"missing"}
        """
      let points = [("08", 10), ("09", 18), ("15", 22), ("16", 12)].map { hour, n in
        """
        {"key":"\(call)","recording":"\(record)","t":"2025-01-02T\(hour):00:00Z","checked":"passed","value":\(n),"break_before":false}
        """
      }
      let measures =
        meters
        ? """
        "points":[],"buckets":[{"t":"2025-01-02T09:00:00Z","until":"2025-01-02T10:00:00Z","min":10,"max":18,"samples":150},
        {"t":"2025-01-02T15:00:00Z","until":"2025-01-02T16:00:00Z","min":20,"max":28,"samples":150}]
        """ : "\"points\":[\(points.joined(separator: ","))]"
      let count = meters ? 300 : 4
      let series = """
        {"name":"\(reading)","unit":"\(unit)","readings":\(count),\(measures)}
        """
      return """
        {"devices":[{"device":{"id":"\(id)","value":"\(value)","name":"\(name)"},
         "receptions":\(count + 1),"readings":\(count),"last_heard":\(last),"last_measured":\(last)}],
         "recent":[\(requested == nil ? "" : "\(last),\(missing)")],
         "series":[\(requested == nil ? "" : series)],"more_series":false}
        """
    }
  }
#endif
