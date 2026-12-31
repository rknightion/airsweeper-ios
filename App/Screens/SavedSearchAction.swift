import AirsweeperKit
import SwiftUI

struct SavedSearchAction: View {
  let query: Search
  @State private var draft: Draft?

  private struct Draft: Identifiable {
    let id = UUID()
    let query: Search
  }

  var body: some View {
    Button("Save search", systemImage: "bookmark") { draft = Draft(query: query) }
      .labelStyle(.iconOnly)
      .tint(Color.primary)
      .accessibilityIdentifier("save-search")
      .sheet(item: $draft) { SaveSearchSheet(query: $0.query) }
  }
}

private struct SaveSearchSheet: View {
  let query: Search
  @Environment(\.dismiss) private var dismiss
  @Environment(Library.self) private var library
  @State private var name = ""
  @State private var saving = false
  @State private var saved = false
  @State private var uncertain = false
  @State private var error: String?

  private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        SavedSearchSheetActions(
          done: saved || uncertain, saving: saving,
          canSave: !trimmed.isEmpty && trimmed.unicodeScalars.count <= 120,
          close: { dismiss() }, save: { Task { await save() } })
        form
      }
      .filterFixtureTextSize()
      .navigationTitle("Save search")
      .navigationBarTitleDisplayMode(.inline)
    }
    .interactiveDismissDisabled(saving)
  }

  private var form: some View {
    Form {
      if saved {
        Label("Saved on the viewer", systemImage: "checkmark.circle")
      } else {
        TextField("Search name", text: $name)
          .accessibilityIdentifier("saved-search-name")
          .disabled(saving)
        if let sort = query.sort { LabeledContent("Order", value: sort.title) }
        Text("The viewer keeps the current search terms, filters and order together.")
        if saving { ProgressView("Saving") }
        if let error { Text(error) }
      }
    }
  }

  private func save() async {
    guard !saving && !saved && !uncertain else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      _ = try await library.viewer.saveSearch(named: trimmed, address: SavedSearchAddress(query))
      saved = true
    } catch ViewerError.writeUnconfirmed {
      uncertain = true
      error = "The search may have been saved. Check Saved searches before trying again."
    } catch {
      self.error = sharedSearchMessage(error)
    }
  }
}

struct SavedSearchSheetActions: View {
  let done, saving, canSave: Bool
  let close, save: () -> Void

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        closeButton.fixedSize()
        Spacer(minLength: 0)
        if !done { saveButton.fixedSize() }
      }
      VStack(alignment: .leading, spacing: 8) {
        closeButton
        if !done { saveButton }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .buttonStyle(.bordered)
    .tint(Color.primary)
    .padding(.horizontal, 20)
    .padding(.vertical, 4)
  }

  private var closeButton: some View {
    Button(action: close) { title(done ? "Done" : "Cancel") }.disabled(saving)
  }

  private var saveButton: some View {
    Button(action: save) { title("Save") }.disabled(saving || !canSave)
  }

  private func title(_ title: LocalizedStringKey) -> some View {
    Text(title).fixedSize(horizontal: false, vertical: true).frame(minHeight: 44)
  }
}

struct SavedSearchRowLabel: View {
  let title: LocalizedStringKey
  let systemImage: String

  init(_ title: LocalizedStringKey, systemImage: String) {
    self.title = title
    self.systemImage = systemImage
  }

  var body: some View {
    Label {
      Text(title).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: systemImage).accessibilityHidden(true)
    }
  }
}

func sharedSearchMessage(_ error: any Error) -> String {
  switch error {
  case ViewerError.http(404, nil), ViewerError.http(405, nil):
    "This viewer does not offer this feature. Update the viewer and try again."
  default:
    error.localizedDescription
  }
}

struct SharedSearchReadStatus<Output: Sendable>: View {
  let state: ReadState<Output>
  let retry: () -> Void

  var body: some View {
    if case .http(404, nil) = state.error {
      Text("This viewer does not offer this feature. Update the viewer and try again.")
    } else {
      ReadStatus(state: state, retry: retry)
    }
  }
}
