import AirsweeperKit
import SwiftUI

struct GroupLabel: View {
  let group: ConversationCard

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(group.to?.display ?? group.title).font(.headline)
      Text(group.start.formatted(date: .abbreviated, time: .standard))
      Text("\(group.matching) matching out of \(group.calls) · \(frequencyLabel(group.freqHz))")
        .foregroundStyle(.secondary)
      if group.encrypted {
        Label("Encrypted", systemImage: "lock")
      } else {
        if group.someEncrypted { Label("Some calls encrypted", systemImage: "lock") }
        if let preview = group.found?.text ?? group.firstWords { Text(preview).lineLimit(3) }
        if group.sound { Label("Audio", systemImage: "waveform") }
      }
    }
    .accessibilityElement(children: .combine)
  }
}
