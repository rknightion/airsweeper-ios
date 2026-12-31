import AirsweeperKit
import SwiftUI

struct SavedView: View {
  @Environment(Library.self) private var library
  @State private var state = ReadState<[ItemRef: LinkStatus]>()
  @State private var retry = UUID()
  @State private var resolved: [ItemRef] = []

  var body: some View {
    List {
      DownloadLink(title: "Downloads")
      if !library.saved.isEmpty {
        ReadStatus(state: state) { retry = UUID() }
        ForEach(library.saved) { bookmark in
          let status = state.value?[bookmark.id]
          NavigationLink {
            if case .ambiguous(let choices, let more) = status {
              List {
                Text("Choose a recording to open. Save the chosen item to keep its own link.")
                if more { Text("Only the first 20 recordings are shown.") }
                RecordingChoices(choices: choices)
              }.navigationTitle("Choose recording")
            } else {
              ItemView(id: bookmark.id)
            }
          } label: {
            VStack(alignment: .leading) {
              Text(bookmark.type).font(.headline)
              Text(bookmark.savedAt.formatted()).foregroundStyle(.secondary)
              if case .gone = status { Text("Missing from the viewer. Link kept.") }
              if case .ambiguous = status { Text("Several recordings") }
            }.accessibilityElement(children: .combine)
          }
        }.onDelete { library.remove($0) }
      } else {
        VStack(spacing: 8) {
          Image(systemName: "bookmark")
            .font(.largeTitle)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
          Text("No saved items")
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
          Text("Choose Save on an item. Links stay on this device.")
            .font(.body)
            .foregroundStyle(.primary.opacity(0.7))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
      }
    }
    .navigationTitle("Saved")
    .toolbar { Button("Refresh saved links", systemImage: "arrow.clockwise") { retry = UUID() } }
    .task(id: retry) { await resolve() }
    .onChange(of: library.saved.map(\.id)) { _, ids in
      if ids != resolved { retry = UUID() }
    }
  }

  private func resolve() async {
    let ids = library.saved.map(\.id)
    await state.load {
      let results = try await library.viewer.resolve(ids)
      return Dictionary(zip(ids, results), uniquingKeysWith: { first, _ in first })
    }
    guard !Task.isCancelled, ids == library.saved.map(\.id), state.error == nil,
      let results = state.value
    else { return }
    library.update(
      results.compactMapValues { status in
        if case .moved(let new) = status { return new }
        return nil
      })
    // Applying the viewer’s own moves is not a user edit. Do not look them up again.
    resolved = library.saved.map(\.id)
  }
}
