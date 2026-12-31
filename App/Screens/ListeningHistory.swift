import AirsweeperKit
import CryptoKit
import Foundation
import Observation

/// App-only listening state. Never exported as system metadata or sent to the viewer.
@MainActor @Observable final class ListeningHistory {
  let server: Server
  private let file: HeardFile?
  private var loaded = false
  private(set) var heard: Set<ItemRef> = []
  private(set) var storageUnavailable = false
  private var skips = ChannelSkips()

  init(server: Server, in directory: URL? = nil, persistent: Bool = true) {
    self.server = server
    file = persistent ? HeardFile(server: server, in: directory) : nil
    loadIfNeeded()
  }

  func mark(_ id: ItemRef) {
    loadIfNeeded()
    if loaded && !heard.contains(id) { save(heard.union([id])) }
  }

  func clear() { save([]) }

  func skip(_ channel: Int) { skips.skip(channel) }

  var isSkippingChannels: Bool { skips.isActive() }

  func allows(_ channel: Int?) -> Bool { channel.map { !skips.contains($0) } ?? true }

  private func loadIfNeeded() {
    guard !loaded else { return }
    do {
      heard = try file?.read() ?? []
      loaded = true
      storageUnavailable = false
    } catch {
      storageUnavailable = true
    }
  }

  private func save(_ marks: Set<ItemRef>) {
    do {
      // Keep an unreadable file intact when marking. An explicit clear may replace it.
      try file?.write(marks)
      heard = marks
      loaded = true
      storageUnavailable = false
    } catch {
      storageUnavailable = true
    }
  }
}

struct HeardFile {
  let directory: URL
  let url: URL

  init(server: Server, in directory: URL?) {
    let root = directory ?? URL.applicationSupportDirectory
    self.directory = root.appending(path: "ListeningHistory", directoryHint: .isDirectory)
    let name = SHA256.hash(data: Data(server.url.absoluteString.utf8))
      .map { String(format: "%02x", $0) }.joined()
    url = self.directory.appending(path: name + ".json")
  }

  func read() throws -> Set<ItemRef> {
    do {
      return try JSONDecoder().decode(Set<ItemRef>.self, from: Data(contentsOf: url))
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return []
    }
  }

  func write(_ marks: Set<ItemRef>) throws {
    var folder = directory
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var resources = URLResourceValues()
    resources.isExcludedFromBackup = true
    // Set this before any identifiers are written. Files inherit the directory's exclusion.
    try folder.setResourceValues(resources)
    try JSONEncoder().encode(marks).write(
      to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }
}
