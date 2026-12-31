import AirsweeperKit
import SwiftUI

struct RenameSavedSearchSheet: View {
  let search: SavedSearch
  let refresh: @MainActor () async -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(Library.self) private var library
  @State private var name: String
  @State private var saving = false
  @State private var finished = false
  @State private var error: String?

  init(search: SavedSearch, refresh: @escaping @MainActor () async -> Void) {
    self.search = search
    self.refresh = refresh
    _name = State(initialValue: search.name)
  }

  private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var canSave: Bool {
    !saving && !finished && trimmed != search.name && !trimmed.isEmpty
      && trimmed.unicodeScalars.count <= 120
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        SavedSearchSheetActions(
          done: finished, saving: saving, canSave: canSave,
          close: { dismiss() }, save: { Task { await rename() } })
        Form {
          TextField("Search name", text: $name)
            .accessibilityIdentifier("rename-search-name")
            .disabled(saving || finished)
          Text("Only the name changes. The filters and order stay the same.")
          if saving { ProgressView("Renaming") }
          if let error { Text(error) }
        }
      }
      .filterFixtureTextSize()
      .navigationTitle("Rename search")
      .navigationBarTitleDisplayMode(.inline)
    }
    .interactiveDismissDisabled(saving)
  }

  private func rename() async {
    guard canSave else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      _ = try await library.viewer.renameSearch(search, named: trimmed)
      await refresh()
      dismiss()
    } catch ViewerError.http(409, _) {
      await finish(
        "The saved search changed elsewhere. Review the latest version before renaming it.")
    } catch SavedSearchRenameError.missing {
      await finish(SavedSearchRenameError.missing.localizedDescription)
    } catch SavedSearchRenameError.viewerUpdateRequired {
      finished = true
      error = SavedSearchRenameError.viewerUpdateRequired.localizedDescription
    } catch ViewerError.writeUnconfirmed {
      await finish("The name may have changed. Check Saved searches before trying again.")
    } catch is CancellationError {
      await finish("The name may have changed. Check Saved searches before trying again.")
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func finish(_ message: String) async {
    finished = true
    error = message
    await refresh()
  }
}
