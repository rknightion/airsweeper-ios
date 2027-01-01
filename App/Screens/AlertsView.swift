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
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dynamicTypeSize) private var typeSize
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
    ScrollView {
      // A rule has a small, bounded detail. Keep its lower rows in the layout as text grows
      // instead of letting a lazy List discard them when they move beyond the viewport.
      VStack(alignment: .leading, spacing: 16) {
        if typeSize.isAccessibilitySize, let rule {
          Text(rule.name)
            .font(.title2.bold())
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)  // The native navigation title already speaks the full name.
        }
        ReadStatus(state: state) { work.send(()) }
        if let notice {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
            detailText(Text(notice))
              .accessibilityIdentifier("alert-action-notice")
          }
        }
        if working && !state.loading { ProgressView("Saving alert") }
        if let rule {
          ruleDetails(rule)
        } else if !state.loading, state.error == nil {
          detailText(Text("This alert is no longer available."))
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding()
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .navigationTitle(rule?.name ?? "Alert")
    .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .automatic)
    .onAppear { visible = true }
    .onDisappear { visible = false }
    .task(id: request) {
      await work.perform(request, replayCompleted: true) { _ in await reload() }
    }
  }

  @ViewBuilder private func ruleDetails(_ rule: Alerts.Rule) -> some View {
    card {
      detailRow(detailText(Text(rule.condition)))
      if !rule.enabled { detailRow(Label("Paused", systemImage: "pause.circle")) }
      if let until = rule.snoozedUntil {
        detailRow(detailText(Text("Snoozed until \(until.formatted())")))
      }
    }
    if state.value?.writable == true, rule.enabled {
      actions(for: rule)
    }
    if let unread = rule.unread { examples("Unread", unread) }
    if let seen = rule.seen { examples("Previously seen", seen) }
    if rule.unread == nil && rule.seen == nil {
      card { detailRow(detailText(Text("No matches yet"))) }
    }
    card {
      NavigationLink {
        SearchRows(query: Search(filter: rule.filter), scope: .everything)
          .navigationTitle(rule.name)
      } label: {
        detailRow(
          Label {
            detailText(Text("Explore the underlying search"))
          } icon: {
            Image(systemName: "magnifyingglass")
          })
      }
      .buttonStyle(.plain)
    }
  }

  private func actions(for rule: Alerts.Rule) -> some View {
    detailSection(Text("Alert actions")) {
      if rule.unread != nil {
        actionButton("Mark as seen") { perform { try await $0.markAlertSeen(rule) } }
      }
      if rule.revision != nil {
        if rule.snoozedUntil == nil {
          actionButton("Snooze for 1 hour") {
            perform { try await $0.snoozeAlert(rule, minutes: 60) }
          }
        } else {
          actionButton("End snooze") { perform { try await $0.snoozeAlert(rule, minutes: 0) } }
        }
        actionButton("Turn off alert", role: .destructive) {
          perform { try await $0.turnOffAlert(rule) }
        }
      } else {
        detailRow(
          detailText(Text("Update the viewer to snooze or turn off this alert in the app.")))
      }
    }
  }

  private func actionButton(
    _ title: LocalizedStringKey, role: ButtonRole? = nil, action: @escaping () -> Void
  ) -> some View {
    let fill =
      if role == .destructive {
        colorScheme == .dark
          ? Color(red: 1, green: 0.52, blue: 0.55) : Color(red: 0.65, green: 0.12, blue: 0.16)
      } else {
        Color(uiColor: .label)
      }
    return Button(role: role, action: action) {
      detailRow(detailText(Text(title).bold()))
        .foregroundStyle(Color(uiColor: .systemBackground))
        .background(fill, in: RoundedRectangle(cornerRadius: 12))
    }
    .buttonStyle(.plain)
    .opacity(canWrite ? 1 : 0.65)
    .disabled(!canWrite)
    .padding(.horizontal, 12)
    .padding(.vertical, 4)
  }

  private func detailSection<Content: View>(
    _ heading: Text, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      heading
        .font(.subheadline.weight(.semibold))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, 16)
      card(content)
    }
  }

  private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 0, content: content)
      .background(
        Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
  }

  private func detailRow<Content: View>(_ content: Content) -> some View {
    content
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .frame(minHeight: 44)
      .contentShape(Rectangle())
  }

  private func detailText(_ text: Text) -> some View {
    text.font(.body).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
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
    detailSection(Text("\(title) (\(summary.count))")) {
      if summary.count > summary.items.count {
        detailRow(detailText(Text("Showing \(summary.items.count) examples")))
      }
      ForEach(summary.items) { item in
        NavigationLink {
          ItemView(id: item.id)
        } label: {
          detailRow(
            VStack(alignment: .leading, spacing: 4) {
              Text(item.first.isEmpty ? item.type ?? item.kind : item.first.joined(separator: ", "))
                .font(.headline)
              Text(item.t.formatted(date: .abbreviated, time: .standard))
              Text(frequencyLabel(item.freqHz)).foregroundStyle(.primary)
            }.fixedSize(horizontal: false, vertical: true)
              .accessibilityElement(children: .combine))
        }
        .buttonStyle(.plain)
      }
    }
  }
}
