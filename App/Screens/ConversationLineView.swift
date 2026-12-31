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
        summary(call)
          .lineLimit(nil)
          .foregroundStyle(.primary)
      }
      if let playFromHere {
        Button("Play from here", action: playFromHere)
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

  /// A native text label can wrap and scale as one list row.
  private func summary(_ call: Call) -> Text {
    let speaker = Text(call.speaker?.display ?? "Speaker unknown").bold()
    var details: [String] = []
    if let to = call.to { details.append("To \(to.display)") }
    details.append(call.t.formatted(date: .abbreviated, time: .standard))
    details.append(frequencyLabel(call.freqHz))
    details.append(call.seconds.map { "Length: \(seconds($0))" } ?? "Length unknown")
    if let pause = line.pause {
      details.append("Pause before: \(seconds(pause))")
    } else {
      details.append(line.startsConversation ? "Start of conversation" : "Pause before unknown")
    }
    details += line.voiceLabels.map { "Voice label: \($0)" }
    if line.receptions.count > 1 {
      details.append("\(line.receptions.count) receptions folded")
    }
    if !call.encrypted && call.transcript.state == "done" && call.transcript.text != nil {
      details.append("Automatic transcript")
    }
    details.append(call.preview)
    let description = Text(details.joined(separator: "\n"))

    let status = [
      playing ? "Now playing" : nil, selected ? "Selected call" : nil, heard ? "Heard" : nil,
    ]
    .compactMap { $0 }
    if status.isEmpty { return Text("\(speaker)\n\(description)") }
    return Text("\(Text(status.joined(separator: "\n")))\n\(speaker)\n\(description)")
  }

  private func seconds(_ value: Double) -> String {
    "\(value.formatted(.number.precision(.fractionLength(0...2)))) s"
  }
}
