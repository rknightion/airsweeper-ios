import AirsweeperKit
import SwiftUI

struct ListListeningControls: View {
  let page: ResultsList
  @Binding var unheardOnly: Bool
  @Environment(Library.self) private var library
  @Environment(CallPlayer.self) private var player
  @State private var confirmsClear = false

  var body: some View {
    Section {
      Button("Play all", systemImage: "play.fill") {
        let viewer = library.viewer
        let feed = ResultPlayback(
          page, using: viewer, excluding: unheardOnly ? library.listening.heard : [])
        player.start(
          Playback([]), using: viewer, updates: feed.updates, history: library.listening,
          channel: { feed.channel($0) })
      }
      .accessibilityIdentifier("play-all")
      .disabled(!hasMoreAudio)
      if page.scope != .conversations {
        Toggle("Not heard yet", isOn: $unheardOnly)
          .accessibilityIdentifier("unheard-only")
      }
      if library.listening.storageUnavailable {
        Text("Listening history on this phone is unavailable.")
      }
      if !library.listening.heard.isEmpty || library.listening.storageUnavailable {
        Button("Clear heard marks", systemImage: "ear.badge.checkmark") { confirmsClear = true }
      }
    } footer: {
      if page.scope == .conversations {
        Text("Plays each matching conversation in full, in the order shown.")
      } else if unheardOnly {
        Text("Showing only calls not marked heard on this phone.")
      }
    }
    .confirmationDialog("Clear heard marks for this viewer?", isPresented: $confirmsClear) {
      Button("Clear on this phone", role: .destructive) { library.listening.clear() }
    }
  }

  private var hasMoreAudio: Bool {
    page.after != nil
      || page.rows.contains { row in
        switch row {
        case .item(let hit):
          return hit.canQueue && (!unheardOnly || !library.listening.heard.contains(hit.id))
        case .group(let group):
          return group.sound && !group.members.isEmpty
        }
      }
  }
}

struct ListeningHitLabel: View {
  let hit: Hit
  @Environment(Library.self) private var library

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HitLabel(hit: hit)
      if hit.kind == .call && library.listening.heard.contains(hit.id) {
        Label("Heard", systemImage: "ear.badge.checkmark")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

extension ResultsList {
  func listeningRows(unheardOnly: Bool, heard: Set<ItemRef>) -> [Row] {
    guard unheardOnly && scope != .conversations else { return rows }
    return rows.filter {
      guard case .item(let hit) = $0 else { return false }
      return hit.kind == .call && !heard.contains(hit.id)
    }
  }
}
