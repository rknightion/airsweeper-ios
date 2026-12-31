import AirsweeperKit
import SwiftUI

struct LibraryView: View {
  @Binding var address: String
  @State private var library: Library
  @State private var unread = 0
  @Environment(\.scenePhase) private var phase
  @Environment(CallPlayer.self) private var player

  init(server: Server, address: Binding<String>) {
    _address = address
    _library = State(initialValue: Library(server: server))
  }

  var body: some View {
    TabView {
      Results(calls: false).withMiniPlayer().tabItem {
        Label("Search", systemImage: "magnifyingglass")
      }
      Results(calls: true).withMiniPlayer().tabItem { Label("Calls", systemImage: "waveform") }
      NavigationStack { DayView() }.withMiniPlayer().tabItem {
        Label("Day", systemImage: "calendar")
      }
      NavigationStack { AlertsView(unread: $unread) }.withMiniPlayer().tabItem {
        Label("Alerts", systemImage: "bell")
      }
      .badge(unread)
      NavigationStack {
        SavedView()
          .toolbar {
            NavigationLink {
              SettingsView(address: $address)
            } label: {
              Label("Server settings", systemImage: "gear")
            }
          }
      }.withMiniPlayer().tabItem { Label("Saved", systemImage: "bookmark") }
    }
    .task(id: phase) {
      guard phase == .active else { return }
      while !Task.isCancelled {
        if let count = try? await library.viewer.unreadAlerts(), !Task.isCancelled {
          unread = count
        }
        do { try await Task.sleep(for: .seconds(60)) } catch { return }
      }
    }
    .environment(library)
    #if DEBUG
      .task {
        if ViewerFixture.selected != nil
          && ProcessInfo.processInfo.arguments.contains("-player-queue")
        {
          player.start(PlayerFixture.queue, using: PlayerFixture.viewer)
        }
      }
    #endif
    .alert(
      "Playback stopped",
      isPresented: Binding(
        get: { player.error != nil }, set: { if !$0 { player.error = nil } }
      )
    ) {
      Button("OK") { player.error = nil }
    } message: {
      Text(player.error ?? "")
    }
  }
}
