import AVFoundation
import AirsweeperKit
import XCTest

@testable import Airsweeper

final class DownloadTests: XCTestCase {
  @MainActor func testProtectedOfflinePlayback() async throws {
    let server = ViewerFixture.server
    let profile = UUID()
    let folder = downloadDirectory(server: server, profile: profile)
    XCTAssertNotEqual(folder, downloadDirectory(server: server, profile: UUID()))
    XCTAssertNotEqual(
      folder, downloadDirectory(server: try Server("https://other.invalid"), profile: profile))
    let store = OfflineStore(directory: folder, viewer: DownloadFixture.viewer)
    try await store.download(DownloadFixture.call)
    let files = try await store.files()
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
    try await store.removeAll()
    XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
  }
}
