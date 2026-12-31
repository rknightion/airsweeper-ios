import AirsweeperKit
import SwiftUI

func lengthLabel(_ seconds: Double) -> String {
  seconds.formatted(.number.precision(.fractionLength(0...2))) + " s"
}

struct HitLabel: View {
  let hit: Hit
  var heard = false
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(hit.title).font(.headline)
      Text(hit.t.formatted(date: .abbreviated, time: .standard))
      Text("\(hit.kind.rawValue.capitalized) · \(frequencyLabel(hit.freqHz))")
        .foregroundStyle(colorScheme == .light ? Color.primary.opacity(0.7) : Color.secondary)
      if hit.unconfirmed == true { Label("Unconfirmed", systemImage: "questionmark.circle") }
      if hit.kind == .call {
        Text(hit.seconds.map(lengthLabel) ?? "Length unknown")
        if !hit.encrypted && !hit.identities.isEmpty {
          Text(hit.identities.map(\.display).joined(separator: ", "))
        }
      }
      if hit.encrypted {
        Label("Encrypted", systemImage: "lock")
      } else {
        if hit.sound == true { Label("Audio", systemImage: "waveform") }
        if hit.kind == .call {
          Text(hit.transcriptLabel).lineLimit(3)
        } else if let text = hit.text {
          Text(text).lineLimit(3)
        }
      }
      if heard {
        Label("Heard", systemImage: "ear.badge.checkmark")
          .font(.caption)
          .foregroundStyle(colorScheme == .light ? Color.primary.opacity(0.7) : Color.secondary)
      }
      if !hit.tags.isEmpty { Text(hit.tags.joined(separator: ", ")).font(.subheadline) }
    }
    .accessibilityElement(children: .combine)
  }
}
