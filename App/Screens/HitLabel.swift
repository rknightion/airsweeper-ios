import AirsweeperKit
import SwiftUI

struct HitLabel: View {
  let hit: Hit

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(hit.title).font(.headline)
      Text(hit.t.formatted(date: .abbreviated, time: .standard))
      Text("\(hit.kind.rawValue.capitalized) · \(frequencyLabel(hit.freqHz))")
        .foregroundStyle(.secondary)
      if hit.encrypted {
        Label("Encrypted", systemImage: "lock")
      } else {
        if hit.sound == true { Label("Audio", systemImage: "waveform") }
        if let text = hit.text { Text(text).lineLimit(3) }
      }
      if !hit.tags.isEmpty { Text(hit.tags.joined(separator: ", ")).font(.subheadline) }
    }
    .accessibilityElement(children: .combine)
  }
}
