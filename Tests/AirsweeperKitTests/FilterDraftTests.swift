import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@Suite struct FilterDraftTests {
  @Test func exactFrequenciesUseWholeHertz() throws {
    var draft = SearchOptions()
    for (input, expected) in [
      (" 446,006250 ", 446_006_250), ("0.000001", 1), ("9999999.999999", 9_999_999_999_999),
    ] {
      draft.frequencyMHz = input
      let wire = try fields(draft.search("", scope: .everything))
      #expect(
        wire["frequencies"]
          == .array([.object(["hz": .integer(Int64(expected)), "tolerance": .integer(0)])]))
    }
    draft.frequencyMHz = "446.100000"
    draft.belowMHz = "446.1"
    let equal = try draft.search("", scope: .calls)
    guard case .exact(let hz, _) = equal.filter.frequencies?.first else {
      Issue.record("Equal frequency edges must be exact, not an empty range")
      return
    }
    #expect(hz == 446_100_000)
    #expect(draft.chips.first?.title == frequencyLabel(hz))
  }

  @Test(arguments: ["-1", "1e4", "146.0000001", "10,000,000", "10000000", "nan"])
  func malformedFrequency(_ value: String) {
    var draft = SearchOptions()
    draft.frequencyMHz = value
    #expect(draft.validation?.hasPrefix("Enter a frequency in MHz") == true)
    #expect(throws: ViewerError.invalidRequest) { try draft.search("", scope: .calls) }
  }

  @Test func rangesAndBandPresets() throws {
    var draft = SearchOptions()
    for (band, low, high) in [
      (FrequencyBand.airband, 117_975_000.0, 137_000_000.0), (.twoMetres, 144_000_000, 146_000_000),
      (.seventyCentimetres, 430_000_000, 440_000_000), (.pmr446, 446_000_000, 446_200_000),
    ] {
      draft.setFrequency(band)
      let query = try draft.search("", scope: .everything)
      guard case .range(let bounds) = query.filter.frequencies?.first else {
        Issue.record("The preset did not make a range")
        return
      }
      #expect(bounds.low == low && bounds.high == high && bounds.upto == nil)
    }
    draft.belowMHz = "430"
    #expect(draft.validation == "The first frequency must be the lower one.")
    draft.frequencyMHz = ""
    draft.minimumSeconds = "1,5"
    draft.belowSeconds = "10"
    draft.minimumSNR = "-3.5"
    let query = try draft.search("", scope: .calls)
    #expect(query.filter.seconds?.low == 1.5 && query.filter.seconds?.high == 10)
    #expect(query.filter.snrDb?.low == -3.5)
    guard case .range(let bounds) = query.filter.frequencies?.first else {
      Issue.record("A lone upper edge did not make an open range")
      return
    }
    #expect(bounds.low == nil && bounds.high == 430_000_000)
    draft.belowSeconds = "1.5"
    #expect(draft.validation == "The first length must be the shorter one.")
    draft.belowSeconds = ""
    draft.minimumSeconds = "-1"
    #expect(draft.lengthProblem != nil)
    draft.minimumSeconds = "0"
    draft.minimumSNR = "1e999"
    #expect(draft.validation == "Enter a minimum signal-to-noise ratio in dB.")
  }

  @Test func datePresetsAndLatestDay() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
    let now = try instant("2025-10-27T10:00:00Z")
    let previous = SearchTimePreset.yesterday.bounds(now: now, calendar: calendar)
    #expect(previous.from == (try instant("2025-10-25T23:00:00Z")))
    #expect(previous.to == (try instant("2025-10-27T00:00:00Z")))
    #expect(previous.to?.timeIntervalSince(previous.from) == 90_000)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let today = SearchTimePreset.today.bounds(now: now, calendar: calendar)
    #expect(today.from == (try instant("2025-10-26T15:00:00Z")))
    #expect(today.to == (try instant("2025-10-27T15:00:00Z")))
    for (preset, seconds) in [
      (SearchTimePreset.lastHour, 3_600.0), (.lastDay, 86_400), (.lastWeek, 7 * 86_400),
    ] {
      let bounds = preset.bounds(now: now, calendar: calendar)
      #expect(now.timeIntervalSince(bounds.from) == seconds && bounds.to == nil)
    }
    let day: Day = try Viewer.decode(
      Data(
        #"{"date":"2025-10-26","calendar":["2025-10-26"],"from":"2025-10-25T23:00:00Z","to":"2025-10-27T00:00:00Z","loading":true,"history":31,"state":"pending"}"#
          .utf8))
    var draft = SearchOptions()
    draft.setTime(.today, now: now, calendar: calendar)
    #expect(draft.from == today.from && draft.to == today.to)
    let setLatest = draft.setLatestDay(day)
    #expect(setLatest)
    #expect(draft.from == day.from && draft.to == day.to)
    draft.from = draft.to
    #expect(draft.validation == "Choose an end after the start.")
  }

  @Test func chipsOnlyRemoveTheirOwnValues() throws {
    var draft = SearchOptions()
    draft.type = " sample "
    draft.typeChoices = [FilterChoice("sample", title: "Example"), FilterChoice("tone")]
    draft.receiverChoices = [FilterChoice("EX-One"), FilterChoice("EX-Two")]
    draft.tag = " spare "
    draft.talkgroup = FilterChoice("dmr-group::EX-1", title: "Example group")
    draft.radio = FilterChoice("dmr-radio::EX-2", title: "Example radio")
    draft.status = .audio
    draft.slot = 2
    draft.colourCode = 0
    let query = try draft.search("kettle", scope: .conversations)
    #expect(query.filter.types == ["sample", "tone"])
    #expect(query.filter.receivers == ["EX-One", "EX-Two"])
    let wire = try fields(query)
    #expect(
      wire["fields"]
        == .array([
          .object(["name": .string("status"), "value": .string("audio")]),
          .object(["name": .string("slot"), "value": .integer(2)]),
          .object(["name": .string("colour"), "value": .integer(0)]),
        ]))
    #expect(
      wire["identities"]
        == .array([
          .object(["id": .string("dmr-group::EX-1")]), .object(["id": .string("dmr-radio::EX-2")]),
        ]))
    #expect(Set(draft.chips.map(\.id)).count == 10)
    draft.removeChip(.type("sample"))
    draft.removeChip(.receiver("EX-One"))
    let reduced = try draft.search("kettle", scope: .conversations)
    #expect(reduced.filter.types == ["tone"] && reduced.filter.receivers == ["EX-Two"])
    #expect(reduced.filter.tags == ["spare"] && reduced.text == "kettle")
    for chip in draft.chips { draft.removeChip(chip.id) }
    #expect(draft == SearchOptions())
    draft.tag = String(repeating: "x", count: 501)
    #expect(draft.validation != nil)
    #expect(throws: ViewerError.invalidRequest) { try draft.search("", scope: .calls) }
  }

  @Test func refusedSearchDatesPreserveTheRestOfTheRequest() async throws {
    let viewer = Viewer(server: try Server(origin)) { request in
      try reply(
        request,
        #"{"error":{"code":"need_time","message":"Choose a recording day first.","retry":false,"suggest":{"from":"2025-01-02T00:00:00Z","to":"2025-01-03T00:00:00Z"}}}"#,
        status: 400)
    }
    var draft = SearchOptions()
    draft.receiver = "EX-One"
    let dates: Problem.Dates
    do {
      _ = try await viewer.search(draft.search("kettle", scope: .calls))
      Issue.record("The viewer should have refused the search")
      return
    } catch ViewerError.http(400, let problem?) {
      dates = try #require(problem.suggest)
    }
    draft.useSuggestedDates(dates)
    let narrowed = try draft.search("kettle", scope: .calls)
    #expect(narrowed.filter.from == dates.from && narrowed.filter.to == dates.to)
    #expect(narrowed.filter.receivers == ["EX-One"] && narrowed.text == "kettle")
  }

  @Test func choicesReadOnlyTheRequestedList() async throws {
    let viewer = Viewer(server: try Server(origin)) { request in
      let url = try #require(request.url)
      #expect(request.httpMethod == "GET")
      switch url.path {
      case "/api/v1/search/choices":
        return try reply(
          request,
          #"{"types":[{"type":"sample","title":"Example"}],"receivers":[{"receiver":"EX-One"}]}"#)
      case "/api/v1/calls/choices":
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(items == [URLQueryItem(name: "radio", value: "EX-6+7")])
        return try reply(
          request,
          #"{"loading":false,"radios":[{"id":"dmr-radio::EX-6%2B7","scheme":"dmr-radio","value":"EX-6+7","name":"Example radio","calls":2}]}"#
        )
      case "/api/v1/edits/tags":
        return try reply(
          request,
          #"{"tags":[{"id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","name":"Example tag","items":2}],"writable":false}"#
        )
      default:
        Issue.record("Unexpected choices endpoint")
        throw ViewerError.invalidRequest
      }
    }
    let search = try await viewer.searchFilterChoices()
    #expect(search.types.map(\.choice.title) == ["Example"])
    #expect(search.receivers.map(\.choice.id) == ["EX-One"])
    let calls = try await viewer.callFilterChoices(.radio, matching: " EX-6+7 ")
    #expect(calls.types == nil && calls.talkgroups == nil)
    #expect(calls.identities(.radio).map(\.id) == ["dmr-radio::EX-6%2B7"])
    #expect(calls.identities(.radio).map(\.title) == ["Example radio"])
    #expect(try await viewer.filterTagChoices().map(\.id) == ["Example tag"])
  }

  private func fields(_ query: Search) throws -> [String: Value] {
    let json = try #require(query.parameters()["filter"] ?? nil)
    return try JSONDecoder().decode([String: Value].self, from: Data(json.utf8))
  }

  private func instant(_ text: String) throws -> Date { try Date.ISO8601FormatStyle().parse(text) }
}
