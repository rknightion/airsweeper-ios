import AirsweeperKit
import Foundation
import Testing

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

private func messageFixtureViewer() throws -> Viewer {
  let address = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_TEST_VIEWER"])
  let server = try Server(address)
  let host = try #require(server.url.host)
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  return Viewer(server: server)
}

@Test func messagesDataViewerContract() async throws {
  let viewer = try messageFixtureViewer()
  // Ask for the full London interval returned by Day, not a guessed 24 hours.
  let day = try await viewer.day()
  let messages = try await MessagesList(.messages, from: day.from, to: day.to, limit: 2).next(
    using: viewer)
  let preview = try #require(messages.rows.first { $0.text != nil })
  #expect(preview.textStatus == "Available")
  let item = try await viewer.item(preview.id)
  #expect(item.id == preview.id && item.texts.contains { $0.text == preview.text })
  let more = try await messages.next(using: viewer)
  #expect(more.rows.count > messages.rows.count)
  #expect(Set(more.rows.map(\.id)).count == more.rows.count)

  let pagerDay = try await viewer.day(date: "2025-10-25")
  let pages = try await MessagesList(.pages, from: pagerDay.from, to: pagerDay.to).next(
    using: viewer)
  #expect(pages.page?.filter.messageGroup == .pages && !pages.rows.isEmpty)
  #expect(pages.rows.allSatisfy { $0.text == nil && $0.textStatus == "Not available" })

  let reports = try await MessagesList(.reports, from: day.from, to: day.to, checkedAndClear: true)
    .next(using: viewer)
  #expect(reports.page?.filter.messageGroup == .reports && !reports.rows.isEmpty)
  #expect(reports.page?.filter.checks == [.passed] && reports.page?.filter.encrypted == false)
  #expect(reports.rows.allSatisfy { $0.checked == .passed && !$0.encrypted })
}

@Test func viewerBrowserDestinationsContract() async throws {
  let viewer = try messageFixtureViewer()
  var filter = Filter()
  filter.types = ["pocsag"]
  let query = Search("kettle", filter: filter)
  let search = try #require(viewer.server.webSearch(query, scope: .everything))
  let address = try #require(URLComponents(url: search.url, resolvingAgainstBaseURL: false))
  let fragment = try #require(address.percentEncodedFragment)
  let browser = try #require(URLComponents(string: fragment))
  #expect(browser.path == "/search" && address.query == nil)
  let params = try #require(browser.queryItems)
  let terms = try #require(params.first { $0.name == "q" }?.value)
  let types = params.filter { $0.name == "type" }.compactMap(\.value)
  var browserFilter = Filter()
  browserFilter.types = types
  let page = try await viewer.search(Search(terms, filter: browserFilter))
  let first = try #require(page.items.first)
  #expect(try await viewer.search(query).items.map(\.id) == page.items.map(\.id))

  let item = try #require(viewer.server.webItem(first.id, kind: first.kind))
  let itemRef = try panelAnchor(item, screen: "/search")
  #expect(try await viewer.item(itemRef).id == first.id)

  let groups = try await viewer.conversations()
  let group = try #require(groups.items.first)
  let conversation = try #require(viewer.server.webConversation(group.id))
  let callRef = try panelAnchor(conversation, screen: "/calls")
  let window = try await viewer.conversation(callRef)
  #expect(window.key == group.key && window.recording == group.recording)

  // The fragment must address the browser shell, not an API or server-level search URL.
  let (_, response) = try await URLSession.shared.data(from: search.url)
  #expect((response as? HTTPURLResponse)?.statusCode == 200)
  #expect(response.mimeType == "text/html")
}

private func panelAnchor(_ link: ViewerWebLink, screen: String) throws -> ItemRef {
  let address = try #require(URLComponents(url: link.url, resolvingAgainstBaseURL: false))
  let fragment = try #require(address.percentEncodedFragment)
  let inner = try #require(URLComponents(string: fragment))
  #expect(inner.path == screen && address.query == nil)
  let key = try #require(inner.queryItems?.first { $0.name == "item" }?.value)
  let recording = try #require(inner.queryItems?.first { $0.name == "rec" }?.value)
  return ItemRef(key: key, recording: recording)
}
