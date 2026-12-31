import AirsweeperKit
import SwiftUI

struct NotesView: View {
  let id: ItemRef
  @Environment(Library.self) private var library
  @State private var state = ReadState<Edits>()
  @State private var request = UUID()

  var body: some View {
    List {
      ReadStatus(state: state) { request = UUID() }
      if let edits = state.value {
        if edits.available {
          if edits.favourite == true { Label("Viewer favourite", systemImage: "star.fill") }
          Section("Note") { Text(edits.note ?? "No note").textSelection(.enabled) }
          Section("Tags") {
            if let tags = edits.tags, !tags.isEmpty {
              ForEach(tags, id: \.id) { tag in Text(tag.name) }
            } else {
              Text("No tags")
            }
          }
        } else {
          Text("Viewer notes are unavailable for this item.")
        }
      }
    }
    .navigationTitle("Notes and tags")
    .task(id: request) { await state.load { try await library.viewer.edits(id) } }
  }
}
