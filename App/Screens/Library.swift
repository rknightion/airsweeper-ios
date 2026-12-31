import AirsweeperKit
import Observation
import SwiftUI

/// Store references per server. Reopen the current item to honour moves and redactions.
@MainActor @Observable final class Library {
  let viewer: Viewer
  let listening: ListeningHistory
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
    #if DEBUG
      if ListPlaybackFixture.selected { return ListPlaybackFixture.viewer }
      if ViewerFixture.selected != nil { return ViewerFixture.viewer }
    #endif
    return Viewer(server: server)
  }

  init(server: Server) {
    viewer = Self.viewer(for: server)
    key = "saved." + server.url.absoluteString
    #if DEBUG
      if ViewerFixture.selected != nil {
        listening = ListeningHistory(server: server, persistent: false)
        saved = []
        return
      }
    #endif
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
