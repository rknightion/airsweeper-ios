import AirsweeperKit
import SwiftUI

struct AlertsView: View {
  @Binding var unread: Int
  @Environment(Library.self) private var library
  @Environment(\.scenePhase) private var phase
  @State private var state = ReadState<Alerts>()
  @State private var work = ScreenRequest(())
  @State private var visible = false

  private var active: Bool { visible && phase == .active }

  var body: some View {
    let request = active ? work.id : nil
    List {
      ReadStatus(state: state) { work.send(()) }
      if let inbox = state.value {
        if inbox.loading { Text("The viewer is still updating alerts.") }
        if inbox.alerts.isEmpty {
          ContentUnavailableView(
            "No alerts", systemImage: "bell",
            description: Text("Set up alerts in the viewer."))
        } else {
          Text("Opening an example here leaves the alert unread. Manage alerts in the viewer.")
            .foregroundStyle(.secondary)
          rules("Unread", inbox.alerts.filter { $0.enabled && $0.unread != nil })
          rules("Other alerts", inbox.alerts.filter { !$0.enabled || $0.unread == nil })
        }
        if let updated = inbox.refreshed {
          Text("Updated \(updated.formatted())").font(.footnote).foregroundStyle(.secondary)
        }
      }
    }
    .navigationTitle("Alerts")
    .toolbar { Button("Refresh", systemImage: "arrow.clockwise") { work.send(()) } }
    .onAppear { visible = true }
    .onDisappear {
      visible = false
      work.releasePull()
    }
    .onChange(of: phase) { if phase != .active { work.releasePull() } }
    .refreshable { @MainActor in if active { await work.refresh(()) } }
    .task(id: request) {
      // Rejoin the inbox to the live badge after being hidden or inactive. The same task
      // handles first load and explicit refreshes, so activation doesn't queue a second read.
      await work.perform(request, replayCompleted: true) { _ in
        await state.load { try await library.viewer.alerts() }
        if let inbox = state.value, state.error == nil, !Task.isCancelled {
          unread = inbox.alerts.filter { $0.enabled && $0.unread != nil }.count
        }
      }
    }
  }

  @ViewBuilder private func rules(_ title: String, _ rows: [Alerts.Rule]) -> some View {
    if !rows.isEmpty {
      Section(title) {
        ForEach(rows) { rule in
          NavigationLink {
            List {
              Text(rule.condition)
              if !rule.enabled { Label("Paused", systemImage: "pause.circle") }
              if let unread = rule.unread { examples("Unread", unread) }
              if let seen = rule.seen { examples("Previously seen", seen) }
              if rule.unread == nil && rule.seen == nil { Text("No matches yet") }
              NavigationLink("Explore the underlying search") {
                SearchRows(query: Search(filter: rule.filter), scope: .everything)
                  .navigationTitle(rule.name)
              }
            }.navigationTitle(rule.name)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text(rule.name).font(.headline)
              Text(rule.condition)
              if !rule.enabled { Text("Paused") }
              if let unread = rule.unread { Text("\(unread.count) unread matches") }
            }.accessibilityElement(children: .combine)
          }
        }
      }
    }
  }

  private func examples(_ title: String, _ summary: Alerts.Summary) -> some View {
    Section("\(title) (\(summary.count))") {
      if summary.count > summary.items.count {
        Text("Showing \(summary.items.count) examples")
      }
      ForEach(summary.items) { item in
        NavigationLink {
          ItemView(id: item.id)
        } label: {
          VStack(alignment: .leading, spacing: 4) {
            Text(item.first.isEmpty ? item.type ?? item.kind : item.first.joined(separator: ", "))
              .font(.headline)
            Text(item.t.formatted(date: .abbreviated, time: .standard))
            Text(frequencyLabel(item.freqHz)).foregroundStyle(.secondary)
          }.accessibilityElement(children: .combine)
        }
      }
    }
  }
}
