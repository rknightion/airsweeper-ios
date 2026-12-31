import AirsweeperKit
import SwiftUI

struct SearchRows: View {
  let query: Search
  let scope: Scope
  var groups: Binding<Bool>? = nil
  var applied = ""
  var clear: (() -> Void)? = nil
  var chips: [FilterChip] = []
  var removeChip: ((FilterChip.ID) -> Void)? = nil
  var useSuggestedDates: ((Problem.Dates) -> Void)? = nil
  @Environment(Library.self) private var library
  @State private var state = ReadState<ResultsList>()
  @State private var request = UUID()
  @State private var completed: UUID?
  @State private var more = false
  @State private var arrivals: AirsweeperKit.Count?

  var body: some View {
    List {
      if let groups {
        Picker("Show", selection: groups) {
          Text("Calls").tag(false)
          Text("Conversations").tag(true)
        }.pickerStyle(.menu)
      }
      if let clear {
        if let removeChip, !chips.isEmpty {
          FilterChipBar(chips: chips, remove: removeChip, clear: clear)
        } else {
          Section {
            Text(applied)
            Button("Clear filters", systemImage: "xmark.circle", action: clear)
          }
        }
      }
      if let page = state.value {
        if let arrivals, arrivals.count > 0 {
          Button("Show new matches (\(arrivals.count)\(arrivals.state == "exact" ? "" : "+"))") {
            fetch(false)
          }
        }
        if page.indexing { Text("The viewer is still indexing. Refresh for the latest results.") }
        ForEach(page.notes.indices, id: \.self) { index in Text(page.notes[index]) }
        ForEach(page.rows) { row in
          switch row {
          case .item(let hit):
            NavigationLink {
              ItemView(id: hit.id)
            } label: {
              HitLabel(hit: hit)
            }
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
              if hit.kind == .call && hit.sound == true && !hit.encrypted { PlayButton(id: hit.id) }
            }
          case .group(let group):
            NavigationLink {
              ConversationView(id: group.id, query: page.query)
            } label: {
              GroupLabel(group: group)
            }
          }
        }
        if page.after != nil && state.error == nil && !state.loading {
          if let edge = page.searchedBackTo {
            Text("Searched back to \(edge.formatted())").foregroundStyle(.secondary)
          }
          Button("Load more") { fetch(true) }
        } else if page.rows.isEmpty && page.after == nil && !page.indexing {
          ContentUnavailableView(
            page.empty == "no_capture" ? "No recording covers this search" : "No matches",
            systemImage: "magnifyingglass", description: Text("Try fewer filters or another date."))
        }
      }
      ReadStatus(state: state) {
        if case .http(_, let problem?) = state.error, problem.needsFreshPage {
          fetch(false)
        } else {
          fetch(more)
        }
      }
      if let useSuggestedDates {
        FilterDateSuggestion(error: state.error, apply: useSuggestedDates)
      }
    }
    .task(id: request) {
      guard completed != request else { return }
      let start = ResultsList(query, scope: scope)
      let previous = more ? state.value ?? start : start
      await state.load { try await previous.next(using: library.viewer) }
      guard !Task.isCancelled else { return }
      completed = request
      if !more && state.error == nil { arrivals = nil }
    }
    .toolbar {
      Button("Refresh", systemImage: "arrow.clockwise") { fetch(false) }
    }
    .task(id: state.value?.marker) {
      guard let marker = state.value?.marker else { return }
      do {
        while !Task.isCancelled {
          try await Task.sleep(for: .seconds(45))
          let result = try await library.viewer.arrivals(
            query, in: scope == .conversations ? .conversations : .search, since: marker)
          try Task.checkCancellation()
          arrivals = result
        }
      } catch {
        // A failed arrivals check leaves the list available for manual refresh.
        return
      }
    }
  }

  private func fetch(_ append: Bool) {
    more = append
    request = UUID()
  }
}
