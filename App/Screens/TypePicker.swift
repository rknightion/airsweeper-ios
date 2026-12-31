import AirsweeperKit
import SwiftUI

struct TypePicker: View {
  let title: String
  let options: [FilterChoice]
  @Binding var selection: [FilterChoice]
  let manual: Bool
  @State private var search = ""

  var body: some View {
    FilterChoiceList(
      title: title, options: options, selection: $selection, search: $search, manual: manual
    )
    .filterFixtureTextSize()
  }
}

struct IdentityPicker: View {
  let title: String
  let kind: CallIdentityKind
  let initial: CallFilterChoices?
  @Binding var selected: FilterChoice?
  @Environment(Library.self) private var library
  @State private var search = ""
  @State private var results = ReadState<CallFilterChoices>()
  @State private var answered: String?

  private var term: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    let reply = answered == term && results.error == nil && !results.loading ? results.value : nil
    let message: String? =
      if results.loading || (answered != term && (!term.isEmpty || initial == nil)) {
        "Looking up choices…"
      } else if results.error != nil && answered == term {
        "Choices are unavailable. You can still enter an identity in Filters."
      } else if reply?.loading == true || initial?.loading == true {
        "The viewer is still indexing some choices."
      } else { nil }
    FilterChoiceList(
      title: title, options: (reply ?? initial)?.identities(kind) ?? [],
      selection: Binding(get: { selected.map { [$0] } ?? [] }, set: { selected = $0.last }),
      search: $search, message: message
    )
    .filterFixtureTextSize()
    .task(id: term) {
      let lookup = term
      if lookup.isEmpty && initial != nil { return }
      do {
        if !lookup.isEmpty { try await Task.sleep(for: .milliseconds(300)) }
        await results.load { try await library.viewer.callFilterChoices(kind, matching: lookup) }
        try Task.checkCancellation()
        answered = lookup
      } catch { return }
    }
  }
}

private struct FilterChoiceList: View {
  let title: String
  let options: [FilterChoice]
  @Binding var selection: [FilterChoice]
  @Binding var search: String
  var manual = false
  var message: String?
  @Environment(\.dynamicTypeSize) private var textSize

  var body: some View {
    let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let visible = matching(term)
    List {
      if !selection.isEmpty {
        Section {
          ForEach(selection) { row($0, selected: true) }
        } header: {
          FilterSectionTitle("Selected")
        }
      }
      if !visible.isEmpty {
        Section {
          ForEach(visible) { row($0, selected: false) }
        } header: {
          FilterSectionTitle("Available")
        }
      } else if let message {
        Text(message)
      } else if selection.isEmpty {
        Text(term.isEmpty ? "No choices from the viewer" : "No matching choices")
      }
      if manual && !term.isEmpty && !options.contains(where: { $0.id == term })
        && !selection.contains(where: { $0.id == term })
      {
        if term.unicodeScalars.count <= 500 && !term.contains("\0") {
          Button("Use “\(term)”") {
            selection.append(FilterChoice(term))
            search = ""
          }
          .tint(Color.primary)
        } else {
          Text("Enter up to 500 characters, without null characters.")
        }
      }
    }
    .navigationTitle(title)
    .searchable(text: $search, prompt: textSize.isAccessibilitySize ? "Find" : "Find a choice")
    .autocorrectionDisabled()
    .textInputAutocapitalization(.never)
    .scrollDismissesKeyboard(.interactively)
  }

  private func matching(_ term: String) -> [FilterChoice] {
    var seen = Set(selection.map(\.id))
    return options.filter { choice in
      seen.insert(choice.id).inserted
        && (term.isEmpty || choice.title.localizedCaseInsensitiveContains(term)
          || choice.id.localizedCaseInsensitiveContains(term)
          || choice.detail?.localizedCaseInsensitiveContains(term) == true)
    }
  }

  private func row(_ choice: FilterChoice, selected: Bool) -> some View {
    Button {
      if selected { selection.removeAll { $0.id == choice.id } } else { selection.append(choice) }
    } label: {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading) {
          Text(choice.title)
          if let detail = choice.detail { Text(detail).font(.subheadline) }
        }
        .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 8)
        if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
      }
      .font(.body)
      .foregroundStyle(Color.primary)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("filter-choice-value-\(choice.id)")
    .accessibilityHint(selected ? "Removes this choice" : "Selects this choice")
  }
}
