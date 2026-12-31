import Foundation
import Testing

@testable import AirsweeperKit

@Suite struct ViewerWebLinkTests {
  @Test func panelDestinations() throws {
    let server = try Server(origin)
    let item = try #require(server.webItem(location, kind: .message))
    #expect(item.handoff == .direct)
    #expect(
      item.url.absoluteString == origin + "/#/search?item=\(location.key)&rec=\(location.recording)"
    )
    let signal = try #require(server.webItem(location, kind: .signal))
    #expect(
      signal.url.absoluteString == origin
        + "/#/workbench?recording=\(location.recording)&key=\(location.key)")
    let conversation = try #require(server.webConversation(location))
    #expect(
      conversation.url.absoluteString == origin
        + "/#/calls?item=\(location.key)&rec=\(location.recording)")
    let invalid = ItemRef(key: location.key, recording: "invented&token=bad")
    #expect(server.webItem(invalid, kind: .frame) == nil)
    #expect(server.webConversation(invalid) == nil)
  }

  @Test func searchTermsAndRepeatedFiltersStayInFragment() throws {
    let viewer = Viewer(server: try Server(origin), token: "invented-viewer-token")
    var filter = Filter()
    filter.types = ["pocsag", "example"]
    filter.identities = [.id("example::EX-10"), .value("EX-20")]
    filter.checks = [.passed]
    filter.encrypted = false
    filter.from = Date(timeIntervalSince1970: 1_735_689_600.123456)
    filter.frequencies = [.exact(hz: 900, tolerance: 10), .range(.init(low: 1200, high: 1400))]
    filter.snrDb = .init(low: -2.5)
    let words = "tea + cake? & biscuits # 50% ☕"
    let query = Search(words, filter: filter, limit: 141, mode: .fuzzy, sort: .oldest)
    let link = try #require(viewer.server.webSearch(query, scope: .everything))
    #expect(!link.url.absoluteString.contains("invented-viewer-token"))
    #expect(link.handoff == .confirmSearch)
    #expect(link.url.host == "viewer.invalid" && link.url.port == 8000 && link.url.path == "/")
    #expect(link.url.user == nil && link.url.password == nil && link.url.query == nil)
    let parts = try #require(URLComponents(url: link.url, resolvingAgainstBaseURL: false))
    let fragment = try #require(parts.percentEncodedFragment)
    #expect(fragment.hasPrefix("/search?q=") && fragment.contains("%2B"))
    #expect(
      !fragment.contains("limit=") && !fragment.contains("after=") && !fragment.contains("marker="))
    let local = try #require(URLComponents(string: fragment)?.queryItems)
    let names = Dictionary(grouping: local, by: \.name).mapValues { $0.compactMap(\.value) }
    #expect(
      names == [
        "q": [words], "mode": ["fuzzy"], "type": ["pocsag", "example"], "check": ["passed"],
        "encrypted": ["no"], "freq": ["900~10", "1200..1400"], "snr": ["-2.5.."],
        "id": ["example::EX-10", "EX-20"], "sort": ["oldest"],
        "from": ["2025-01-01T00:00:00.123456Z"],
      ])
  }

  @Test func callsAndUnsupportedSearches() throws {
    let server = try Server(origin)
    let calls = try #require(server.webSearch(Search(), scope: .calls))
    #expect(calls.url.absoluteString == origin + "/#/calls?tab=calls&call_visibility=all")
    var filter = Filter()
    filter.kinds = [.call]
    filter.encrypted = true
    let query = Search("test words", filter: filter, sort: .mostCalls)
    let match = try #require(server.webConversation(location, query: query))
    #expect(match.handoff == .confirmSearch)
    #expect(
      match.url.absoluteString == origin
        + "/#/calls?q=test%20words&encrypted=yes&item=\(location.key)&rec=\(location.recording)")

    let unknown =
      try Viewer.decode(Data(#"{"token":"never-in-a-link","types":["pocsag"]}"#.utf8)) as Filter
    let fallback = try #require(
      server.webSearch(Search("unshared", filter: unknown), scope: .everything))
    #expect(
      fallback.handoff == .withoutSearch && fallback.url.absoluteString == origin + "/#/search")
    let unsupportedOrder = try #require(server.webSearch(query, scope: .conversations))
    #expect(
      unsupportedOrder.handoff == .withoutOrder
        && unsupportedOrder.url.absoluteString == origin
          + "/#/calls?q=test%20words&encrypted=yes&call_visibility=all"
    )
    let differentZone = try #require(
      server.webConversation(location, query: Search("on:2025-01-01")))
    #expect(differentZone.handoff == .withoutSearch)
    #expect(
      differentZone.url.absoluteString == origin
        + "/#/calls?item=\(location.key)&rec=\(location.recording)")
  }

  @Test func orderedIndividualCallsUseTheSearchRouteWithoutChangingScope() throws {
    let server = try Server(origin)
    var draft = SearchOptions()
    draft.status = .audio
    draft.slot = 2
    draft.colourCode = 0
    let query = try draft.search("tea + cake", scope: .calls)
    let longest = query.ordered(.longest, scope: .calls, speech: true)
    let link = try #require(server.webSearch(longest, scope: .calls))
    #expect(link.handoff == .confirmSearch)
    let parts = try browserParts(link)
    #expect(parts.path == "/search")
    let items = try #require(parts.queryItems)
    #expect(
      Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value) }) == [
        "q": "tea + cake", "kind": "call", "sort": "longest", "has": "transcript",
        "call_visibility": "visible", "field.status": "audio", "field.slot": "2",
        "field.colour": "0",
      ])

    let shortest = query.ordered(.shortest, scope: .calls, includeShort: true)
    let fallback = try #require(server.webSearch(shortest, scope: .calls))
    #expect(fallback.handoff == .withoutOrder)
    let fallbackParts = try browserParts(fallback)
    #expect(fallbackParts.path == "/calls")
    let remaining = try #require(fallbackParts.queryItems)
    #expect(
      Dictionary(uniqueKeysWithValues: remaining.map { ($0.name, $0.value) }) == [
        "q": "tea + cake", "tab": "calls", "call_visibility": "all",
        "field.status": "audio", "field.slot": "2", "field.colour": "0",
      ])
  }

  private func browserParts(_ link: ViewerWebLink) throws -> URLComponents {
    let parts = try #require(URLComponents(url: link.url, resolvingAgainstBaseURL: false))
    let fragment = try #require(parts.percentEncodedFragment)
    return try #require(URLComponents(string: fragment))
  }
}
