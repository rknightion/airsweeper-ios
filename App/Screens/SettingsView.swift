import AirsweeperKit
import SwiftUI

struct SettingsView: View {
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
