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
          Text("Opening an example does not mark the alert as seen.")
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
    .navigationDestination(for: UUID.self) { id in
      AlertRuleView(id: id, state: state, work: work, reload: reload)
    }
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
      await work.perform(request, replayCompleted: true) { _ in await reload() }
    }
  }

  private func reload() async {
    await state.load { try await library.viewer.alerts() }
    if let inbox = state.value, state.error == nil, !state.loading, !Task.isCancelled {
      unread = inbox.unreadCount
    }
  }

  @ViewBuilder private func rules(_ title: String, _ rows: [Alerts.Rule]) -> some View {
    if !rows.isEmpty {
      Section(title) {
        ForEach(rows) { rule in
          NavigationLink(value: rule.id) {
            VStack(alignment: .leading, spacing: 4) {
              Text(rule.name).font(.headline)
              Text(rule.condition)
              if !rule.enabled { Text("Paused") }
              if let unread = rule.unread { Text("\(unread.count) unread matches") }
            }.accessibilityElement(children: .combine)
          }
          .accessibilityIdentifier("alert-rule")
        }
      }
    }
  }
}

private struct AlertRuleView: View {
  let id: UUID
  let state: ReadState<Alerts>
  let work: ScreenRequest<Void>
  let reload: @MainActor () async -> Void
  @Environment(Library.self) private var library
  @Environment(\.scenePhase) private var phase
  @State private var visible = false
  @State private var working = false
  @State private var notice: String?

  private var active: Bool { visible && phase == .active }
  private var canWrite: Bool {
    active && !working && !work.pending && !state.loading && state.error == nil
  }

  var body: some View {
    let request = active ? work.id : nil
    let rule = state.value?.alerts.first { $0.id == id }
    List {
      ReadStatus(state: state) { work.send(()) }
      if let notice { Label(notice, systemImage: "exclamationmark.triangle") }
      if working && !state.loading { ProgressView("Saving alert") }
      if let rule {
        Text(rule.condition)
        if !rule.enabled { Label("Paused", systemImage: "pause.circle") }
        if let until = rule.snoozedUntil {
          Text("Snoozed until \(until.formatted())")
        }
        if state.value?.writable == true, rule.enabled {
          actions(for: rule)
        }
        if let unread = rule.unread { examples("Unread", unread) }
        if let seen = rule.seen { examples("Previously seen", seen) }
        if rule.unread == nil && rule.seen == nil { Text("No matches yet") }
        NavigationLink("Explore the underlying search") {
          SearchRows(query: Search(filter: rule.filter), scope: .everything)
            .navigationTitle(rule.name)
        }
      } else if !state.loading, state.error == nil {
        Text("This alert is no longer available.")
      }
    }
    .navigationTitle(rule?.name ?? "Alert")
    .onAppear { visible = true }
    .onDisappear { visible = false }
    .task(id: request) {
      await work.perform(request, replayCompleted: true) { _ in await reload() }
    }
  }

  private func actions(for rule: Alerts.Rule) -> some View {
    Section("Alert actions") {
      if rule.unread != nil {
        Button("Mark as seen") { perform { try await $0.markAlertSeen(rule) } }
      }
      if rule.revision != nil {
        if rule.snoozedUntil == nil {
          Button("Snooze for 1 hour") { perform { try await $0.snoozeAlert(rule, minutes: 60) } }
        } else {
          Button("End snooze") { perform { try await $0.snoozeAlert(rule, minutes: 0) } }
        }
        Button("Turn off alert", role: .destructive) { perform { try await $0.turnOffAlert(rule) } }
      } else {
        Text("Update the viewer to snooze or turn off this alert in the app.")
          .foregroundStyle(.secondary)
      }
    }
    .disabled(!canWrite)
  }

  private func perform(_ write: @escaping @MainActor (Viewer) async throws -> Void) {
    guard canWrite else { return }
    working = true
    notice = nil
    let viewer = library.viewer
    Task { @MainActor in
      defer { working = false }
      do {
        try await write(viewer)
      } catch ViewerError.http(409, _) {
        notice = "The alert changed in the viewer. Review the latest rule before trying again."
      } catch ViewerError.writeUnconfirmed {
        notice = "The viewer may have saved the action. Check the latest alert before trying again."
      } catch {
        notice = error.localizedDescription
        return
      }
      // A submitted write may finish after leaving the rule. Let the visible alert screen
      // reconcile the shared inbox and badge, or defer the read until Alerts is visible.
      work.send(())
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
