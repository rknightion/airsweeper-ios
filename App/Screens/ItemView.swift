import AirsweeperKit
import SwiftUI

struct ItemView: View {
  let id: ItemRef
  @Environment(Library.self) private var library
  @State private var detail = ReadState<Item>()
  @State private var attempt = UUID()

  var body: some View {
    List {
      ReadStatus(state: detail) { attempt = UUID() }
      if let item = detail.value {
        Section {
          if item.moved { Text("The viewer updated this item.") }
          if item.unconfirmed == true { Label("Unconfirmed", systemImage: "questionmark.circle") }
          if item.partialDecode != nil {
            Label(
              "Partly decoded. The fields are unverified.", systemImage: "exclamationmark.triangle")
          }
          if item.encrypted { Label(item.reason ?? "Encrypted", systemImage: "lock") }
          if item.kind == .call {
            if !item.encrypted { AudioOptions(id: item.id).id(item.id) }
            if let call = OfflineCall(item: item) {
              DownloadLink(title: "Download call", request: .calls([call]))
            }
            NavigationLink("Conversation") { ConversationView(id: item.id) }
          }
          WebViewerButton(link: library.viewer.server.webItem(item.id, kind: item.kind))
          let saved = library.saved.contains { $0.id == id || $0.id == item.id }
          Button(
            saved ? "Remove from Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark"
          ) { library.toggle(item, opened: id) }
        }
        if !item.encrypted {
          ForEach(item.texts.indices, id: \.self) { index in
            let part = item.texts[index]
            Section(part.part.capitalized) {
              Text(part.hidden ?? part.text ?? "No text").textSelection(.enabled)
            }
          }
          ForEach(item.transcripts.indices, id: \.self) { index in
            let transcript = item.transcripts[index]
            Section("Transcript") {
              Text(transcript.text ?? transcript.failure ?? transcript.state)
                .textSelection(.enabled)
              Text(
                [transcript.model, transcript.language].compactMap { $0 }.joined(separator: " · ")
              )
              .font(.footnote).foregroundStyle(.secondary)
            }
          }
        }
        Section("Reception") { Parts(rows: item.heard) }
        if !item.identities.isEmpty {
          Section("Identities") {
            ForEach(item.identities.indices, id: \.self) { index in
              let person = item.identities[index]
              LabeledContent(person.role?.capitalized ?? "Identity", value: person.display)
            }
          }
        }
        ItemSections(item: item)
        NavigationLink("Viewer notes and tags") { NotesView(id: item.id) }
        if let guideID = item.guideID {
          NavigationLink("About \(item.type)") { GuideView(id: guideID) }
        }
      }
    }
    .navigationTitle(detail.value?.type ?? "Item")
    .toolbar { Button("Refresh", systemImage: "arrow.clockwise") { attempt = UUID() } }
    .task(id: attempt) { await detail.load { try await library.viewer.item(id) } }
  }
}
