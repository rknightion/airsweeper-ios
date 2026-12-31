import AirsweeperKit
import SwiftUI

struct FollowingView: View {
  @Environment(Library.self) private var library
  @State private var state = ReadState<[FollowedSearch]>()
  @State private var reload = UUID()

  var body: some View {
    List {
      if let followed = state.value {
        if followed.isEmpty {
          ContentUnavailableView(
            "Nothing followed yet", systemImage: "waveform",
            description: Text("Choose Follow on a saved search."))
        }
        ForEach(followed) { search in
          NavigationLink {
            FollowingDetail(search: search)
          } label: {
            Text(search.name).fixedSize(horizontal: false, vertical: true)
          }
          .accessibilityIdentifier("followed-search")
        }
      }
      SharedSearchReadStatus(state: state) { reload = UUID() }
    }
    .filterFixtureTextSize()
    .navigationTitle("Following")
    .toolbar {
      Button("Refresh following", systemImage: "arrow.clockwise") { reload = UUID() }
    }
    .task(id: reload) { await state.load { try await library.viewer.followedSearches() } }
  }
}

private struct FollowingDetail: View {
  let search: FollowedSearch
  @Environment(Library.self) private var library
  @Environment(CallPlayer.self) private var player
  @Environment(\.dynamicTypeSize) private var size
  @State private var state = ReadState<FollowReport>()
  @State private var reload = UUID()
  @State private var queue: [ItemRef] = []
  @State private var busy = false
  @State private var notice: String?

  var body: some View {
    List {
      if let notice { Text(notice) }
      if let report = state.value {
        Section {
          if report.unseenCalls == 0 {
            SavedSearchRowLabel("No unheard calls", systemImage: "checkmark.circle")
              .accessibilityIdentifier("no-unheard-calls")
          } else {
            count("Unheard calls", value: report.unseenCalls)
            count("With sound", value: report.audibleCalls)
          }
          if report.loading { Text("The viewer is indexing. Refresh for more matches.") }
          if let marked = report.marked {
            Text("Last marked seen: \(marked.formatted())")
          }
          Button {
            Task { await mark(report.marker) }
          } label: {
            SavedSearchRowLabel("Mark all as seen", systemImage: "checkmark")
          }
          .disabled(busy || state.loading || state.error != nil)
          Text(
            "Playing does not mark calls as seen. Marking covers all matches in this snapshot on the shared viewer."
          )
        }
        if !queue.isEmpty {
          Section("Playback") {
            Button {
              player.start(Playback(queue), using: library.viewer)
            } label: {
              SavedSearchRowLabel("Play unheard calls (\(queue.count))", systemImage: "play.fill")
            }
            if queue.count < report.audibleCalls {
              Button("Load more calls with sound") { Task { await loadMore(report) } }
                .disabled(busy || state.loading || state.error != nil)
            }
          }
        }
        let previews = report.items.filter { $0.kind == "call" }
        if !previews.isEmpty {
          Section("Recent unheard calls") {
            ForEach(previews) { preview in
              NavigationLink {
                ItemView(id: preview.id)
              } label: {
                VStack(alignment: .leading) {
                  Text(preview.t.formatted())
                  if preview.late { Text("Imported late") }
                }.accessibilityElement(children: .combine)
              }
              .swipeActions(edge: .leading, allowsFullSwipe: false) {
                if queue.contains(preview.id) { PlayButton(id: preview.id) }
              }
            }
          }
        }
      }
      SharedSearchReadStatus(state: state) { reload = UUID() }
      if busy { ProgressView("Updating following") }
    }
    .filterFixtureTextSize()
    .navigationTitle(state.value?.name ?? search.name)
    .toolbar {
      Button("Refresh unheard calls", systemImage: "arrow.clockwise") { reload = UUID() }
        .disabled(busy)
    }
    .task(id: reload) { await read() }
  }

  @ViewBuilder private func count(_ title: LocalizedStringKey, value: Int) -> some View {
    if size.isAccessibilitySize {
      VStack(alignment: .leading) {
        Text(title).fixedSize(horizontal: false, vertical: true)
        Text(value.formatted())
      }
      .accessibilityElement(children: .combine)
    } else {
      LabeledContent {
        Text(value.formatted())
      } label: {
        Text(title)
      }
    }
  }

  private func read() async {
    await state.load { try await library.viewer.followReport(search.id) }
    if !Task.isCancelled && state.error == nil {
      queue = state.value?.queue.map(\.id) ?? []
    }
  }

  private func mark(_ marker: String) async {
    guard !busy && !state.loading && state.error == nil else { return }
    busy = true
    notice = nil
    defer { busy = false }
    do {
      _ = try await library.viewer.markFollowSeen(search.id, marker: marker)
      await read()
    } catch ViewerError.http(409, _) {
      notice = "These matches changed. Review the refreshed list before marking it as seen."
      await read()
    } catch ViewerError.writeUnconfirmed {
      notice = "The matches may have been marked. Check the refreshed list before trying again."
      await read()
    } catch {
      notice = sharedSearchMessage(error)
    }
  }

  private func loadMore(_ report: FollowReport) async {
    guard !busy && !state.loading && state.error == nil else { return }
    busy = true
    notice = nil
    defer { busy = false }
    do {
      let next = try await library.viewer.followQueue(
        search.id, after: queue.count, marker: report.marker)
      let extra = next.queue.map(\.id)
      guard !extra.isEmpty, Set(queue + extra).count == queue.count + extra.count else {
        throw ViewerError.unexpectedReply
      }
      queue += extra
    } catch ViewerError.http(409, _) {
      notice = "These matches changed. The playback list has been refreshed."
      await read()
    } catch {
      notice = sharedSearchMessage(error)
    }
  }
}
