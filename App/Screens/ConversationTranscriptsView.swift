import AirsweeperKit
import SwiftUI

struct ConversationTranscriptsView: View {
  let reception: ConversationReception
  @Environment(Library.self) private var library
  @State private var state = ReadState<Item>()
  @State private var request = UUID()

  var body: some View {
    List {
      // Wait for the current item so a now encrypted or moved call does not expose stale text.
      ReadStatus(state: state) { request = UUID() }
      if let item = state.value {
        if item.encrypted {
          Label("Encrypted", systemImage: "lock")
        } else {
          if item.id == reception.id, let alternative = reception.alternative {
            Section("Alternative automatic transcript") {
              Text(alternative.text).textSelection(.enabled)
            }
          }
          ForEach(item.transcripts.indices, id: \.self) { index in
            let transcript = item.transcripts[index]
            Section("Automatic transcript") {
              if let model = transcript.model { Text(model).font(.headline) }
              if let language = transcript.language { Text(language).foregroundStyle(.secondary) }
              Text(transcript.text ?? transcript.state.replacingOccurrences(of: "_", with: " "))
                .textSelection(.enabled)
            }
          }
          if item.transcripts.isEmpty && (item.id != reception.id || reception.alternative == nil) {
            ContentUnavailableView("No transcripts", systemImage: "text.bubble")
          }
        }
      }
    }
    .navigationTitle("Transcripts")
    .task(id: request) { await state.load { try await library.viewer.item(reception.id) } }
  }
}
