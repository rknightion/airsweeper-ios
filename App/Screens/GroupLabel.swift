import AirsweeperKit
import SwiftUI

struct GroupLabel: View {
  let group: ConversationCard

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(group.to?.display ?? group.title).font(.headline)
      Text(group.start.formatted(date: .abbreviated, time: .standard))
      if let matching = group.matchingSeconds {
        Text("Matching audio: \(lengthLabel(matching))")
        Text(
          "Elapsed: \(lengthLabel(group.seconds)) · \(group.calls) calls · \(group.matching) matching"
        )
      } else {
        Text("\(lengthLabel(group.seconds)) · \(group.calls) calls · \(group.matching) matching")
      }
      Text(frequencyLabel(group.freqHz))
        .foregroundStyle(.secondary)
      if group.encrypted {
        Label("Encrypted", systemImage: "lock")
      } else {
        if !group.speakers.isEmpty {
          Text(group.speakers.map(\.display).joined(separator: ", "))
        }
        if group.moreSpeakers > 0 { Text("\(group.moreSpeakers) more speakers") }
        if let count = group.transcribed { Text("\(count) with speech") }
        if group.someEncrypted { Label("Some calls encrypted", systemImage: "lock") }
        if let preview = group.found?.text ?? group.firstWords { Text(preview).lineLimit(3) }
        if group.sound { Label("Audio", systemImage: "waveform") }
      }
    }
    .accessibilityElement(children: .combine)
  }
}
