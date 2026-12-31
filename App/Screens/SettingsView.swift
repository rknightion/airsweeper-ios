import AirsweeperKit
import SwiftUI

struct SettingsView: View {
  @Binding var address: String
  @Environment(\.dynamicTypeSize) private var typeSize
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

  private enum Anchor { case editor, status }

  private struct ServerAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
      let blue =
        scheme == .light
        ? Color(red: 0.02, green: 0.27, blue: 0.62) : Color(red: 0.55, green: 0.8, blue: 1)
      return configuration.label
        .foregroundStyle(enabled ? blue : Color.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .opacity(configuration.isPressed ? 0.8 : 1)
    }
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          editor.id(Anchor.editor)
          if !connections.profiles.saved.isEmpty {
            savedServers { value in
              choose(value)
              proxy.scrollTo(Anchor.editor, anchor: .top)
            }
          }
          help
        }
        .font(.body)
        .buttonStyle(ServerAction())
        .multilineTextAlignment(.leading)
        .padding()
      }
      .scrollDismissesKeyboard(.interactively)
      .onChange(of: message) {
        if message != nil && typeSize.isAccessibilitySize {
          proxy.scrollTo(Anchor.status, anchor: .center)
        }
      }
    }
    .disabled(checking || removing)
    .navigationTitle("Server")
    .navigationBarTitleDisplayMode(.inline)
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

  private var editor: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Viewer health").font(.headline).accessibilityAddTraits(.isHeader)
      if address.isEmpty { Text("No connection yet. Enter a server address below.") }
      Text("Server address")
      TextField("", text: Binding(get: { draft }, set: choose), axis: .vertical)
        .accessibilityLabel("Server address")
        .keyboardType(.URL)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .privacySensitive()
      if selected?.token != nil {
        Toggle("Remove saved token", isOn: $removeToken)
      }
      if !removeToken {
        let label =
          selected?.token == nil ? "Optional access token" : "Replace token or leave blank"
        Text(label)
        SecureField("", text: $token)
          .accessibilityLabel(Text(label))
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .privacySensitive()
      }
      Button("Check health") {
        save = false
        checking = true
      }.disabled(draft.isEmpty)
      if checking { ProgressView("Contacting viewer") }
      if let message { Text(message).id(Anchor.status) }
      Button("Check and save") {
        save = true
        checking = true
      }.disabled(draft.isEmpty)
    }
    .textFieldStyle(.roundedBorder)
  }

  private func savedServers(select: @escaping (String) -> Void) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Saved servers").font(.headline).accessibilityAddTraits(.isHeader)
      ForEach(connections.profiles.saved) { profile in
        let current = profile.address == address
        Button {
          select(profile.address)
        } label: {
          VStack(alignment: .leading, spacing: 4) {
            Text(current ? "Current server" : "Select server").font(.headline)
            Text(verbatim: profile.address).fixedSize(horizontal: false, vertical: true)
          }
        }
        .accessibilityLabel(current ? "Current server" : "Select server")
        .accessibilityValue(Text(verbatim: profile.address))
        .privacySensitive()
        Button("Forget server") { forgetting = profile }
          .accessibilityValue(Text(verbatim: profile.address))
          .privacySensitive()
        Divider()
      }
      Button("Add another server") { select("") }
    }
  }

  private var help: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Connection help").font(.headline).accessibilityAddTraits(.isHeader)
      Text(
        "Enter the viewer’s root address: https:// or http://, the host and any port. Leave out page paths and login details. Prefer HTTPS. HTTP sends data and tokens in plain text. Only use it on a trusted network."
      )
      Text(
        "If you refused local access, open Settings → Privacy & Security → Local Network and allow Airsweeper. Check Wi-Fi and the viewer address too."
      )
      Text(
        "Check health tests the connection without saving. Choose Check and save to connect or switch servers. Switching stops playback. Addresses and tokens stay in this phone’s keychain. Removing the phone passcode removes these connections."
      )
      Text("Offline storage").font(.headline).accessibilityAddTraits(.isHeader)
      Text(
        "Saved keeps links, not copies of items. For offline listening, choose a download and tap Download now. Play completed originals in Saved → Downloads. The last saved Day summary may be out of date."
      )
      Text(
        "Downloads and the Day summary stay separate for each server and out of backups. Remove them in Saved → Downloads or forget the server."
      )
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
    guard let server = try? Server(profile.address) else { return }
    let store: OfflineStore
    if let library, library.profileID == profile.id, library.viewer.server == server {
      store = library.downloads
    } else {
      store = ProfileDownloads.shared.store(for: server, profile: profile.id)
    }
    do {
      try await store.removeAll(retiring: true)
    } catch {
      message = "Could not remove offline files. Pause downloads and try again."
      return
    }
    guard revision == connections.revision else {
      await store.restoreWrites()
      return
    }
    var next = connections.profiles
    next.saved.removeAll { $0.id == profile.id }
    if next.active == profile.id { next.active = nil }
    do {
      try connections.apply(next)
      UserDefaults.standard.removeObject(forKey: profile.bookmarkKey)
      choose("")
    } catch {
      await store.restoreWrites()
      message = error.localizedDescription
    }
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
