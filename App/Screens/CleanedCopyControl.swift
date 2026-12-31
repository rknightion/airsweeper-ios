import AirsweeperKit
import SwiftUI

struct CleanedCopyControl: View {
  private enum Work: Hashable { case make, check }

  let id: ItemRef
  let state: AudioState
  @Environment(Library.self) private var library
  @State private var refreshed: AudioState?
  @State private var work: Work?
  @State private var notice: String?
  @State private var needsCheck = false
  @State private var unsupported = false

  var body: some View {
    let audio = refreshed ?? state
    let action = work
    VStack(alignment: .leading, spacing: 8) {
      if audio.cleaned.available {
        PlayButton(id: id, copy: .cleaned)
      } else if let action {
        ProgressView(action == .make ? "Making cleaned audio" : "Checking audio")
      } else if needsCheck {
        Button("Check cleaned copy", systemImage: "arrow.clockwise") { work = .check }
      } else if !unsupported && audio.original.available && audio.cleaned.state == "not_made" {
        Button("Make cleaned copy", systemImage: "waveform.badge.plus") { work = .make }
          .accessibilityIdentifier("make-cleaned-copy")
      }
      if let notice { Text(notice).foregroundStyle(.secondary) }
    }
    .task(id: action) { await perform(action) }
    .onDisappear {
      if work == .make { needsCheck = true }
      work = nil
    }
    .onChange(of: state.cleaned.state) { refreshed = nil }
  }

  private func perform(_ action: Work?) async {
    guard let action, work == action, !Task.isCancelled else { return }
    defer { if !Task.isCancelled { work = nil } }
    notice = nil
    do {
      let viewer = library.viewer
      let result =
        if action == .make {
          try await viewer.makeCleanedCopy(id)
        } else {
          try await viewer.audioState(id)
        }
      try Task.checkCancellation()
      refreshed = result
      needsCheck = false
      if action == .check && result.cleaned.state == "not_made" {
        notice = "The copy is not ready. The viewer may still be making it."
      }
    } catch {
      guard !Task.isCancelled else { return }
      if action == .make, case .http(let status, let problem)? = error as? ViewerError,
        status == 405 || (status == 404 && (problem == nil || problem?.code == "not_found"))
      {
        unsupported = true
        notice = "This viewer does not support making cleaned copies from the app."
      } else {
        needsCheck = true
        notice = "The cleaned copy could not be confirmed. Check its status before trying again."
      }
    }
  }
}
