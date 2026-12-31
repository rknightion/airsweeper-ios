import AirsweeperKit
import SwiftUI

struct SettingsView: View {
  @Binding var address: String
  private let connections = Connections.shared
  @Environment(Library.self) private var library: Library?
  @State private var removing = false
  @State private var draft = ""
  @State private var token = ""
  @State private var removeToken = false
  @State private var checking = false
  @State private var save = false
  @State private var message: String?
  @State private var forgetting: Profiles.Profile?

  private var selected: Profiles.Profile? {
    let url = try? Server(draft).url.absoluteString
    return connections.profiles.saved.first { $0.address == url }
  }

  var body: some View {
    Form {
      Section("Viewer health") {
        if address.isEmpty { Text("No connection yet. Enter a server address below.") }
        TextField("Server address", text: Binding(get: { draft }, set: choose))
          .keyboardType(.URL)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .privacySensitive()
        if selected?.token != nil {
          Toggle("Remove saved token", isOn: $removeToken)
        }
        if !removeToken {
          SecureField(
            selected?.token == nil ? "Optional access token" : "Replace token or leave blank",
            text: $token
          )
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .privacySensitive()
        }
        Button("Check health") {
          save = false
          checking = true
        }.disabled(draft.isEmpty)
        Button("Check and save") {
          save = true
          checking = true
        }.disabled(draft.isEmpty)
        if checking { ProgressView("Contacting viewer") }
        if let message { Text(message) }
      }
      if !connections.profiles.saved.isEmpty {
        Section("Saved servers") {
          ForEach(connections.profiles.saved) { profile in
            Button {
              choose(profile.address)
            } label: {
              Label(
                profile.address,
                systemImage: profile.address == address ? "checkmark.circle" : "server.rack"
              )
              .privacySensitive()
            }
            .swipeActions {
              Button("Forget", role: .destructive) { forgetting = profile }
            }
          }
          Button("Add another server") { choose("") }
        }
      }
      Section("Connection help") {
        Text(
          "Use the browser address including https:// and the port. HTTP sends data and tokens in plain text. Only use it on a trusted network. If blocked, use HTTPS."
        )
        Text(
          "If you refused local access, open Settings → Privacy & Security → Local Network and allow Airsweeper. Check Wi-Fi and the viewer address too."
        )
        Text(
          "Select a saved server and choose Check and save to switch. Addresses and tokens stay in this phone’s keychain. Removing the phone passcode removes these connections."
        )
      }
    }
    .disabled(checking || removing)
    .navigationTitle("Server")
    .onAppear { choose(address) }
    .onChange(of: token) { message = nil }
    .onChange(of: removeToken) {
      token = ""
      message = nil
    }
    .task(id: checking) { if checking { await check() } }
    .alert(
      "Forget server and remove its saved links, downloads and Day summary?",
      isPresented: Binding(
        get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }
      ), presenting: forgetting
    ) { profile in
      Button("Forget", role: .destructive) { Task { await forget(profile) } }
      Button("Cancel", role: .cancel) {}
    }
  }

  private func choose(_ address: String) {
    token = ""
    removeToken = false
    draft = address
    message = nil
  }

  private func forget(_ profile: Profiles.Profile) async {
    guard !removing else { return }
    removing = true
    defer { removing = false }
    let revision = connections.revision
    do {
      let server = try Server(profile.address)
      if let library, library.viewer.server == server {
        try await library.downloads.removeAll()
      } else {
        let folder = downloadDirectory(server: server, profile: profile.id)
        if FileManager.default.fileExists(atPath: folder.path) {
          try FileManager.default.removeItem(at: folder)
        }
      }
    } catch {
      message = "Could not remove offline files. Pause downloads and try again."
      return
    }
    guard revision == connections.revision else { return }
    var next = connections.profiles
    next.saved.removeAll { $0.id == profile.id }
    if next.active == profile.id { next.active = nil }
    do {
      try connections.apply(next)
      UserDefaults.standard.removeObject(forKey: profile.bookmarkKey)
      choose("")
    } catch { message = error.localizedDescription }
  }

  private func check() async {
    defer { checking = false }
    message = nil
    do {
      let server = try Server(draft)
      let credential = removeToken ? nil : (token.isEmpty ? selected?.token : token)
      let viewer: Viewer
      #if DEBUG
        if ViewerFixture.selected != nil {
          viewer = ViewerFixture.viewer
        } else {
          viewer = Viewer(server: server, token: credential)
        }
      #else
        viewer = Viewer(server: server, token: credential)
      #endif
      defer { viewer.close() }
      try await viewer.checkConnection()
      try Task.checkCancellation()
      if save {
        var next = connections.profiles
        next.select(server, token: credential)
        try connections.apply(next)
        token = ""
      }
      message = "Connected. The search database is ready."
    } catch is CancellationError {
    } catch { message = error.localizedDescription }
  }
}
