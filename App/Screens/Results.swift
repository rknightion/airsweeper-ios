import AirsweeperKit
import SwiftUI

struct Results: View {
  let calls: Bool
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var groups = false
  @State private var text = ""
  @State private var submitted = ""
  @State private var filters = SearchOptions()
  @State private var editing = false
  @State private var revision = UUID()

  private var scope: Scope { calls ? (groups ? .conversations : .calls) : .everything }

  private var searchPrompt: LocalizedStringKey {
    if typeSize.isAccessibilitySize { return calls ? "Calls" : "Search" }
    return calls ? "Find a call" : "Words or viewer filters"
  }

  var body: some View {
    NavigationStack {
      Group {
        switch Result(catching: { try filters.search(submitted, scope: scope) }) {
        case .success(let query):
          SearchRows(
            query: query, scope: scope, groups: calls ? $groups : nil,
            applied: filters.summary,
            clear: filters == SearchOptions()
              ? nil
              : {
                filters = SearchOptions()
                submit()
              },
            chips: filters.chips,
            removeChip: {
              filters.removeChip($0)
              submit()
            },
            useSuggestedDates: {
              filters.useSuggestedDates($0)
              // Retry the query the viewer refused, not any unsubmitted text in the field.
              revision = UUID()
            }
          )
          .id(revision)
        case .failure(let error):
          ContentUnavailableView(
            "Could not apply filters", systemImage: "exclamationmark.circle",
            description: Text(filters.validation ?? error.localizedDescription))
        }
      }
      .navigationTitle(calls ? "Calls" : "Search")
      .searchable(
        text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: searchPrompt
      )
      .onSubmit(of: .search) { submit() }
      .onChange(of: groups) { submit() }
      .onChange(of: text) {
        if text.isEmpty && !submitted.isEmpty { submit() }
      }
      .toolbar {
        Button("Filters", systemImage: "line.3.horizontal.decrease.circle") { editing = true }
          .accessibilityValue(filters == SearchOptions() ? "None" : "Applied")
      }
      .sheet(isPresented: $editing) {
        FilterSheet(calls: calls, draft: filters) { selected in
          filters = selected
          submit()
        }
      }
    }
  }

  private func submit() {
    submitted = text
    revision = UUID()
  }
}
