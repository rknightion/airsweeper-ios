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
  @State private var state = ReadState<MessagesList>()
  @State private var request = UUID()
  @State private var completed: UUID?
  @State private var append = false

  var body: some View {
    List {
      controls()
      if let result = state.value, let page = result.page {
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
          if page.after != nil {
            if state.error == nil && !state.loading { Button("Load more") { fetch(true) } }
          } else if result.rows.isEmpty && !page.loading && !page.indexing {
            Text("No \(section.title.lowercased()) on this day.")
          }
        }
      }
      ReadStatus(state: state) {
        if case .http(_, let problem?) = state.error, problem.needsFreshPage {
          fetch(false)
        } else {
          fetch(append)
        }
      }
    }
    .toolbar {
      Button("Refresh", systemImage: "arrow.clockwise") { fetch(false) }
    }
    .task(id: request) {
      guard request != completed else { return }
      let start = append ? state.value ?? initial : initial
      await state.load { try await start.next(using: library.viewer) }
      if !Task.isCancelled { completed = request }
    }
  }

  private func fetch(_ more: Bool) {
    append = more
    request = UUID()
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
