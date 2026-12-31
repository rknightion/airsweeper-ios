import AirsweeperKit
import SwiftUI

@main
struct AirsweeperApp: App {
  @AppStorage("viewer") private var address = ""
  @State private var player = CallPlayer()

  var body: some Scene {
    WindowGroup {
      Group {
        #if DEBUG
          if let fixture = ViewerFixture.selected {
            let library = LibraryView(
              server: ViewerFixture.server,
              address: .constant(ViewerFixture.server.url.absoluteString)
            )
            .preferredColorScheme(fixture == .dark ? .dark : .light)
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
      .onChange(of: address) { player.stop() }
    }
  }

  @ViewBuilder private var home: some View {
    if let server = try? Server(address) {
      LibraryView(server: server, address: $address)
        .id(server)
    } else {
      NavigationStack { SettingsView(address: $address) }
    }
  }
}
