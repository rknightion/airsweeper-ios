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
            Section {
              VStack(alignment: .leading, spacing: 8) {
                heading("Alternative automatic transcript")
                words(alternative.text)
              }
            }
          }
          ForEach(item.transcripts.indices, id: \.self) { index in
            let transcript = item.transcripts[index]
            Section {
              VStack(alignment: .leading, spacing: 8) {
                heading("Automatic transcript")
                if let model = transcript.model { Text(model).font(.body.weight(.medium)) }
                if let language = transcript.language { Text(language).font(.subheadline) }
                words(transcript.text ?? transcript.state.replacingOccurrences(of: "_", with: " "))
              }
              .fixedSize(horizontal: false, vertical: true)
            }
          }
          if item.transcripts.isEmpty && (item.id != reception.id || reception.alternative == nil) {
            ContentUnavailableView("No transcripts", systemImage: "text.bubble")
          }
        }
      }
    }
    .navigationTitle("Transcripts")
    .conversationDetailChrome()
    .task(id: request) { await state.load { try await library.viewer.item(reception.id) } }
  }

  private func heading(_ title: LocalizedStringKey) -> some View {
    Text(title)
      .font(.headline)
      .foregroundStyle(.primary)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.isHeader)
  }

  private func words(_ text: String) -> some View {
    Text(text)
      .font(.body)
      .fixedSize(horizontal: false, vertical: true)
      .textSelection(.enabled)
  }
}
