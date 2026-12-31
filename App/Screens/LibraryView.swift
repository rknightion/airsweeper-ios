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
      Results(calls: false).tabItem { Label("Search", systemImage: "magnifyingglass") }
      Results(calls: true).tabItem { Label("Calls", systemImage: "waveform") }
      NavigationStack { DayView() }.tabItem { Label("Day", systemImage: "calendar") }
      NavigationStack { AlertsView(unread: $unread) }.tabItem {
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
      }.tabItem { Label("Saved", systemImage: "bookmark") }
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
    .safeAreaInset(edge: .bottom) {
      if player.hasItem || player.preparing {
        HStack {
          if player.preparing || player.waiting {
            Text("Buffering")
          } else if player.total > 1 {
            Text("Call \(player.index + 1) of \(player.total)")
          } else {
            Text("Call")
          }
          Spacer()
          Button {
            player.toggle()
          } label: {
            Label(
              player.paused ? "Play" : "Pause",
              systemImage: player.paused ? "play.fill" : "pause.fill")
          }
          .disabled(player.preparing)
          if player.canAdvance {
            Button("Next call", systemImage: "forward.end.fill") { player.advance() }
          }
          Button {
            player.stop()
          } label: {
            Label("Stop", systemImage: "stop.fill")
          }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .controlSize(.large)
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.bar)
      }
    }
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
