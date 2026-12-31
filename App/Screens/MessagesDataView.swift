import AirsweeperKit
import SwiftUI

struct MessagesDataDestination: View {
  let day: Day

  var body: some View {
    NavigationLink {
      MessagesDataView(day: day)
    } label: {
      Label("Messages and data", systemImage: "text.bubble")
    }
    .accessibilityIdentifier("day-messages-and-data")
  }
}

private struct MessagesDataView: View {
  let day: Day
  @State private var section = MessageSection.messages
  @State private var checkedAndClear = false

  private struct Selection: Hashable {
    let section: MessageSection
    let checkedAndClear: Bool
    let from, to: Date
  }

  var body: some View {
    let selection = Selection(
      section: section, checkedAndClear: checkedAndClear, from: day.from, to: day.to)
    MessagesDataRows(
      initial: MessagesList(section, from: day.from, to: day.to, checkedAndClear: checkedAndClear),
      section: section
    ) {
      Section {
        Picker("List", selection: $section) {
          ForEach(MessageSection.allCases, id: \.self) { one in Text(one.title).tag(one) }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("message-list-kind")
        Toggle("Checked and clear", isOn: $checkedAndClear)
      } footer: {
        Text(
          "Only passed checks on unencrypted items. A header check does not confirm the whole payload."
        )
      }
    }
    .id(selection)
    .navigationTitle("Messages and data")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct MessagesDataRows<Controls: View>: View {
  let initial: MessagesList
  let section: MessageSection
  @ViewBuilder let controls: () -> Controls
  @Environment(Library.self) private var library
  @Environment(\.scenePhase) private var phase
  @State private var state = MessagesPaging()
  @State private var work = ScreenRequest<MessagesPaging.Action>(.refresh)
  @State private var visible = false

  private var idle: Bool {
    !work.pending && !state.loading && !state.stopped && state.error == nil
  }

  var body: some View {
    let request = visible && phase == .active ? work.id : nil
    List {
      controls()
      if let result = state.result, let page = result.page {
        Section(section.title) {
          if page.loading || page.indexing { Text("The viewer is still indexing this list.") }
          ForEach(page.notes.indices, id: \.self) { index in Text(page.notes[index]) }
          ForEach(result.rows) { row in
            NavigationLink {
              ItemView(id: row.id)
            } label: {
              MessageDataLabel(row: row, section: section)
            }
          }
          if idle {
            if page.after != nil {
              Button("Load more") { work.send(.next) }
            } else if result.rows.isEmpty && !page.loading && !page.indexing {
              Text("No \(section.title.lowercased()) on this day.")
            }
          }
        }
      }
      if state.loading || work.pending {
        ProgressView(state.continuing ? "Looking for more matches" : "Loading")
      } else if let error = state.error {
        Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
        Button("Try again") { work.send(state.retryAction) }
      } else if state.stopped {
        Button("Resume") { work.send(state.retryAction) }
      }
    }
    .toolbar {
      if state.loading || work.pending {
        Button("Stop", systemImage: "stop.circle") {
          state.stop()
          work.stop()
        }
      } else {
        Button("Refresh", systemImage: "arrow.clockwise") { work.send(.refresh) }
      }
    }
    .onAppear { visible = true }
    .onDisappear { visible = false }
    .task(id: request) {
      guard let request else { return }
      await work.perform(request) { action in
        await state.load(action, request: request, initial: initial, using: library.viewer)
      }
    }
  }
}

private struct MessageDataLabel: View {
  let row: MessageRow
  let section: MessageSection

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(row.title).font(.headline)
      Text(row.time.formatted(date: .abbreviated, time: .standard))
      Text(frequencyLabel(row.frequency)).foregroundStyle(.secondary)
      if section == .reports {
        Text(row.summary ?? "No report summary")
      } else if let text = row.text {
        Text(text).lineLimit(4)
      }
      ForEach(row.identities.indices, id: \.self) { index in
        let who = row.identities[index]
        Text("\(who.role?.capitalized ?? "Identity"): \(who.display)")
      }
      Text("Text: \(row.textStatus)")
      Text("Payload: \(row.payloadStatus)")
      Text(row.checkStatus)
    }
    .accessibilityElement(children: .combine)
  }
}
