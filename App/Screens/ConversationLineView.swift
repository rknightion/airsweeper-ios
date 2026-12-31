import AirsweeperKit
import SwiftUI

struct ConversationLineView: View {
  let line: ConversationLine
  let selected: Bool
  let playing: Bool
  let heard: Bool
  let playFromHere: (() -> Void)?

  var body: some View {
    let reception = line.reception
    let call = reception.call
    Section {
      NavigationLink {
        ItemView(id: call.id)
      } label: {
        VStack(alignment: .leading, spacing: 5) {
          if playing { Label("Now playing", systemImage: "waveform") }
          if heard {
            Label("Heard", systemImage: "ear.badge.checkmark")
              .font(.caption).foregroundStyle(.secondary)
          }
          if selected { Label("Selected call", systemImage: "scope") }
          Text(call.speaker?.display ?? "Speaker unknown").font(.headline)
          if let to = call.to { Text("To \(to.display)") }
          Text(call.t.formatted(date: .abbreviated, time: .standard))
          Text(frequencyLabel(call.freqHz)).foregroundStyle(.secondary)
          if let duration = call.seconds {
            Text("Length: \(seconds(duration))")
          } else {
            Text("Length unknown")
          }
          if let pause = line.pause {
            Text("Pause before: \(seconds(pause))")
          } else if line.startsConversation {
            Text("Start of conversation")
          } else {
            Text("Pause before unknown")
          }
          ForEach(line.voiceLabels, id: \.self) { Text("Voice label: \($0)") }
          if line.receptions.count > 1 {
            Text("\(line.receptions.count) receptions folded")
          }
          if !call.encrypted && call.transcript.state == "done" && call.transcript.text != nil {
            Text("Automatic transcript").font(.footnote).foregroundStyle(.secondary)
          }
          Text(call.preview)
        }
        .accessibilityElement(children: .combine)
      }
      if let playFromHere {
        Button("Play from here", systemImage: "play.fill", action: playFromHere)
          .accessibilityHint(
            "Starts at or after \(call.t.formatted(date: .omitted, time: .standard))")
      }
      if line.playableID == nil && !call.encrypted {
        Text("Audio \(call.audio.replacingOccurrences(of: "_", with: " "))")
          .foregroundStyle(.secondary)
      }
      if !call.encrypted {
        NavigationLink("Transcripts") { ConversationTranscriptsView(reception: reception) }
      }
    }
  }

  private func seconds(_ value: Double) -> String {
    "\(value.formatted(.number.precision(.fractionLength(0...2)))) s"
  }
}
