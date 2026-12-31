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
          if item.encrypted { Label(item.reason ?? "Encrypted", systemImage: "lock") }
          if item.kind == .call {
            if !item.encrypted { AudioOptions(id: item.id).id(item.id) }
            NavigationLink("Conversation") { ConversationView(id: item.id) }
          }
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
        NavigationLink("About \(item.type)") { GuideView(type: item.type) }
      }
    }
    .navigationTitle(detail.value?.type ?? "Item")
    .toolbar { Button("Refresh", systemImage: "arrow.clockwise") { attempt = UUID() } }
    .task(id: attempt) { await detail.load { try await library.viewer.item(id) } }
  }
}

private struct AudioOptions: View {
  let id: ItemRef
  @Environment(Library.self) private var library
  @State private var audio = ReadState<AudioState>()
  @State private var request = UUID()

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      ReadStatus(state: audio) { request = UUID() }
      if let sound = audio.value {
        if sound.original.available {
          PlayButton(id: id)
        } else {
          Text(sound.original.message ?? "Audio unavailable")
          Button("Check again") { request = UUID() }
        }
        if sound.cleaned.available { PlayButton(id: id, copy: .cleaned) }
      }
    }
    .buttonStyle(.bordered)
    .task(id: request) { await audio.load { try await library.viewer.audioState(id) } }
  }
}

private struct ItemSections: View {
  let item: Item

  var body: some View {
    Section("More detail") {
      if !item.encrypted {
        details("Call", item.call)
        details("Readings", item.readings)
        details("Position", item.position)
        details("Decoded fields", item.fields)
        if let raw = item.raw {
          DisclosureGroup("Raw bytes") {
            Text(raw).font(.body.monospaced()).textSelection(.enabled)
          }
        }
        if !item.corrections.isEmpty {
          DisclosureGroup("Corrections") {
            ForEach(item.corrections.indices, id: \.self) { index in
              let change = item.corrections[index]
              VStack(alignment: .leading) {
                Text(change.label).font(.headline)
                Text("Original \(change.original.display)")
                Text("Corrected \(change.corrected.display)")
                Text(change.at.formatted()).foregroundStyle(.secondary)
              }
            }
          }
        }
      }
      details("Signal", item.signal)
      details("Payload checks", item.checks.payload)
      details("Error correction", item.checks.corrected)
      details("Certainty", item.checks.certainty)
      details("Other checks", item.checks.other)
      details("Source", item.source)
      details("Setup", item.setup)
      ForEach(item.runs.indices, id: \.self) { index in
        details("Decoder run \(index + 1)", item.runs[index])
      }
      if !item.copies.isEmpty {
        DisclosureGroup("Other receptions") {
          ForEach(item.copies) { copy in
            NavigationLink {
              ItemView(id: copy.id)
            } label: {
              VStack(alignment: .leading) {
                Text(frequencyLabel(copy.freqHz))
                if let snr = copy.snrDb { Text("\(snr.formatted()) dB above noise") }
                if copy.favourite { Text("Viewer favourite") }
                if copy.note { Text("Has a note") }
                if !copy.tags.isEmpty { Text(copy.tags.joined(separator: ", ")) }
              }
            }
          }
        }
      }
    }
  }

  @ViewBuilder private func details(_ title: String, _ rows: [Part]) -> some View {
    if !rows.isEmpty {
      DisclosureGroup(title) { Parts(rows: rows) }
    }
  }
}

private struct Parts: View {
  let rows: [Part]

  var body: some View {
    ForEach(rows.indices, id: \.self) { index in
      let part = rows[index]
      if let children = part.parts, part.hidden == nil {
        DisclosureGroup(part.label) { Parts(rows: children) }
      } else if let find = part.find, part.hidden == nil {
        NavigationLink {
          SearchRows(query: Search(find), scope: .everything).navigationTitle(part.label)
        } label: {
          LabeledContent(part.label, value: part.display)
        }
        .accessibilityHint("Find related items")
      } else {
        LabeledContent(part.label, value: part.display).textSelection(.enabled)
      }
    }
  }
}

private struct GuideView: View {
  let type: String
  @Environment(Library.self) private var library
  @State private var guide = ReadState<Catalogue.Entry>()
  @State private var request = UUID()

  var body: some View {
    List {
      ReadStatus(state: guide) { request = UUID() }
      if let entry = guide.value {
        Text(entry.name).font(.title2)
        Text(entry.description)
        if let reason = entry.reason, !reason.isEmpty { Text(reason) }
        if let measurements = entry.measurements {
          ForEach(measurements.keys.sorted(), id: \.self) { key in
            LabeledContent(key, value: measurements[key] ?? "")
          }
        }
      }
    }
    .navigationTitle("Catalogue")
    .task(id: request) { await guide.load { try await library.viewer.entry("type:" + type) } }
  }
}

private struct NotesView: View {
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
