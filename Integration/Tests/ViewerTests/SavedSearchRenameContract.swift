import AirsweeperKit
import Foundation
import Testing

@Test func savedSearchRenameOnViewer() async throws {
  let environment = ProcessInfo.processInfo.environment
  let address = try #require(environment["AIRSWEEPER_TEST_VIEWER"])
  let server = try Server(address)
  let host = try #require(server.url.host)
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  let viewer = Viewer(server: server)
  let absent = try JSONDecoder().decode(
    SavedSearch.self,
    from: Data(
      """
      {"id":"a0000000-0000-4000-8000-000000000001","name":"Invented watch","filters":{"kind":["call"]},"sort":null}
      """.utf8))
  do {
    _ = try await viewer.renameSearch(absent, named: "Invented update")
    Issue.record("Renaming a missing saved search must not create it")
    return
  } catch SavedSearchRenameError.viewerUpdateRequired {
    #expect(environment["AIRSWEEPER_RENAME_CONTRACT"] != "1", "This viewer must support rename")
    #expect(try await !viewer.savedSearches().contains { $0.id == absent.id })
    print("Legacy viewer: rename unavailable; saved searches can still be listed.")
    return
  } catch SavedSearchRenameError.missing {
    // A route that distinguishes a missing search can exercise the real write and conflict.
  }

  let prior = try await viewer.saveSearch(
    named: "Invented watch",
    address: .init(
      filters: ["kind": ["call"], "type": ["dmr"], "has": ["audio"]], sort: "oldest"))
  let renamed = try await viewer.renameSearch(prior, named: "Invented update")
  #expect(renamed.id == prior.id && renamed.address == prior.address)
  #expect(renamed.name == "Invented update")
  do {
    _ = try await viewer.renameSearch(prior, named: "Invented stale change")
    Issue.record("A stale rename replaced the new name")
  } catch ViewerError.http(409, let problem?) {
    #expect(problem.code == "changed_meanwhile")
  }
  let current = try await viewer.savedSearch(prior.id)
  #expect(current.name == renamed.name && current.address == prior.address)
  let query = try current.address.search()
  var unordered = query
  unordered.sort = nil
  let defaultPage = try await viewer.search(unordered)
  #expect(!defaultPage.items.isEmpty)
  if defaultPage.sort != nil || environment["AIRSWEEPER_ORDER_CONTRACT"] == "1" {
    let replay = try await viewer.search(query)
    #expect(replay.sort == "oldest" && !replay.items.isEmpty)
    #expect(replay.filter.kinds == [.call] && replay.filter.has == [.audio])
  } else {
    await #expect(throws: ViewerUpdateRequired.self) { try await viewer.search(query) }
  }

  let defaultOrder = try await viewer.saveSearch(
    named: "Invented default order", address: .init(filters: prior.filters))
  let renamedDefault = try await viewer.renameSearch(defaultOrder, named: "Invented default update")
  #expect(renamedDefault.id == defaultOrder.id && renamedDefault.filters == prior.filters)
  #expect(renamedDefault.sort == nil)
  #expect(try await viewer.savedSearches().contains { $0.id == renamedDefault.id })
  try await viewer.deleteSearch(renamedDefault)
  #expect(try await !viewer.savedSearches().contains { $0.id == renamedDefault.id })
  print(
    "Rename-capable viewer: saved IDs, filters and orders survived rename; stale snapshot rejected."
  )
}
