import AirsweeperKit
import SwiftUI

struct ConversationLineView: View {
  let line: ConversationLine
  let selected: Bool
  let playing: Bool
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
          if selected { Label("Selected call", systemImage: "scope") }
          Text(call.speaker?.display ?? "Speaker unknown").font(.headline)
          if let to = call.to { Text("To \(to.display)") }
          Text(call.t.formatted(date: .abbreviated, time: .standard))
          Text(frequencyLabel(call.freqHz)).foregroundStyle(.primary)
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
            Text("Automatic transcript").font(.footnote).foregroundStyle(.primary)
          }
          Text(call.preview)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
      }
      if let playFromHere {
        Button(action: playFromHere) {
          ConversationPlayLabel(title: "Play from here")
        }
        .accessibilityHint(
          "Starts at or after \(call.t.formatted(date: .omitted, time: .standard))")
      }
      if line.playableID == nil && !call.encrypted {
        Text("Audio \(call.audio.replacingOccurrences(of: "_", with: " "))")
          .foregroundStyle(.primary)
          .fixedSize(horizontal: false, vertical: true)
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

struct ConversationPlayLabel: View {
  let title: LocalizedStringKey

  var body: some View {
    Label {
      Text(title)
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "play.fill")
    }
    .font(.body)
  }
}
