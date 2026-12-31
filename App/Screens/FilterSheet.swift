import AirsweeperKit
import SwiftUI

struct FilterSheet: View {
  let calls: Bool
  @State var draft: SearchOptions
  let apply: (SearchOptions) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(Library.self) private var library
  @State private var catalogue = ReadState<Catalogue>()

  var body: some View {
    NavigationStack {
      Form {
        Section("Match") {
          if !calls {
            Picker("Kind", selection: $draft.kind) {
              Text("Any").tag(Kind?.none)
              ForEach(Kind.allCases, id: \.self) { kind in
                Text(kind.rawValue.capitalized).tag(Optional(kind))
              }
            }
          }
          Toggle("Allow spelling variations", isOn: $draft.fuzzy)
          Toggle("Has audio", isOn: $draft.audio)
          Toggle("Viewer favourite", isOn: $draft.favourite)
          Toggle("Has a note", isOn: $draft.note)
          TextField("Tag", text: $draft.tag)
        }
        Section("Channel") {
          TextField("Frequency in Hz", text: $draft.frequency).keyboardType(.numberPad)
          TextField("Radio or group identity", text: $draft.identity)
          TextField("Receiver", text: $draft.receiver)
          TextField("Signal type", text: $draft.type)
          if let guide = catalogue.value {
            NavigationLink("Choose from catalogue") {
              TypePicker(entries: guide.entries) { draft.type = $0 }
            }
          } else if catalogue.error != nil {
            Text("Catalogue unavailable. You can still enter a type.")
          }
        }
        Section("Time on this phone") {
          TimeEdge(title: "From", date: $draft.from)
          TimeEdge(title: "Before", date: $draft.to)
        }
        Section("Checks") {
          Picker("Encryption", selection: $draft.encrypted) {
            Text("Any").tag(Bool?.none)
            Text("Clear").tag(Optional(false))
            Text("Encrypted").tag(Optional(true))
          }
          if !calls {
            Toggle("Include routine frames", isOn: $draft.routine)
            Picker("Check", selection: $draft.checked) {
              Text("Any").tag(Check?.none)
              Text("Passed").tag(Optional(Check.passed))
              Text("Failed").tag(Optional(Check.failed))
              Text("No check").tag(Optional(Check.none))
            }
          }
        }
        if let problem = draft.validation { Text(problem) }
        Button("Reset filters") { draft = SearchOptions() }
      }
      .autocorrectionDisabled()
      .textInputAutocapitalization(.never)
      .navigationTitle("Filters")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Apply") {
            apply(draft)
            dismiss()
          }.disabled(draft.validation != nil)
        }
      }
      .task { await catalogue.load { try await library.viewer.catalogue() } }
    }
  }
}
