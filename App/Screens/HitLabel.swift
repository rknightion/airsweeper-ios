import AirsweeperKit
import SwiftUI

func lengthLabel(_ seconds: Double) -> String {
  seconds.formatted(.number.precision(.fractionLength(0...2))) + " s"
}

struct HitLabel: View {
  let hit: Hit
  var heard = false
  @Environment(\.colorScheme) private var colorScheme

  // Keep the full call summary in one wrapping text layout as the list resizes.
  private var callSummary: Text {
    let title = Text(hit.title).font(.headline)
    var lines = [
      hit.t.formatted(date: .abbreviated, time: .standard),
      "Call · \(frequencyLabel(hit.freqHz)) · \(hit.seconds.map(lengthLabel) ?? "Length unknown")",
    ]
    if hit.unconfirmed == true { lines.append("Unconfirmed") }
    if !hit.encrypted {
      if !hit.identities.isEmpty {
        lines.append(hit.identities.map(\.display).joined(separator: ", "))
      }
      lines.append(hit.transcriptLabel)
    }
    return Text("\(title)\n\(lines.joined(separator: "\n"))")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      if hit.kind == .call {
        callSummary.fixedSize(horizontal: false, vertical: true)
      } else {
        Text(hit.title).font(.headline)
        Text(hit.t.formatted(date: .abbreviated, time: .standard))
        Text("\(hit.kind.rawValue.capitalized) · \(frequencyLabel(hit.freqHz))")
          .foregroundStyle(colorScheme == .light ? Color.primary.opacity(0.7) : Color.secondary)
        if hit.unconfirmed == true { Label("Unconfirmed", systemImage: "questionmark.circle") }
      }
      if hit.encrypted {
        Label("Encrypted", systemImage: "lock")
      } else {
        if hit.sound == true { Label("Audio", systemImage: "waveform") }
        if hit.kind != .call, let text = hit.text { Text(text).lineLimit(3) }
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
