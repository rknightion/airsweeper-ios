import AirsweeperKit
import SwiftUI

struct ReadStatus<Output: Sendable>: View {
  let state: ReadState<Output>
  let retry: () -> Void

  var body: some View {
    if state.loading {
      ProgressView("Loading")
    } else if let error = state.error {
      Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
      if case .several(let choices) = error {
        RecordingChoices(choices: choices)
      } else {
        Button("Try again", action: retry)
      }
    }
  }
}

struct RecordingChoices: View {
  let choices: [ItemRef]
  var body: some View {
    ForEach(choices, id: \.self) { choice in
      NavigationLink {
        ItemView(id: choice)
      } label: {
        Text("Recording \(choice.recording)")
      }
    }
  }
}

struct Results: View {
  let calls: Bool
  @State private var groups = false
  @State private var text = ""
  @State private var submitted = ""
  @State private var filters = SearchOptions()
  @State private var editing = false
  @State private var revision = UUID()

  private var scope: Scope { calls ? (groups ? .conversations : .calls) : .everything }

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
      .searchable(text: $text, prompt: calls ? "Find a call" : "Words or viewer filters")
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

struct SearchRows: View {
  let query: Search
  let scope: Scope
  var groups: Binding<Bool>? = nil
  var applied = ""
  var clear: (() -> Void)? = nil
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
        Section {
          Text(applied)
          Button("Clear filters", systemImage: "xmark.circle", action: clear)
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

private struct HitLabel: View {
  let hit: Hit

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(hit.title).font(.headline)
      Text(hit.t.formatted(date: .abbreviated, time: .standard))
      Text("\(hit.kind.rawValue.capitalized) · \(frequencyLabel(hit.freqHz))")
        .foregroundStyle(.secondary)
      if hit.encrypted {
        Label("Encrypted", systemImage: "lock")
      } else {
        if hit.sound == true { Label("Audio", systemImage: "waveform") }
        if let text = hit.text { Text(text).lineLimit(3) }
      }
      if !hit.tags.isEmpty { Text(hit.tags.joined(separator: ", ")).font(.subheadline) }
    }
    .accessibilityElement(children: .combine)
  }
}

private struct GroupLabel: View {
  let group: ConversationCard

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(group.to?.display ?? group.title).font(.headline)
      Text(group.start.formatted(date: .abbreviated, time: .standard))
      Text("\(group.matching) matching out of \(group.calls) · \(frequencyLabel(group.freqHz))")
        .foregroundStyle(.secondary)
      if group.encrypted {
        Label("Encrypted", systemImage: "lock")
      } else {
        if group.someEncrypted { Label("Some calls encrypted", systemImage: "lock") }
        if let preview = group.found?.text ?? group.firstWords { Text(preview).lineLimit(3) }
        if group.sound { Label("Audio", systemImage: "waveform") }
      }
    }
    .accessibilityElement(children: .combine)
  }
}

private struct FilterSheet: View {
  let calls: Bool
  @State var draft: SearchOptions
  let apply: (SearchOptions) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(Library.self) private var library
  @State private var catalogue = ReadState<Catalogue>()

  var body: some View {
    NavigationStack {
      Form {
        Section("Match") {
          if !calls {
            Picker("Kind", selection: $draft.kind) {
              Text("Any").tag(Kind?.none)
              ForEach(Kind.allCases, id: \.self) { kind in
                Text(kind.rawValue.capitalized).tag(Optional(kind))
              }
            }
          }
          Toggle("Allow spelling variations", isOn: $draft.fuzzy)
          Toggle("Has audio", isOn: $draft.audio)
          Toggle("Viewer favourite", isOn: $draft.favourite)
          Toggle("Has a note", isOn: $draft.note)
          TextField("Tag", text: $draft.tag)
        }
        Section("Channel") {
          TextField("Frequency in Hz", text: $draft.frequency).keyboardType(.numberPad)
          TextField("Radio or group identity", text: $draft.identity)
          TextField("Receiver", text: $draft.receiver)
          TextField("Signal type", text: $draft.type)
          if let guide = catalogue.value {
            NavigationLink("Choose from catalogue") {
              TypePicker(entries: guide.entries) { draft.type = $0 }
            }
          } else if catalogue.error != nil {
            Text("Catalogue unavailable. You can still enter a type.")
          }
        }
        Section("Time on this phone") {
          TimeEdge(title: "From", date: $draft.from)
          TimeEdge(title: "Before", date: $draft.to)
        }
        Section("Checks") {
          Picker("Encryption", selection: $draft.encrypted) {
            Text("Any").tag(Bool?.none)
            Text("Clear").tag(Optional(false))
            Text("Encrypted").tag(Optional(true))
          }
          if !calls {
            Toggle("Include routine frames", isOn: $draft.routine)
            Picker("Check", selection: $draft.checked) {
              Text("Any").tag(Check?.none)
              Text("Passed").tag(Optional(Check.passed))
              Text("Failed").tag(Optional(Check.failed))
              Text("No check").tag(Optional(Check.none))
            }
          }
        }
        if let problem = draft.validation { Text(problem) }
        Button("Reset filters") { draft = SearchOptions() }
      }
      .autocorrectionDisabled()
      .textInputAutocapitalization(.never)
      .navigationTitle("Filters")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Apply") {
            apply(draft)
            dismiss()
          }.disabled(draft.validation != nil)
        }
      }
      .task { await catalogue.load { try await library.viewer.catalogue() } }
    }
  }
}

private struct TypePicker: View {
  let entries: [Catalogue.Entry]
  let select: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var term = ""

  var body: some View {
    List(entries) { entry in
      if let type = entry.type,
        term.isEmpty || entry.name.localizedCaseInsensitiveContains(term)
          || type.localizedCaseInsensitiveContains(term)
      {
        Button {
          select(type)
          dismiss()
        } label: {
          VStack(alignment: .leading) {
            Text(entry.name)
            Text(type).font(.caption).foregroundStyle(.secondary)
          }
        }
      }
    }
    .navigationTitle("Signal type")
    .searchable(text: $term)
  }
}

private struct TimeEdge: View {
  let title: String
  @Binding var date: Date?

  var body: some View {
    Toggle(
      title,
      isOn: Binding(
        get: { date != nil },
        set: { date = $0 ? Calendar.current.dateInterval(of: .minute, for: Date())?.start : nil }))
    if date != nil {
      DatePicker(title, selection: Binding(get: { date ?? Date() }, set: { date = $0 }))
        .labelsHidden().accessibilityLabel(title)
    }
  }
}
