import AirsweeperKit
import SwiftUI

struct Results: View {
  let calls: Bool
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var groups = false
  @State private var text = ""
  @State private var submitted = ""
  @State private var filters: SearchOptions = {
    var draft = SearchOptions()
    #if DEBUG
      if ViewerFixture.selected != nil,
        ProcessInfo.processInfo.arguments.contains("-invalid-search-draft")
      {
        draft.frequency = "invalid"
      }
    #endif
    return draft
  }()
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
        if let query = try? filters.search(submitted, scope: scope) {
          SearchRows(
            query: query, scope: scope, groups: calls ? $groups : nil,
            applied: filters.summary,
            clear: filters == SearchOptions()
              ? nil
              : {
                filters = SearchOptions()
                submit()
              }
          )
          .id(revision)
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
