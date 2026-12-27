import AirwavesKit
import Observation
import SwiftUI

@main
struct AirwavesApp: App {
  @AppStorage("viewer") private var address = ""
  @State private var player = CallPlayer()

  var body: some Scene {
    WindowGroup {
      Group {
        if let server = try? Server(address) {
          LibraryView(server: server, address: $address)
            .id(server)
        } else {
          NavigationStack { SettingsView(address: $address) }
        }
      }
      .environment(player)
      .onChange(of: address) { player.stop() }
    }
  }
}

private struct SettingsView: View {
  @Binding var address: String
  @State private var draft = ""
  @State private var checking = false
  @State private var message: String?

  var body: some View {
    Form {
      Section {
        TextField("Server address", text: $draft)
          .keyboardType(.URL)
          .textContentType(.URL)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .disabled(checking)
        Button("Check and save") { checking = true }
          .disabled(draft.isEmpty || checking)
        if checking { ProgressView("Contacting viewer") }
        if let message { Text(message) }
      } header: {
        Text("Home viewer")
      } footer: {
        Text(
          "Use the address you open in a browser, including http:// or https:// and the port. Only connect on a trusted network. There is no login."
        )
      }
    }
    .navigationTitle("Server")
    .onAppear { draft = address }
    .task(id: checking) {
      guard checking else { return }
      defer { checking = false }
      message = nil
      do {
        let server = try Server(draft)
        try await Viewer(server: server).checkConnection()
        try Task.checkCancellation()
        address = server.url.absoluteString
        message = "Connected"
      } catch is CancellationError {
      } catch {
        message = error.localizedDescription
      }
    }
  }
}

private struct LibraryView: View {
  @Binding var address: String
  @State private var library: Library
  @Environment(CallPlayer.self) private var player

  init(server: Server, address: Binding<String>) {
    _address = address
    _library = State(initialValue: Library(server: server))
  }

  var body: some View {
    TabView {
      Results(calls: false).tabItem { Label("Search", systemImage: "magnifyingglass") }
      Results(calls: true).tabItem { Label("Calls", systemImage: "waveform") }
      NavigationStack {
        List {
          ForEach(library.saved) { bookmark in
            NavigationLink {
              ItemView(id: bookmark.id)
            } label: {
              VStack(alignment: .leading) {
                Text(bookmark.type)
                Text(bookmark.savedAt.formatted()).foregroundStyle(.secondary)
              }
            }
          }
          .onDelete { library.remove($0) }
        }
        .overlay {
          if library.saved.isEmpty {
            ContentUnavailableView(
              "No saved items", systemImage: "bookmark",
              description: Text("Open an item and choose Save. Links stay on this device."))
          }
        }
        .navigationTitle("Saved")
      }
      .tabItem { Label("Saved", systemImage: "bookmark") }
      NavigationStack { SettingsView(address: $address) }
        .tabItem { Label("Server", systemImage: "gear") }
    }
    .environment(library)
    .safeAreaInset(edge: .bottom) {
      if player.hasItem {
        HStack {
          Text(player.waiting ? "Buffering call" : "Call")
          Spacer()
          Button {
            player.toggle()
          } label: {
            Label(
              player.paused ? "Play" : "Pause",
              systemImage: player.paused ? "play.fill" : "pause.fill")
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

/// Store references per server. Reopen the current item to honour moves and redactions.
@MainActor @Observable final class Library {
  struct Bookmark: Codable, Identifiable {
    let id: ItemRef
    let type: String
    let savedAt: Date
  }

  let viewer: Viewer
  private let key: String
  private(set) var saved: [Bookmark] {
    didSet { UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: key) }
  }

  init(server: Server) {
    viewer = Viewer(server: server)
    key = "saved." + server.url.absoluteString
    let data = UserDefaults.standard.data(forKey: key) ?? Data()
    saved = (try? JSONDecoder().decode([Bookmark].self, from: data)) ?? []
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
