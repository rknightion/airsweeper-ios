import AirsweeperKit
import Foundation
import Testing

@Suite struct MediaContractTests {
  private func viewer() throws -> Viewer {
    let address = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_TEST_VIEWER"])
    let server = try Server(address)
    let host = try #require(server.url.host)
    try #require(
      host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
    return Viewer(server: server)
  }

  @Test func decodedPicture() async throws {
    let viewer = try viewer()
    var filter = Filter()
    filter.routine = true
    let results = try await viewer.search(Search("type:hrpt", filter: filter))
    let hit = try #require(results.items.first, "Load the pinned viewer's invented picture fixture")
    let item = try await viewer.item(hit.id)
    #expect(!item.encrypted && item.guideID == "type:hrpt")
    let png = try #require(await viewer.picture(item.id))
    #expect(png.count > 1000)
    #expect(png.dropFirst(16).prefix(8).elementsEqual([0, 0, 2, 128, 0, 0, 1, 128]))  // 640 by 384
    let empty = ItemRef(key: String(repeating: "0", count: 64), recording: item.recording)
    #expect(try await viewer.picture(empty) == nil)
  }

  @Test func filteredPositionsAndItemAgree() async throws {
    let viewer = try viewer()
    var filter = Filter()
    filter.types = ["aprs"]
    let query = Search(filter: filter, limit: 1)
    let page = try await viewer.positions(query)
    let point = try #require(page.points.first)
    #expect(point.coordinate == ReportCoordinate(latitude: 0.11, longitude: -0.11))
    let item = try await viewer.item(point.id)
    #expect(item.id == point.id)
    #expect(item.reportCoordinate == point.coordinate)
    let cursor = try #require(page.after)
    let second = try await viewer.positions(query, after: cursor)
    let next = try #require(second.points.first)
    #expect(next.id != point.id)

    filter.types = ["pocsag"]
    let other = try await viewer.positions(Search(filter: filter))
    #expect(other.points.isEmpty)
  }
}
