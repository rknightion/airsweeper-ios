import AirwavesKit
import SwiftUI

struct Results: View {
  let calls: Bool
  @Environment(Library.self) private var library
  @State private var text = ""
  @State private var submitted = ""
  @State private var hits: [Hit] = []
  @State private var after: String?
  @State private var message: String?
  @State private var pending: Request? = Request()
  @State private var failed: Request?

  private struct Request: Equatable {
    let id = UUID()
    var cursor: String?
  }

  var body: some View {
    NavigationStack {
      List {
        if let message {
          Text(message).foregroundStyle(.secondary)
          if let failed {
            Button("Try again") { pending = Request(cursor: failed.cursor) }
              .disabled(pending != nil)
          }
        }
        ForEach(hits) { hit in
          NavigationLink {
            ItemView(id: hit.id)
          } label: {
            VStack(alignment: .leading, spacing: 5) {
              Text(hit.title).font(.headline)
              Text(hit.t.formatted())
              Text("\(hit.freqHz.formatted()) Hz").foregroundStyle(.secondary)
              if hit.encrypted {
                Label("Encrypted", systemImage: "lock")
              } else if let text = hit.text {
                Text(text).lineLimit(3)
              }
            }
            .accessibilityElement(children: .combine)
          }
        }
        if pending != nil {
          ProgressView("Loading results")
        } else if let after, failed == nil {
          Button("Load more") { pending = Request(cursor: after) }
        } else if hits.isEmpty && message == nil {
          Text("No matches")
        }
      }
      .navigationTitle(calls ? "Calls" : "Search")
      .searchable(text: $text, prompt: calls ? "Find a call" : "Words or viewer filters")
      .onSubmit(of: .search) { submit() }
      .onChange(of: text) {
        if text.isEmpty && !submitted.isEmpty { submit() }
      }
      .toolbar {
        Button("Refresh", systemImage: "arrow.clockwise") { pending = Request() }
      }
      .task(id: pending) {
        guard let request = pending else { return }
        await load(request)
      }
    }
  }

  private func submit() {
    submitted = text
    hits = []
    after = nil
    pending = Request()
  }

  private func load(_ request: Request) async {
    message = nil
    failed = nil
    let query = Search(submitted)
    do {
      let page: Page<Hit>
      if calls {
        page = try await library.viewer.calls(query, after: request.cursor)
      } else {
        page = try await library.viewer.search(query, after: request.cursor)
      }
      guard pending == request, !Task.isCancelled else { return }
      if request.cursor == nil { hits = [] }
      hits.append(contentsOf: page.items)
      after = page.after
      if page.loading || page.indexing {
        message = "The viewer is still indexing. Refresh for the latest results."
      } else if page.empty == "no_capture" {
        message = "No recording covers this search."
      }
    } catch {
      guard pending == request, !Task.isCancelled else { return }
      if case ViewerError.http(_, let problem?) = error, problem.needsFreshPage {
        failed = Request()
        after = nil
      } else {
        failed = request
      }
      message = error.localizedDescription
    }
    pending = nil
  }
}

struct ItemView: View {
  let id: ItemRef
  @Environment(Library.self) private var library
  @Environment(CallPlayer.self) private var player
  @State private var item: Item?
  @State private var sound: AudioState.Copy?
  @State private var error: String?
  @State private var attempt = UUID()

  var body: some View {
    List {
      if let item {
        Section {
          if item.moved { Text("The viewer updated this item.") }
          if item.encrypted {
            Label(item.reason ?? "Encrypted", systemImage: "lock")
          } else if item.kind == .call {
            if let sound {
              if sound.available {
                Button("Play call", systemImage: "play.fill") {
                  do { player.start(try library.viewer.audioURL(item.id)) } catch {
                    self.error = error.localizedDescription
                  }
                }
              } else {
                Text(sound.message ?? "Audio unavailable")
              }
            } else if error == nil {
              ProgressView("Checking sound")
            }
          }
          let saved = library.saved.contains { $0.id == id || $0.id == item.id }
          Button(
            saved ? "Remove from Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark"
          ) {
            library.toggle(item, opened: id)
          }
        }
        if !item.encrypted {
          ForEach(item.texts.indices, id: \.self) { index in
            let part = item.texts[index]
            Text(part.text ?? part.hidden ?? "No text").textSelection(.enabled)
          }
          ForEach(item.transcripts.indices, id: \.self) { index in
            let part = item.transcripts[index]
            Text(part.text ?? part.state).textSelection(.enabled)
          }
        }
        ForEach(item.heard.indices, id: \.self) { index in
          let part = item.heard[index]
          if let value = display(part) {
            LabeledContent(part.label, value: value)
          }
        }
      } else if error == nil {
        ProgressView("Opening item")
      }
      if let error {
        Text(error)
        Button("Try again") { attempt = UUID() }
      }
    }
    .navigationTitle(item?.type ?? "Item")
    .task(id: attempt) {
      error = nil
      sound = nil
      do {
        let detail = try await library.viewer.item(id)
        try Task.checkCancellation()
        item = detail
        if detail.kind == .call && !detail.encrypted {
          let audio = try await library.viewer.audioState(detail.id)
          try Task.checkCancellation()
          sound = audio.original
        }
      } catch is CancellationError {
      } catch {
        self.error = error.localizedDescription
      }
    }
  }

  private func display(_ part: Part) -> String? {
    if let message = part.hidden ?? part.says { return message }
    let unit = part.unit.map { " " + $0 } ?? ""
    switch part.value {
    case .string(let value): return value + unit
    case .integer(let value): return value.formatted() + unit
    case .number(let value): return value.formatted() + unit
    case .bool(let flag): return flag ? "Yes" : "No"
    default: return nil
    }
  }
}
