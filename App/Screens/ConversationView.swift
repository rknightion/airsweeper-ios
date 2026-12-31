import AirsweeperKit
import SwiftUI

struct ConversationView: View {
  let id: ItemRef
  var query = Search()
  @Environment(Library.self) private var library
  @Environment(CallPlayer.self) private var player
  @Environment(\.colorScheme) private var colorScheme
  @State private var state = ReadState<ConversationWindow>()
  @State private var side = Side.around
  @State private var request = UUID()
  @State private var completed: UUID?
  @State private var pending: PlayRequest?
  @State private var playError: String?

  private struct PlayRequest: Equatable {
    let id = UUID()
    let from: ItemRef?
  }

  var body: some View {
    List {
      ReadStatus(state: state) { fetch(state.error == .conversationChanged ? .around : side) }
      if let window = state.value {
        let lines = window.lines
        let lastPlayable = lines.lastIndex { $0.playableID != nil }
        if lines.isEmpty {
          ContentUnavailableView("No calls in this conversation", systemImage: "waveform")
        } else {
          Section {
            DownloadLink(title: "Download conversation", request: .conversation(window))
            if lastPlayable != nil || window.earlier > 0 || window.later > 0 {
              Button("Play conversation") { play(window, from: nil) }
                .disabled(pending != nil)
            } else {
              Text("No stored sound in these calls.")
            }
            if pending != nil { ProgressView("Loading calls for playback") }
            if let playError { Label(playError, systemImage: "exclamationmark.triangle") }
            if let group = window.grouping {
              DisclosureGroup("How these calls were grouped") {
                Text(group.reason)
                if group.uncertain { Text("The viewer is unsure of this grouping.") }
                if let limit = group.limitSeconds { Text("Maximum gap \(limit.formatted()) s") }
              }
            }
          }
          if window.earlier > 0 {
            Button("Load earlier calls (\(window.earlier) remaining)") { fetch(.before) }
              .disabled(state.loading)
          }
          ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
            ConversationLineView(
              line: line, selected: window.focus.map(line.contains) == true,
              playing: player.current.map(line.contains) == true,
              heard: line.receptions.contains { library.listening.heard.contains($0.id) },
              playFromHere: window.later > 0 || lastPlayable.map { index <= $0 } == true
                ? { play(window, from: line.reception.id) } : nil
            )
          }
          if window.later > 0 {
            Button("Load later calls (\(window.later) remaining)") { fetch(.after) }
              .disabled(state.loading)
          }
        }
      }
    }
    .tint(
      colorScheme == .dark
        ? Color(red: 0.45, green: 0.75, blue: 1) : Color(red: 0, green: 0.32, blue: 0.75)
    )
    .navigationTitle("Conversation")
    .conversationDetailChrome()
    .onDisappear { pending = nil }
    .toolbar {
      WebViewerButton(
        link: library.viewer.server.webConversation(state.value?.focus ?? id, query: query)
      )
      .labelStyle(.iconOnly)
      Button("Refresh", systemImage: "arrow.clockwise") { fetch(.around) }
    }
    .task(id: request) {
      let requested = request
      guard completed != requested else { return }
      let initial = state.value ?? ConversationWindow(id, query: query)
      await state.load { try await initial.load(side, using: library.viewer) }
      guard !Task.isCancelled, request == requested else { return }
      completed = requested
    }
    .task(id: pending) {
      guard let pending, var window = state.value else { return }
      defer { if self.pending == pending { self.pending = nil } }
      do {
        if pending.from == nil {
          while window.earlier > 0 {
            window = try await window.load(.before, using: library.viewer)
          }
        }
        while true {
          try Task.checkCancellation()
          guard self.pending == pending else { return }
          if let plan = window.playback(from: pending.from, using: library.viewer) {
            player.start(plan, using: library.viewer, history: library.listening)
            return
          }
          guard window.later > 0 else {
            playError = "No stored sound from here."
            return
          }
          window = try await window.load(.after, using: library.viewer)
        }
      } catch is CancellationError {
      } catch {
        guard !Task.isCancelled, self.pending == pending else { return }
        playError = error.localizedDescription
      }
    }
  }

  private func fetch(_ next: Side) {
    pending = nil
    playError = nil
    side = next
    request = UUID()
  }

  private func play(_ window: ConversationWindow, from call: ItemRef?) {
    pending = nil
    playError = nil
    if call != nil || window.earlier == 0,
      let plan = window.playback(from: call, using: library.viewer)
    {
      player.start(plan, using: library.viewer, history: library.listening)
    } else {
      pending = PlayRequest(from: call)
    }
  }
}

extension View {
  func conversationDetailChrome() -> some View {
    // Pushed detail uses Back. The floating tab bar can otherwise cover list text.
    toolbar(.hidden, for: .tabBar)
      .toolbarBackground(Color(uiColor: .systemBackground), for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
      .navigationBarTitleDisplayMode(.inline)
  }
}
