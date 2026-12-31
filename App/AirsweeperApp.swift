import AirsweeperKit
import Observation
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
            LibraryView(
              server: ViewerFixture.server,
              address: .constant(ViewerFixture.server.url.absoluteString)
            )
            .preferredColorScheme(fixture == .dark ? .dark : .light)
            .dynamicTypeSize(fixture == .largest ? .accessibility5 : .large)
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
        try await Library.viewer(for: server).checkConnection()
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

/// Store references per server. Reopen the current item to honour moves and redactions.
@MainActor @Observable final class Library {
  let viewer: Viewer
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
      if ViewerFixture.selected != nil { return ViewerFixture.viewer }
    #endif
    return Viewer(server: server)
  }

  init(server: Server) {
    viewer = Self.viewer(for: server)
    key = "saved." + server.url.absoluteString
    #if DEBUG
      if ViewerFixture.selected != nil {
        saved = []
        return
      }
    #endif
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

private struct SavedView: View {
  @Environment(Library.self) private var library
  @State private var state = ReadState<[ItemRef: LinkStatus]>()
  @State private var retry = UUID()

  var body: some View {
    List {
      if !library.saved.isEmpty {
        ReadStatus(state: state) { retry = UUID() }
        ForEach(library.saved) { bookmark in
          let status = state.value?[bookmark.id]
          NavigationLink {
            if case .ambiguous(let choices, let more) = status {
              List {
                Text("Choose a recording to open. Save the chosen item to keep its own link.")
                if more { Text("Only the first 20 recordings are shown.") }
                RecordingChoices(choices: choices)
              }.navigationTitle("Choose recording")
            } else {
              ItemView(id: bookmark.id)
            }
          } label: {
            VStack(alignment: .leading) {
              Text(bookmark.type).font(.headline)
              Text(bookmark.savedAt.formatted()).foregroundStyle(.secondary)
              if case .gone = status { Text("Missing from the viewer. Link kept.") }
              if case .ambiguous = status { Text("Several recordings") }
            }.accessibilityElement(children: .combine)
          }
        }.onDelete { library.remove($0) }
      } else {
        ContentUnavailableView(
          "No saved items", systemImage: "bookmark",
          description: Text("Choose Save on an item. Links stay on this device."))
      }
    }
    .navigationTitle("Saved")
    .toolbar { Button("Refresh saved links", systemImage: "arrow.clockwise") { retry = UUID() } }
    .task(id: retry) { await resolve() }
    .onChange(of: library.saved.map(\.id)) { retry = UUID() }
  }

  private func resolve() async {
    let ids = library.saved.map(\.id)
    await state.load {
      let results = try await library.viewer.resolve(ids)
      return Dictionary(zip(ids, results), uniquingKeysWith: { first, _ in first })
    }
    guard !Task.isCancelled, state.error == nil, let results = state.value else { return }
    library.update(
      results.compactMapValues { status in
        if case .moved(let new) = status { return new }
        return nil
      })
  }
}
