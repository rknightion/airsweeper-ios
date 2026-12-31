import AirsweeperKit
import Observation
import SwiftUI

/// Store references per server. Reopen the current item to honour moves and redactions.
@MainActor @Observable final class Library {
  let viewer: Viewer
  let listening: ListeningHistory
  let downloads: OfflineStore
  let downloadViewer: Viewer
  let profileID: UUID?
  private let key: String
  private(set) var saved: [Bookmark] {
    didSet {
      #if DEBUG
        if ViewerFixture.selected != nil { return }
      #endif
      UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: key)
    }
  }

  static func viewer(for server: Server) -> Viewer {
    Connections.shared.viewer(for: server)
  }

  init(server: Server) {
    let active = Self.viewer(for: server)
    viewer = active
    let current = Connections.shared.profiles.current
    let profile = current?.address == server.url.absoluteString ? current : nil
    profileID = profile?.id
    key = profile?.bookmarkKey ?? "saved." + UUID().uuidString
    #if DEBUG
      if ViewerFixture.selected != nil {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let fixture = DownloadFixture.viewer
        downloadViewer = fixture
        downloads = OfflineStore(directory: folder, server: fixture.server)
        listening = ListeningHistory(server: server, persistent: false)
        saved = []
        return
      }
    #endif
    downloadViewer = active
    downloads = ProfileDownloads.shared.store(for: server, profile: profile?.id ?? UUID())
    listening = ListeningHistory(server: server)
    let data = UserDefaults.standard.data(forKey: key) ?? Data()
    saved = (try? JSONDecoder().decode([Bookmark].self, from: data)) ?? []
  }

  func update(_ moves: [ItemRef: ItemRef]) {
    if !moves.isEmpty { saved = Bookmark.updated(saved, moves: moves) }
  }

  func remove(_ offsets: IndexSet) { saved.remove(atOffsets: offsets) }

  func toggle(_ item: Item, opened: ItemRef) {
    if saved.contains(where: { $0.id == item.id || $0.id == opened }) {
      saved.removeAll { $0.id == item.id || $0.id == opened }
    } else {
      saved.insert(Bookmark(id: item.id, type: item.type, savedAt: Date()), at: 0)
    }
  }
}
