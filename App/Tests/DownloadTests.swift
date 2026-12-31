import AVFoundation
import AirsweeperKit
import XCTest

@testable import Airsweeper

final class DownloadTests: XCTestCase {
  @MainActor func testOfflineOrderAndUnheardFilter() async throws {
    let page = try await ResultsList(Search(), scope: .everything).next(
      using: ListPlaybackFixture.viewer)
    let rows = page.listeningRows(unheardOnly: false, heard: [])
    XCTAssertEqual(rows.count, 3)
    let first = DownloadRequest.firstCalls(rows)
    XCTAssertEqual(first.map(\.id), [rows[0].id, rows[2].id])
    let filtered = page.listeningRows(unheardOnly: true, heard: [rows[0].id])
    XCTAssertEqual(DownloadRequest.firstCalls(filtered).map(\.id), [rows[2].id])
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let viewer = DownloadFixture.viewer
    let store = OfflineStore(directory: folder, server: viewer.server)
    for call in first { try await store.download(call, using: viewer) }
    let files = try await store.files()
    let player = CallPlayer()
    let history = ListeningHistory(server: ViewerFixture.server, persistent: false)
    player.startOffline(files, history: history)
    XCTAssertEqual(player.queue, first.map(\.id))
    let urls = player.queuedItems.compactMap { ($0.asset as? AVURLAsset)?.url }
    XCTAssertEqual(urls, files.compactMap(\.url))
    player.advance()
    XCTAssertEqual(player.current, rows[2].id)
    player.stop()
    try await store.removeAll()
  }

  @MainActor func testProtectedOfflinePlayback() async throws {
    let server = ViewerFixture.server
    let profile = UUID()
    let folder = downloadDirectory(server: server, profile: profile)
    XCTAssertNotEqual(folder, downloadDirectory(server: server, profile: UUID()))
    XCTAssertNotEqual(
      folder, downloadDirectory(server: try Server("https://other.invalid"), profile: profile))
    let registry = ProfileDownloads()
    let store = registry.store(for: server, profile: profile)
    let other = registry.store(for: server, profile: UUID())
    let viewer = DownloadFixture.viewer
    try await store.download(DownloadFixture.call, using: viewer)
    let reopened = registry.store(for: server, profile: profile)
    XCTAssertTrue(reopened === store)
    let otherFiles = try await other.files()
    XCTAssertTrue(otherFiles.isEmpty)
    let files = try await reopened.files()
    let url = try XCTUnwrap(files.first?.url)
    for path in [folder, folder.appending(path: "index.json"), url] {
      XCTAssertEqual(
        try path.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
      if path != folder {
        let attributes = try FileManager.default.attributesOfItem(atPath: path.path)
        XCTAssertEqual(attributes[.protectionKey] as? FileProtectionType, .completeUnlessOpen)
      }
    }
    let local = AVURLAsset(url: url)
    let playable = try await local.load(.isPlayable)
    XCTAssertTrue(playable)
    let duration = try await local.load(.duration)
    XCTAssertGreaterThan(duration.seconds, 25)
    let player = CallPlayer()
    let history = ListeningHistory(server: server, persistent: false)
    player.startOffline(files, history: history)
    XCTAssertEqual(player.current, DownloadFixture.call.id)
    let asset = try XCTUnwrap(player.queuedItems.first?.asset as? AVURLAsset)
    XCTAssertEqual(asset.url, url)
    XCTAssertNil(player.transcript)
    XCTAssertFalse(player.canSkipChannel)
    XCTAssertNil(player.error)
    player.stop()
    XCTAssertTrue(player.queuedItems.isEmpty)
    XCTAssertThrowsError(try PlaybackSource(localURL: server.url))
    try await store.removeAll()
    XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
  }
}
