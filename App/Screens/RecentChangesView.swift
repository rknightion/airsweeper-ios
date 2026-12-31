import AirsweeperKit
import SwiftUI

struct RecentChangesView: View {
  let writable: Bool
  let onUndo: () -> Void
  @Environment(Library.self) private var library
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var entries: [RecentEdits.Entry] = []
  @State private var next: UUID?
  @State private var state = ReadState<RecentEdits>()
  @State private var request = UUID()
  @State private var append = false
  @State private var selected: RecentEdits.Entry?

  var body: some View {
    List {
      if writable { Text("Undo leaves later changes alone.") }
      ReadStatus(state: state) { request = UUID() }
      if state.value != nil && entries.isEmpty { Text("No recent changes") }
      ForEach(entries) { entry in
        Button {
          selected = entry
        } label: {
          VStack(alignment: .leading, spacing: 4) {
            Text(entry.heading).font(.headline)
            if let name = entry.tag { Text(name) }
            Text(entry.change.at, style: .date).font(.subheadline)
            Text(entry.change.summary).font(.subheadline)
          }
          .foregroundStyle(Color.primary)
          .accessibilityElement(children: .combine)
        }
        .accessibilityIdentifier("viewer-change-row")
      }
      if next != nil && !state.loading && state.error == nil {
        Button("Show older changes") { load(append: true) }
      }
    }
    .modifier(EditControlTint())
    .navigationTitle("Recent changes")
    .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .automatic)
    .toolbar { Button("Refresh", systemImage: "arrow.clockwise") { load(append: false) } }
    .sheet(item: $selected) { entry in
      EditSheet(parentTypeSize: typeSize) {
        ChangeDetailsView(entry: entry, writable: writable) {
          onUndo()
          load(append: false)
        }
      }
    }
    .task(id: request) {
      let continuing = append
      let cursor = continuing ? next : nil
      await state.load { try await library.viewer.recentEdits(after: cursor) }
      guard !Task.isCancelled, state.error == nil, let page = state.value else { return }
      if continuing {
        let have = Set(entries.map(\.id))
        entries += page.changes.filter { !have.contains($0.id) }
      } else {
        entries = page.changes
      }
      next = page.after
    }
  }

  private func load(append: Bool) {
    self.append = append
    request = UUID()
  }
}

struct ChangeDetailsView: View {
  let entry: RecentEdits.Entry
  let writable: Bool
  let onUndo: () -> Void
  @Environment(Library.self) private var library
  @Environment(\.dismiss) private var dismiss
  @State private var submission = EditSubmission()
  @State private var detail = ReadState<Change>()
  @State private var job = ReadState<Job>()
  @State private var request = UUID()
  @State private var queued: UUID?
  @State private var checkingUndo = false
  @State private var confirmUndo = false
  @State private var confirmClose = false

  private var jobID: UUID? { queued ?? detail.value?.job }
  private var jobRunning: Bool {
    guard let id = jobID else { return false }
    guard job.error == nil, let value = job.value, value.id == id else { return true }
    return !["done", "failed", "cancelled"].contains(value.state)
  }

  private var canUndo: Bool {
    writable && entry.canUndo && (detail.value?.counts.done ?? 0) > 0 && !jobRunning
      && !detail.loading && detail.error == nil && !submission.uncertain && !checkingUndo
  }

  var body: some View {
    List {
      EditSheetClose(disabled: submission.busy) {
        if submission.uncertain { confirmClose = true } else { dismiss() }
      }
      WriteStatus(submission: submission) {
        submission.retry(then: refreshAfterUndo)
      }
      ReadStatus(state: detail, retry: refresh)
      if let change = detail.value {
        Section {
          Text(change.summary)
          if change.counts.held > 0 { Text("Left alone: \(change.counts.held)") }
          if change.counts.failed > 0 { Text("Failed: \(change.counts.failed)") }
        }
        if canUndo {
          Button("Undo change") { confirmUndo = true }
            .disabled(submission.busy)
        }
        if let outcomes = change.changes, !outcomes.isEmpty {
          Section("Results") {
            ForEach(outcomes.indices, id: \.self) { index in
              let row = outcomes[index]
              VStack(alignment: .leading, spacing: 8) {
                Text(row.problem ?? row.result.capitalized)
                EditVersion(label: "Before", value: row.before)
                EditVersion(label: "After", value: row.after)
              }
            }
            if change.counts.total - change.counts.failed > outcomes.count {
              Text("Showing the first \(outcomes.count) results.").font(.subheadline)
            }
          }
        }
      }
      if jobID != nil {
        Section("Viewer job") {
          ReadStatus(state: job, retry: refresh)
          if let state = job.value, state.id == jobID {
            Text(state.error ?? state.state.capitalized)
            if let total = state.total { Text("Checked \(state.progress) of \(total)") }
          }
          if jobRunning && job.error == nil { Button("Check progress", action: refresh) }
        }
      }
    }
    .navigationTitle(entry.heading)
    .navigationBarTitleDisplayMode(.inline)
    .interactiveDismissDisabled(submission.busy || submission.uncertain)
    .confirmationDialog("Undo this change?", isPresented: $confirmUndo, titleVisibility: .visible) {
      Button("Undo this change", role: .destructive) {
        guard canUndo else { return }
        submission.start(.undo(entry.id), using: library.viewer, then: refreshAfterUndo)
      }
    } message: {
      Text("Later changes will be left alone.")
    }
    .alert("Close without a confirmed undo?", isPresented: $confirmClose) {
      Button("Close", role: .destructive) { dismiss() }
      Button("Stay here", role: .cancel) {}
    } message: {
      Text(
        "Check Recent changes before making a new request. This retry will no longer be available.")
    }
    .task(id: request) { await readChangeAndJob() }
  }

  private func refresh() { request = UUID() }

  private func refreshAfterUndo() {
    guard case .confirmed(let result) = submission.result else { return }
    if case .queued(_, let id) = result { queued = id }
    checkingUndo = true
    refresh()
    onUndo()
  }

  private func readChangeAndJob() async {
    let viewer = library.viewer
    await detail.load { try await viewer.change(entry.id) }
    guard !Task.isCancelled else { return }
    checkingUndo = false
    guard let id = jobID else { return }
    for _ in 0..<30 {
      await job.load { try await viewer.job(id) }
      guard !Task.isCancelled, job.error == nil else { return }
      if !jobRunning {
        await detail.load { try await viewer.change(entry.id) }
        if queued != nil && !Task.isCancelled { onUndo() }
        return
      }
      do { try await Task.sleep(for: .seconds(2)) } catch { return }
    }
  }
}

extension RecentEdits.Entry {
  fileprivate var heading: String {
    switch kind {
    case "note": "Note"
    case "tag": "Tag"
    case "favourite": "Viewer star"
    case "name": "Name"
    case "correction": "Correction"
    default: "Viewer change"
    }
  }
}
