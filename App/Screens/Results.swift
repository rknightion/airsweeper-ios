import AirsweeperKit
import SwiftUI

struct Results: View {
  let calls: Bool
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var groups: Bool = {
    #if DEBUG
      return ViewerFixture.selected != nil
        && ProcessInfo.processInfo.arguments.contains("-fixture-groups")
    #else
      return false
    #endif
  }()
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
        switch Result(catching: { try filters.search(submitted, scope: scope) }) {
        case .success(let query):
          OrderedResults(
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
          .id(scope)
          .id(revision)
        case .failure(let error):
          ContentUnavailableView {
            Label("Check your filters", systemImage: "exclamationmark.triangle")
          } description: {
            Text(filters.validation ?? error.localizedDescription)
          } actions: {
            Button("Reset invalid filters") {
              filters = SearchOptions()
              submit()
            }
          }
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
        ToolbarItem(placement: .topBarTrailing) {
          FilterToolbarButton(applied: filters != SearchOptions(), isPresented: $editing)
            .frame(width: 44, height: 44)
        }
      }
      .sheet(isPresented: $editing) {
        FilterSheet(calls: calls, draft: filters) { selected in
          filters = selected
          submit()
        }
        .filterFixtureTextSize()
      }
    }
  }

  private func submit() {
    submitted = text
    revision = UUID()
  }
}
