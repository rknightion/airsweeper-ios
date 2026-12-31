import AirsweeperKit
import Foundation
import Testing

@Test func filterChoicesContract() async throws {
  let address = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_TEST_VIEWER"])
  let server = try Server(address)
  let host = try #require(server.url.host)
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  let viewer = Viewer(server: server)

  let search = try await viewer.searchFilterChoices()
  let dmr = try #require(search.types.first { $0.type == "dmr" })
  let receiver = try #require(search.receivers.first { $0.receiver == "EX-Receiver-1" })
  #expect(!dmr.title.isEmpty)
  let calls = try await viewer.callFilterChoices()
  #expect(calls.types?.contains { $0.type == dmr.type } == true)
  #expect(calls.talkgroups?.isEmpty == false && calls.radios?.isEmpty == false)

  let groups = try await viewer.callFilterChoices(.talkgroup, matching: "EX-TG7")
  let radios = try await viewer.callFilterChoices(.radio, matching: "EX-101")
  let group = try #require(groups.identities(.talkgroup).first { $0.id == "dmr-group::EX-TG7" })
  #expect(radios.identities(.radio).contains { $0.id == "dmr-radio::EX-101" })
  #expect(groups.radios == nil && radios.talkgroups == nil && radios.types == nil)
  let tags = try await viewer.filterTagChoices()
  #expect(tags.allSatisfy { !$0.id.isEmpty && $0.id == $0.title })

  var options = SearchOptions()
  options.typeChoices = [dmr.choice]
  options.receiverChoices = [receiver.choice]
  options.talkgroup = group
  let latest = try await viewer.day()
  let setLatest = options.setLatestDay(latest)
  try #require(setLatest)
  let query = try options.search("", scope: .calls)
  let page = try await viewer.calls(query)
  #expect(page.filter.types == [dmr.type] && page.filter.receivers == [receiver.receiver])
  #expect(page.filter.from == latest.from && page.filter.to == latest.to)
  guard case .id(let identity) = page.filter.identities?.first else {
    Issue.record("The viewer did not apply the selected talkgroup")
    return
  }
  #expect(identity == group.id)
}
