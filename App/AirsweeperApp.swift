import AirsweeperKit
import SwiftUI

@main
struct AirsweeperApp: App {
  private let connections = Connections.shared
  @State private var player = CallPlayer()

  var body: some Scene {
    WindowGroup {
      Group {
        #if DEBUG
          if let fixture = ViewerFixture.selected {
            let library = home.preferredColorScheme(fixture == .dark ? .dark : .light)
            if fixture == .largest {
              library.dynamicTypeSize(.accessibility5)
            } else {
              // Let the accessibility audit vary the system text size.
              library
            }
          } else {
            home
          }
        #else
          home
        #endif
      }
      .environment(player)
      .onChange(of: connections.revision) { player.stop() }
    }
  }

  @ViewBuilder private var home: some View {
    if connections.unavailable {
      ContentUnavailableView {
        Label("Saved servers unavailable", systemImage: "lock")
      } description: {
        Text("Set a device passcode and unlock this phone to open your saved servers.")
      } actions: {
        Button("Try again") { connections.reload() }
      }
    } else if let address = connections.profiles.current?.address, let server = try? Server(address)
    {
      LibraryView(server: server, address: .constant(address))
        .id(connections.revision)
    } else {
      NavigationStack { SettingsView(address: .constant("")) }
    }
  }
}
