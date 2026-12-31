import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@Suite struct EntityReportTests {
  @Test func exactIdentityAndHourBins() async throws {
    let first = [0, 2] + Array(repeating: 0, count: 22)
    let second = [1, 3] + Array(repeating: 0, count: 22)
    let grid = [first, second] + Array(repeating: Array(repeating: 0, count: 24), count: 5)
    let hours = String(decoding: try JSONEncoder().encode(grid), as: UTF8.self)
    let subject = "example-radio::EX%2F+1"
    let viewer = Viewer(server: try Server(origin)) { request in
      let url = try #require(request.url)
      let fields = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
      if url.path == "/api/v1/identities/one" {
        #expect(fields == [URLQueryItem(name: "id", value: subject)])
        return try reply(
          request,
          """
          {"identity":{"id":"\(subject)","value":"EX/+1","name":"Example radio"},
           "events":6,"kinds":[{"kind":"call","events":3}],"loading":false,"state":"exact",
           "met":[{"id":"example-group::EX-1","value":"EX-1","events":4,"sent":2,"received":2}],
           "met_count":1,"hourly":\(hours)}
          """)
      }
      #expect(url.path == "/api/v1/search")
      let filter = try #require(fields.first { $0.name == "filter" }?.value)
      let decoded = try JSONDecoder().decode([String: Value].self, from: Data(filter.utf8))
      #expect(decoded["kinds"] == .array([.string("call")]))
      #expect(decoded["identities"] == .array([.object(["id": .string(subject)])]))
      #expect(fields.first { $0.name == "after" }?.value == "opaque+cursor")
      return try reply(
        request,
        #"{"items":[],"filter":{},"marker":"start","complete":true,"loading":false,"indexing":false,"notes":[]}"#
      )
    }
    let report = try await viewer.identityActivity(subject)
    #expect(report.events == 6)
    #expect(report.met.first?.received == 2)
    #expect(report.hoursUTC == [1, 5] + Array(repeating: 0, count: 22))
    let query = try #require(report.callSearch)
    let page = try await viewer.calls(query, after: "opaque+cursor")
    #expect(page.after == nil)
  }

  @Test func noFabricatedHourlyCounts() throws {
    for suffix in ["", #", "hourly":[[3]]"#] {
      let data = Data(
        """
        {"identity":{"value":"EX-1"},"events":3,"kinds":[],"met":[],"loading":false,"state":"exact"\(suffix)}
        """.utf8)
      let report: IdentityActivity = try Viewer.decode(data)
      #expect(report.hoursUTC == nil)
      #expect(report.callSearch == nil)
    }
  }

  @Test func gapsDoNotJoinOrBecomeZero() throws {
    func point(_ hour: String, _ value: Int, _ breaks: String = "") -> String {
      """
      {"key":"k","recording":"r","t":"2025-01-02T\(hour):00:00Z","checked":"passed","value":\(value)\(breaks)}
      """
    }
    let points = [
      point("00", 0), point("01", 1), point("03", 3), point("04", 4, #", "break_before":true"#),
      point("10", 10), point("17", 17), point("18", 18),
    ]
    let data = Data(
      """
      {"devices":[],"next":"legacy","more_series":false,
       "recent":[{"key":"m","recording":"r","t":"2025-01-02T02:00:00Z","checked":"passed","reading_state":"missing"}],
       "series":[{"name":"temperature","unit":"C","readings":7,"points":[\(points.reversed().joined(separator: ","))]},
                 {"name":"energy","unit":"Wh","readings":300,"points":[],"buckets":[
                   {"t":"2025-01-02T00:00:00Z","until":"2025-01-02T04:00:00Z","min":0,"max":12,"samples":300}]}]}
      """.utf8)
    let page: Devices = try Viewer.decode(data)
    #expect(page.after == "legacy")
    #expect(page.recent.first?.value == nil)
    let series = try #require(page.series.first)
    #expect(
      series.segments(recent: page.recent).map { $0.map(\.value) } == [
        [0, 1], [3], [4, 10], [17, 18],
      ])
    #expect(series.buckets == nil)
    #expect(page.series.last?.buckets?.first?.max == 12)
    #expect(page.series.last?.segments(recent: []).isEmpty == true)
  }

  @Test func dayUsesExactIDAndBothServerTabs() async throws {
    let subject = "example-meter::EX-S1"
    let viewer = Viewer(server: try Server(origin)) { request in
      let url = try #require(request.url)
      #expect(url.path == "/api/v1/devices")
      let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
      let params = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value) })
      #expect(params["device"] == subject)
      #expect(params["from"] == "2025-01-02T00:00:00.000000Z")
      #expect(params["to"] == "2025-01-03T00:00:00.000000Z")
      let tab = try #require(items.first { $0.name == "tab" }?.value)
      #expect(["meters", "sensors"].contains(tab))
      let device = """
        {"device":{"id":"\(subject)","value":"EX-S1"},"receptions":1,"readings":0,
         "last_heard":{"key":"k","recording":"r","t":"2025-01-02T02:00:00Z","checked":"passed","reading_state":"missing"}}
        """
      return try reply(
        request,
        """
        {"devices":[\(tab == "meters" ? device : "")],"more_series":false,"recent":[],"series":[]}
        """)
    }
    let format = Date.ISO8601FormatStyle()
    let reports = try await viewer.deviceReports(
      subject, from: format.parse("2025-01-02T00:00:00Z"), to: format.parse("2025-01-03T00:00:00Z"))
    #expect(reports.map(\.tab) == [.meters])
    #expect(reports.first?.device.device.id == subject)
  }

  @Test func suggestionCommandsUseSharedWriteTransport() async throws {
    let id = UUID()
    let subject = "example-group::EX-1"
    let viewer = Viewer(server: try Server(origin)) { request in
      if request.httpMethod == "GET" {
        #expect(request.url?.path == "/api/v1/edits/suggestions")
        #expect(request.url?.query == "subject=\(subject)")
        return try reply(
          request,
          """
          {"writable":true,"suggestions":[{"subject":"\(subject)","candidates":[
            {"id":"\(id)","name":"Example group","source":"Fixture","context_only":false,"for":["Example reason"],"against":[]},
            {"id":"\(UUID())","name":null,"source":"Fixture","context_only":true,"for":[],"against":[]}
          ]}]}
          """)
      }
      #expect(request.httpMethod == "POST")
      #expect(request.url?.path == "/api/v1/edits/suggestions/\(id.uuidString.lowercased())")
      #expect(request.value(forHTTPHeaderField: "Origin") == origin)
      #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
      let body = try #require(request.httpBody)
      let fields = try JSONDecoder().decode([String: String].self, from: body)
      #expect(fields.count == 1)
      switch fields["action"] {
      case "accept":
        return try reply(
          request,
          """
          {"id":"\(id)","at":"2025-01-02T12:00:00Z","summary":"Name","source":"Fixture",
           "counts":{"total":1,"done":1,"unchanged":0,"undone":0,"held":0,"failed":0}}
          """)
      case "refuse": return try reply(request, #"{"refused":true}"#)
      default: throw ViewerError.invalidRequest
      }
    }
    let result = try #require(await viewer.nameSuggestions(for: subject))
    #expect(result.writable == true)
    #expect(result.suggestions.first?.candidates?.map(\.canAccept) == [true, false])
    guard case .accepted(let change) = try await viewer.decideNameSuggestion(id, .accept),
      case .refused = try await viewer.decideNameSuggestion(id, .refuse)
    else {
      Issue.record("Unexpected decision result")
      return
    }
    #expect(change.id == id)
  }

  @Test func supportsOlderViewerAndDoesNotReplayDecisions() async throws {
    actor Attempts {
      var count = 0
      func append() { count += 1 }
    }
    let attempts = Attempts()
    let viewer = Viewer(server: try Server(origin)) { request in
      if request.httpMethod == "GET" {
        return try reply(request, "Not Found", status: 404)
      }
      await attempts.append()
      throw URLError(.networkConnectionLost)
    }
    #expect(try await viewer.nameSuggestions(for: "example-group::EX-1") == nil)
    await #expect(throws: ViewerError.writeUnconfirmed) {
      try await viewer.decideNameSuggestion(UUID(), .refuse)
    }
    #expect(await attempts.count == 1)
  }
}
