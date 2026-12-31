import AirsweeperKit
import SwiftUI

extension View {
  /// Inset each tab's content, not the TabView (which would lift the tab bar itself).
  func withMiniPlayer() -> some View {
    safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayer() }
  }
}

private struct MiniPlayer: View {
  @Environment(CallPlayer.self) private var player
  @State private var expanded = false

  var body: some View {
    // Keep the presenter alive, but remove the second set of controls while the sheet is up.
    VStack(spacing: 0) {
      if !expanded && (player.hasItem || player.preparing) { controls }
    }
    .sheet(isPresented: $expanded) {
      #if DEBUG
        // A sheet starts a new presentation and can drop the host's fixture text size.
        if ViewerFixture.selected == .largest {
          FullPlayer().dynamicTypeSize(.accessibility5)
        } else {
          FullPlayer()
        }
      #else
        FullPlayer()
      #endif
    }
    .onChange(of: player.hasItem || player.preparing) {
      if !player.hasItem && !player.preparing { expanded = false }
    }
  }

  private var controls: some View {
    HStack(spacing: 4) {
      Button {
        expanded = true
      } label: {
        ViewThatFits(in: .horizontal) {
          Label(status, systemImage: "chevron.up").fixedSize()
          Image(systemName: "chevron.up")
        }
        .frame(minWidth: 44, minHeight: 44)
      }
      .accessibilityLabel("Open player")
      .accessibilityValue(status)
      Spacer(minLength: 0)
      PlayPause()
      if player.canAdvance {
        TransportButton("Next call", "forward.end.fill") { player.advance() }
          .accessibilityIdentifier("player.mini.next")
      }
      TransportButton("Stop", "stop.fill") { player.stop() }
        .accessibilityIdentifier("player.mini.stop")
    }
    .padding(.horizontal)
    .padding(.vertical, 4)
    .background(.bar)
  }

  private var status: String {
    if player.preparing || player.waiting { return "Buffering" }
    return player.total > 1 ? "Call \(player.index + 1) of \(player.total)" : "Call"
  }
}

private struct TransportButton: View {
  let label: String
  let symbol: String
  let action: () -> Void

  init(_ label: String, _ symbol: String, action: @escaping () -> Void) {
    self.label = label
    self.symbol = symbol
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.title2)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(minWidth: 44, minHeight: 44)
    }
    .accessibilityLabel(Text(label))
  }
}

private struct PlayPause: View {
  @Environment(CallPlayer.self) private var player

  var body: some View {
    TransportButton(player.paused ? "Play" : "Pause", player.paused ? "play.fill" : "pause.fill") {
      player.toggle()
    }
    .disabled(player.preparing)
  }
}

private struct FullPlayer: View {
  @Environment(CallPlayer.self) private var player
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var preview: Double?

  var body: some View {
    VStack(spacing: 12) {
      header
      if player.preparing {
        ProgressView("Buffering")
      } else {
        timeline
        HStack(spacing: 6) {
          TransportButton("Previous call", "backward.end.fill") { player.previous() }
            .disabled(player.index == 0)
          TransportButton("Back 10 seconds", "gobackward.10") { player.seek(player.elapsed - 10) }
            .disabled(player.duration == 0)
          PlayPause()
          TransportButton("Forward 10 seconds", "goforward.10") {
            player.seek(player.elapsed + 10)
          }
          .disabled(player.duration == 0)
          TransportButton("Next call", "forward.end.fill") { player.advance() }
            .disabled(!player.canAdvance)
            .accessibilityIdentifier("player.full.next")
        }
        options
        if player.canSkipChannel {
          Button {
            player.skipChannel()
          } label: {
            Label("Skip this channel for 15 minutes", systemImage: "speaker.slash")
              .foregroundStyle(.primary)
              .frame(minHeight: 44)
              .contentShape(Rectangle())
          }
          .accessibilityIdentifier("skip-channel")
        }
        Divider()
        TranscriptPlayer()
      }
    }
    .padding(.horizontal)
    .padding(.top, 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Color(uiColor: .systemBackground))
    .onChange(of: player.index) { preview = nil }
  }

