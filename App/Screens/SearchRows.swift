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
  @Environment(ViewerNotices.self) private var notices: ViewerNotices?
  @Environment(\.scenePhase) private var phase
  @State private var state = ListLifecycle()
  @State private var work = ScreenRequest<ListLifecycle.Action>(.refresh(nil))
  @State private var visible = false
  @State private var positions: [ItemRef: CGRect] = [:]
  @State private var unheardOnly = false

  private var active: Bool { visible && phase == .active }
  private var top: ItemRef? {
    positions.filter { $0.value.maxY > 1 }.min { $0.value.minY < $1.value.minY }?.key
  }

  var body: some View {
    let request = active ? work.id : nil
    let snapshot = active ? state.snapshot : nil
    let arrivalTask = ArrivalTask(
      snapshot: snapshot, revision: notices?.revision ?? 0, connected: notices?.connected == true)
    ScrollViewReader { proxy in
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
        if let page = state.page {
          if let arrivals = state.arrivals, arrivals.count > 0 {
            Button("Show new matches (\(arrivals.count)\(arrivals.state == "exact" ? "" : "+"))") {
              work.send(.refresh(nil))
            }
          }
          let rows = page.listeningRows(unheardOnly: unheardOnly, heard: library.listening.heard)
          total(page, shown: rows.count)
          if page.indexing { Text("The viewer is still indexing. Refresh for the latest results.") }
          ForEach(page.notes.indices, id: \.self) { index in Text(page.notes[index]) }
          ListListeningControls(page: page, unheardOnly: $unheardOnly)
          let first = DownloadRequest.firstCalls(rows)
          if !first.isEmpty {
            DownloadLink(
              title: first.count == 1
                ? "Download first call" : "Download first \(first.count) calls",
              request: .calls(first))
          }
          if unheardOnly && rows.isEmpty && !page.rows.isEmpty && page.after == nil
            && !page.indexing
          {
            Text("No unheard calls in these results.")
          }
          ForEach(rows) { row in
            result(row, query: page.query)
              .id(row.id)
              .onGeometryChange(for: CGRect.self) { geometry in
                geometry.frame(in: .named("results-list"))
              } action: {
                positions[row.id] = $0
              }
              .onDisappear { positions[row.id] = nil }
          }
          more(page)
        }
        if state.loading {
          ProgressView(state.continuing ? "Looking for more matches" : "Loading")
        } else if let update = state.updateRequired {
          Label(update.localizedDescription, systemImage: "exclamationmark.triangle")
        } else if let error = state.error {
          Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
          Button("Try again") {
            work.send(state.needsRestart ? .refresh(top) : state.action)
          }
          if let useSuggestedDates {
            FilterDateSuggestion(error: error, apply: useSuggestedDates)
          }
        }
      }
      .coordinateSpace(name: "results-list")
      .onChange(of: state.restore) { _, restored in
        if let restored { proxy.scrollTo(restored.row, anchor: .top) }
      }
    }
    .onAppear { visible = true }
    .onDisappear {
      visible = false
      work.releasePull()
    }
    .onChange(of: phase) { if phase != .active { work.releasePull() } }
    .refreshable { @MainActor in
      if active { await work.refresh(.refresh(top)) }
    }
    .toolbar {
      if state.continuing {
        Button("Stop", systemImage: "stop.circle") {
          state.stop()
          work.stop()
        }
      } else {
        Button("Refresh", systemImage: "arrow.clockwise") { work.send(.refresh(top)) }
      }
    }
    .task(id: request) {
      await work.perform(request) { action in
        await state.load(action, query: query, scope: scope, viewer: library.viewer)
      }
    }
    .task(id: snapshot) {
      if let snapshot {
        await state.countMatches(snapshot, query: query, scope: scope, viewer: library.viewer)
      }
    }
    .task(id: arrivalTask) {
      if let snapshot = arrivalTask.snapshot {
        await state.watchArrivals(
          snapshot, query: query, scope: scope, viewer: library.viewer,
          streamConnected: arrivalTask.connected)
      }
    }
  }

  @ViewBuilder private func result(_ row: ResultsList.Row, query: Search) -> some View {
    switch row {
    case .item(let hit):
      NavigationLink {
        ItemView(id: hit.id)
      } label: {
        ListeningHitLabel(hit: hit)
      }
      .swipeActions(edge: .leading, allowsFullSwipe: false) {
        if hit.canQueue { PlayButton(id: hit.id, channel: hit.freqHz) }
      }
    case .group(let group):
      NavigationLink {
        ConversationView(id: group.id, query: query)
      } label: {
        GroupLabel(group: group)
      }
    }
  }

  @ViewBuilder private func total(_ page: ResultsList, shown: Int) -> some View {
    Group {
      switch state.count?.state {
      case _ where unheardOnly:
        Text("\(shown) unheard calls loaded")
      case "exact":
        Text("\(state.count?.count ?? shown) matches")
      case "at least":
        Text("At least \(max(state.count?.count ?? 0, shown)) matches")
      case "working" where state.counting:
        Text("Counting matches · \(max(state.count?.count ?? 0, shown)) so far")
      case "working":
        Text("At least \(max(state.count?.count ?? 0, shown)) matches · count incomplete")
      case "stale":
        Text("\(state.count?.count ?? shown) matches · count out of date")
      default:
        if state.counting {
          Text("Counting matches · \(shown) loaded")
        } else if page.after == nil && !page.indexing {
          Text("\(shown) matches")
        } else {
          Text("\(shown) matches loaded")
        }
      }
    }.foregroundStyle(.secondary)
  }

  @ViewBuilder private func more(_ page: ResultsList) -> some View {
    if let cursor = page.after, state.error == nil, state.updateRequired == nil {
      if let edge = page.searchedBackTo {
        Text("Searched back to \(edge.formatted())").foregroundStyle(.secondary)
      }
      if !state.loading {
        let automatic = active && !work.pending && !state.stopped ? cursor : nil
        Button("Load more") { work.send(.next) }
          .task(id: automatic) {
            if automatic != nil && !Task.isCancelled && !work.pending { work.send(.next) }
          }
      }
    } else if page.rows.isEmpty && page.after == nil && !page.indexing {
      ContentUnavailableView(
        page.empty == "no_capture" ? "No recording covers this search" : "No matches",
        systemImage: "magnifyingglass", description: Text("Try fewer filters or another date."))
    }
  }
}

private struct ArrivalTask: Equatable {
  let snapshot: ListLifecycle.Snapshot?
  let revision: Int
  let connected: Bool
}
