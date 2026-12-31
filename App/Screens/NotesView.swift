import AirsweeperKit
import SwiftUI

struct NotesView: View {
  let id: ItemRef
  @Environment(Library.self) private var library
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var state = ReadState<Edits>()
  @State private var detail = ReadState<Item>()
  @State private var request = UUID()
  @State private var editor: ItemEdit?

  private var canWrite: Bool {
    state.value?.canWrite == true && !state.loading && state.error == nil
  }

  var body: some View {
    List {
      if case .http(404, nil) = state.error {
        unavailable
      } else {
        ReadStatus(state: state, retry: refresh)
      }
      if let edits = state.value {
        if edits.available {
          let selected = detail.value?.id ?? id
          if canWrite {
            Button(
              edits.favourite == true ? "Remove viewer star" : "Star on viewer",
              systemImage: edits.favourite == true ? "star.fill" : "star"
            ) { open(.favourite(selected, enabled: edits.favourite != true)) }
          } else if edits.favourite == true {
            Label("Viewer favourite", systemImage: "star.fill")
          }
          Section("Note") {
            Text(edits.note ?? "No note").textSelection(.enabled)
            if canWrite { Button("Edit note") { open(.note(selected, current: edits.note)) } }
          }
          Section("Tags") {
            if let tags = edits.tags, !tags.isEmpty {
              ForEach(tags, id: \.id) { tag in
                VStack(alignment: .leading, spacing: 4) {
                  Text(tag.name)
                  if tag.automatic { Text("Automatic").font(.footnote) }
                  if tag.manual && canWrite {
                    Button {
                      open(.removeTag(selected, name: tag.name))
                    } label: {
                      Text("Remove manual tag").frame(minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove manual tag: \(tag.name)")
                  }
                }
              }
            } else {
              Text("No tags")
            }
            if canWrite { Button("Add tag") { open(.tag(selected)) } }
          }
          itemEdits
          NavigationLink("Recent changes") {
            RecentChangesView(writable: canWrite, onUndo: refresh)
          }
        } else {
          unavailable
        }
      }
    }
    .modifier(EditControlTint())
    .navigationTitle("Notes and tags")
    .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .automatic)
    .task(id: request) {
      await state.load { try await library.viewer.edits(id) }
      if state.value?.available == true && !Task.isCancelled {
        await detail.load { try await library.viewer.item(id) }
      }
    }
    .sheet(item: $editor, onDismiss: refresh) { editor in
      EditSheet(parentTypeSize: typeSize) { ItemEditView(field: editor.field) }
    }
  }

  @ViewBuilder private var itemEdits: some View {
    ReadStatus(state: detail, retry: refresh)
    if let item = detail.value, !detail.loading && detail.error == nil {
      if let transcript = item.transcriptEdit, canWrite || transcript.saved != nil {
        Section("Transcript") {
          if let saved = transcript.saved {
            EditVersion(label: "Saved correction", value: .string(saved))
          }
          if canWrite { Button("Correct transcript") { open(.transcript(transcript)) } }
        }
      }
      let names = item.identities.filter { $0.nameRole != nil }
      if !names.isEmpty {
        Section("Radio and talkgroup names") {
          ForEach(names.indices, id: \.self) { index in
            let person = names[index]
            if canWrite, let identity = person.id, let role = person.nameRole {
              Button {
                open(.name(identity, role: role, value: person.value, current: person.name))
              } label: {
                VStack(alignment: .leading, spacing: 4) {
                  Text("Name \(role.rawValue)")
                  Text(person.display).font(.footnote).foregroundStyle(Color.primary)
                }
              }
              .accessibilityIdentifier("viewer-name-\(role.rawValue)-\(index)")
            } else {
              Text(person.display)
            }
          }
        }
      }
    }
  }

  private var unavailable: some View { Text("Viewer notes are unavailable for this item.") }
  private func open(_ field: ItemEdit.Field) { editor = ItemEdit(field: field) }
  private func refresh() { request = UUID() }
}
