import AirsweeperKit
import SwiftUI

struct SavedSearchesView: View {
  @Environment(Library.self) private var library
  @State private var state = ReadState<[SavedSearch]>()
  @State private var reload = UUID()
  @State private var writing = false
  @State private var notice: String?
  @State private var pendingRename: SavedSearch?
  @State private var pendingDelete: SavedSearch?
  @State private var confirmingDelete = false

  var body: some View {
    List {
      NavigationLink {
        FollowingView()
      } label: {
        SavedSearchRowLabel("Following", systemImage: "waveform")
      }
      .accessibilityIdentifier("following")
      if let notice { Text(notice) }
      if let searches = state.value {
        if searches.isEmpty {
          ContentUnavailableView(
            "No saved searches", systemImage: "bookmark",
            description: Text("Choose Save search from Search to keep the filters and order."))
        }
        ForEach(searches) { search in
          Section {
            NavigationLink {
              SavedSearchResults(search: search)
            } label: {
              SavedSearchRowLabel("Run search", systemImage: "magnifyingglass")
                .accessibilityLabel("Run \(search.name)")
            }
            .accessibilityIdentifier("run-saved-search")
            Button("Follow", systemImage: "waveform") {
              Task { await follow(search) }
            }
            .accessibilityLabel("Follow \(search.name)")
            .accessibilityIdentifier("follow-saved-search")
            .disabled(state.loading || state.error != nil || writing)
            Button("Rename", systemImage: "pencil") {
              notice = nil
              pendingRename = search
            }
            .accessibilityLabel("Rename \(search.name)")
            .accessibilityIdentifier("rename-saved-search")
            .disabled(state.loading || state.error != nil || writing)
            Button(role: .destructive) {
              pendingDelete = search
              confirmingDelete = true
            } label: {
              SavedSearchRowLabel("Delete search", systemImage: "trash")
            }
            .accessibilityLabel("Delete \(search.name)")
            .accessibilityIdentifier("delete-saved-search")
            .disabled(state.loading || state.error != nil || writing)
          } header: {
            Text(search.name)
              .fixedSize(horizontal: false, vertical: true)
              .textCase(nil)
          }
        }
      }
      SharedSearchReadStatus(state: state) { reload = UUID() }
      if writing { ProgressView("Saving change") }
    }
    .filterFixtureTextSize()
    .navigationTitle("Saved searches")
    .toolbar {
      Button("Refresh saved searches", systemImage: "arrow.clockwise") { reload = UUID() }
        .disabled(writing)
    }
    .task(id: reload) { await read() }
    .sheet(item: $pendingRename) { search in
      RenameSavedSearchSheet(search: search) { await read() }
    }
    .confirmationDialog(
      "Delete saved search?", isPresented: $confirmingDelete, titleVisibility: .visible,
      presenting: pendingDelete
    ) { search in
      Button("Delete", role: .destructive) { Task { await remove(search) } }
    } message: { search in
      Text("Delete \(search.name) from the viewer? This does not stop Following it.")
    }
  }

  private func read() async {
    await state.load { try await library.viewer.savedSearches() }
  }

  private func follow(_ search: SavedSearch) async {
    guard !writing && !state.loading else { return }
    writing = true
    notice = nil
    defer { writing = false }
    do {
      _ = try await library.viewer.follow(search)
      notice = "Search followed. Open Following to see unheard calls."
    } catch ViewerError.writeUnconfirmed {
      notice = "The follow may have been saved. Check Following before trying again."
    } catch {
      notice = sharedSearchMessage(error)
    }
  }

  private func remove(_ search: SavedSearch) async {
    guard !writing && !state.loading else { return }
    writing = true
    notice = nil
    defer { writing = false }
    do {
      try await library.viewer.deleteSearch(search)
      await read()
    } catch ViewerError.http(409, _) {
      notice = "The saved search changed elsewhere. Review the refreshed list before deleting."
      await read()
    } catch ViewerError.writeUnconfirmed {
      notice = "The search may have been deleted. Check the refreshed list before trying again."
      await read()
    } catch {
      notice = sharedSearchMessage(error)
    }
  }
}

private struct SavedSearchResults: View {
  let search: SavedSearch

  var body: some View {
    Group {
      switch Result(catching: { try search.address.search() }) {
      case .success(let query):
        SearchRows(query: query, scope: .everything)
      case .failure(let error):
        ContentUnavailableView {
          Label("Cannot run this search", systemImage: "exclamationmark.triangle")
        } description: {
          Text(error.localizedDescription)
        }
      }
    }
    .navigationTitle(search.name)
  }
}