  // The navigation bar's glass buttons do not scale with accessibility text sizes.
  private var header: some View {
    VStack(spacing: 8) {
      if typeSize.isAccessibilitySize { title }
      HStack {
        headerButton("Stop") { player.stop() }
          .accessibilityIdentifier("player.full.stop")
        Spacer(minLength: 4)
        if !typeSize.isAccessibilitySize {
          title
          Spacer(minLength: 4)
        }
        headerButton("Done") { dismiss() }
          .accessibilityIdentifier("player.full.done")
      }
    }
  }

  private var title: some View {
    Text("Radio call").font(.headline).accessibilityAddTraits(.isHeader)
  }

  private func headerButton(_ label: LocalizedStringKey, action: @escaping () -> Void) -> some View
  {
    Button(action: action) {
      Text(label)
        .font(.body.weight(.semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minWidth: 44, minHeight: 44)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 12))
    }
    .buttonStyle(.plain)
  }

  private var timeline: some View {
    VStack {
      Slider(
        value: Binding(get: { preview ?? player.elapsed }, set: { preview = $0 }),
        in: 0...max(player.duration, 0.001),
        onEditingChanged: { editing in
          if !editing, let preview {
            player.seek(preview)
            self.preview = nil
          }
        }
      )
      .disabled(player.duration == 0)
      .accessibilityLabel("Position")
      .accessibilityValue(time(preview ?? player.elapsed))
      .accessibilityAdjustableAction { direction in
        player.seek(player.elapsed + (direction == .increment ? 10 : -10))
      }
      HStack {
        Text(time(preview ?? player.elapsed))
          .accessibilityIdentifier("player.elapsed")
        Spacer()
        Text("−" + time(player.duration - (preview ?? player.elapsed)))
          .accessibilityIdentifier("player.remaining")
      }
      .monospacedDigit()
      .font(.caption)
    }
  }

  private func time(_ seconds: Double) -> String {
    Duration.seconds(max(0, seconds)).formatted(.time(pattern: .minuteSecond))
  }

  private var options: some View {
    let layout =
      typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout())
    return layout {
      Picker("Speed", selection: Binding(get: { player.speed }, set: { player.speed = $0 })) {
        ForEach([Float(0.75), 1, 1.25, 1.5, 1.75, 2], id: \.self) { speed in
          Text("\(speed.formatted())×").tag(speed)
        }
      }
      if !typeSize.isAccessibilitySize { Spacer() }
      Picker("Audio", selection: Binding(get: { player.copy }, set: { player.select($0) })) {
        Text("Original").tag(AudioCopy.original).disabled(
          player.audioState?.original.available != true)
        Text("Cleaned").tag(AudioCopy.cleaned).disabled(
          player.audioState?.cleaned.available != true)
      }
    }
    .pickerStyle(.menu)
  }
}

private struct TranscriptPlayer: View {
  @Environment(CallPlayer.self) private var player

  var body: some View {
    let transcript = player.transcript
    let active = transcript?.activeSegment(at: player.elapsed)
    ScrollViewReader { proxy in
      ScrollView {
        if let parts = transcript?.segments, !parts.isEmpty {
          LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(parts.indices, id: \.self) { index in
              Button {
                player.seek(parts[index].start)
                if player.paused { player.toggle() }
              } label: {
                HStack {
                  if index == active { Image(systemName: "waveform").accessibilityHidden(true) }
                  Text(parts[index].text).multilineTextAlignment(.leading)
                }
                .padding(8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(
                  index == active ? Color.accentColor.opacity(0.15) : .clear,
                  in: .rect(cornerRadius: 8))
              }
              .buttonStyle(.plain)
              .disabled(player.duration == 0)
              .accessibilityAddTraits(index == active ? .isSelected : [])
              .id(index)
            }
          }
        } else {
          Text(transcript?.text ?? "Transcript unavailable")
        }
      }
      .onChange(of: active, initial: true) {
        if let active { proxy.scrollTo(active, anchor: .center) }
      }
    }
  }
}
