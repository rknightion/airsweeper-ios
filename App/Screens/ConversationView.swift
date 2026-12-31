import AirsweeperKit
import SwiftUI

struct ConversationView: View {
  let id: ItemRef
  var query = Search()
  @Environment(Library.self) private var library
  @Environment(CallPlayer.self) private var player
  @State private var state = ReadState<CallList>()
  @State private var side = Side.around
  @State private var request = UUID()
  @State private var completed: UUID?
  @State private var playAll = false

  var body: some View {
    List {
      ReadStatus(state: state) {
        if state.error == .conversationChanged {
          fetch(.around)
        } else {
          fetch(side, play: playAll)
        }
      }
      if let list = state.value {
        if list.calls.isEmpty {
          ContentUnavailableView("No calls in this conversation", systemImage: "waveform")
        } else {
          Section {
            if !list.queue.isEmpty || list.earlier > 0 || list.later > 0 {
              Button("Play conversation", systemImage: "play.fill") {
                player.stop()
                fetch(.around, play: true)
              }.disabled(state.loading)
            } else {
              Text("No stored sound in these calls.")
            }
            if let group = list.grouping {
              DisclosureGroup("How these calls were grouped") {
                Text(group.reason)
                if group.uncertain { Text("The viewer is unsure of this grouping.") }
                if let limit = group.limitSeconds { Text("Maximum gap \(limit.formatted()) s") }
              }
            }
          } footer: {
            Text(
              "Plays the whole conversation in order, skipping encrypted calls, duplicates and calls without sound."
            )
          }
          if list.earlier > 0 {
            Button("Load earlier calls (\(list.earlier) remaining)") { fetch(.before) }
              .disabled(state.loading)
          }
          ForEach(list.calls) { call in
            Section {
              NavigationLink {
                ItemView(id: call.id)
              } label: {
                VStack(alignment: .leading, spacing: 5) {
                  if call.id == player.current { Label("Now playing", systemImage: "waveform") }
                  if call.id == list.focus { Label("Selected call", systemImage: "scope") }
                  Text(call.speaker?.display ?? call.title).font(.headline)
                  if let to = call.to { Text("To \(to.display)") }
                  Text(call.t.formatted(date: .abbreviated, time: .standard))
                  Text(frequencyLabel(call.freqHz)).foregroundStyle(.secondary)
                  if call.copyOf != nil { Text("Duplicate reception") }
                  Text(call.preview)
                }.accessibilityElement(children: .combine)
              }
              if call.playable {
                PlayButton(id: call.id)
                  .disabled(state.loading && playAll)
                  .accessibilityHint("Call at \(call.t.formatted(date: .omitted, time: .standard))")
              } else if !call.encrypted {
                Text("Audio \(call.audio.replacingOccurrences(of: "_", with: " "))")
                  .foregroundStyle(.secondary)
              }
            }
          }
          if list.later > 0 {
            Button("Load later calls (\(list.later) remaining)") { fetch(.after) }
              .disabled(state.loading)
          }
        }
      }
    }
    .navigationTitle("Conversation")
    .onDisappear {
      if playAll && completed != request { completed = request }
    }
    .toolbar {
      Button("Refresh", systemImage: "arrow.clockwise") { fetch(.around) }
    }
    .task(id: request) {
      guard completed != request else { return }
      let initial = state.value ?? CallList(id, query: query)
      await state.load {
        if playAll { return try await initial.complete(using: library.viewer) }
        return try await initial.load(side, using: library.viewer)
      }
      guard !Task.isCancelled else { return }
      completed = request
      if playAll, state.error == nil, let list = state.value, !list.queue.isEmpty {
        player.start(Playback(list.queue), using: library.viewer)
      }
    }
  }

  private func fetch(_ next: Side, play: Bool = false) {
    playAll = play
    side = next
    request = UUID()
  }
}

struct PlayButton: View {
  let id: ItemRef
  var copy = AudioCopy.original
  @Environment(Library.self) private var library
  @Environment(CallPlayer.self) private var player

  var body: some View {
    Button(copy == .original ? "Play call" : "Play cleaned audio", systemImage: "play.fill") {
      player.start(Playback([id], copy: copy), using: library.viewer)
    }
  }
}
