import AirsweeperKit
import Foundation
import Testing

@Test func makeCleanedCopyOnViewer() async throws {
  let address = try #require(ProcessInfo.processInfo.environment["AIRSWEEPER_TEST_VIEWER"])
  let server = try Server(address)
  let host = try #require(server.url.host)
  // Only the cleaning fixture may choose the disposable viewer that receives this write.
  try #require(
    host.split(separator: ".").first == "127" && host.allSatisfy { $0.isNumber || $0 == "." })
  let viewer = Viewer(server: server)
  var filter = Filter()
  filter.types = ["nfm"]
  filter.has = [.audio]
  filter.encrypted = false
  let page = try await viewer.calls(Search(filter: filter))
  let call = try #require(page.items.first)
  let before = try await viewer.audioState(call.id)
  try #require(before.original.available && before.cleaned.state == "not_made")
  let made = try await viewer.makeCleanedCopy(call.id)
  try #require(made.cleaned.available)
  let after = try await viewer.audioState(call.id)
  let rendered = try await viewer.audio(call.id, copy: .cleaned)
  #expect(rendered.size > 0 && rendered.size == after.cleaned.bytes)
  #expect(rendered.etag == made.cleaned.etag && rendered.etag == after.cleaned.etag)
  #expect(after.original.etag == before.original.etag)
  #expect(try await viewer.makeCleanedCopy(call.id).cleaned.etag == rendered.etag)
}
