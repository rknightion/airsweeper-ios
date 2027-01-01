import AirsweeperKit
import SwiftUI

func lengthLabel(_ seconds: Double) -> String {
  seconds.formatted(.number.precision(.fractionLength(0...2))) + " s"
}

struct HitLabel: View {
  let hit: Hit
  @Environment(\.colorScheme) private var colorScheme

  private var callDetails: [String] {
    var lines = [
      hit.t.formatted(date: .abbreviated, time: .standard),
      "Call · \(frequencyLabel(hit.freqHz)) · \(hit.seconds.map(lengthLabel) ?? "Length unknown")",
    ]
    if !hit.encrypted {
      if !hit.identities.isEmpty {
        lines.append(hit.identities.map(\.display).joined(separator: ", "))
      }
      lines.append(hit.transcriptLabel)
    }
    return lines
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      if hit.kind == .call {
        let details = callDetails
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: hit.title).font(.headline)
          ForEach(details.indices, id: \.self) { index in
            Text(verbatim: details[index]).font(.body)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: ([hit.title] + details).joined(separator: "\n")))
      } else {
        Text(hit.title).font(.headline)
        Text(hit.t.formatted(date: .abbreviated, time: .standard))
        Text("\(hit.kind.rawValue.capitalized) · \(frequencyLabel(hit.freqHz))")
          .foregroundStyle(colorScheme == .light ? Color.primary.opacity(0.7) : Color.secondary)
      }
      if hit.encrypted {
        Label("Encrypted", systemImage: "lock")
      } else {
        if hit.sound == true { Label("Audio", systemImage: "waveform") }
        if hit.kind != .call, let text = hit.text { Text(text).lineLimit(3) }
      }
      if !hit.tags.isEmpty { Text(hit.tags.joined(separator: ", ")).font(.subheadline) }
    }
    .accessibilityElement(children: .combine)
  }
}
