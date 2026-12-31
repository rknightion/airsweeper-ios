import AirsweeperKit
import SwiftUI

struct ItemSections: View {
  let item: Item

  var body: some View {
    Section("More detail") {
      if !item.encrypted {
        details("Call", item.call)
        details("Readings", item.readings)
        details("Position", item.position)
        details("Decoded fields", item.fields)
        if let raw = item.raw {
          DisclosureGroup("Raw bytes") {
            Text(raw).font(.body.monospaced()).textSelection(.enabled)
          }
        }
        if !item.corrections.isEmpty {
          DisclosureGroup("Corrections") {
            ForEach(item.corrections.indices, id: \.self) { index in
              let change = item.corrections[index]
              VStack(alignment: .leading) {
                Text(change.label).font(.headline)
                Text("Original \(change.original.display)")
                Text("Corrected \(change.corrected.display)")
                Text(change.at.formatted()).foregroundStyle(.secondary)
              }
            }
          }
        }
      }
      details("Signal", item.signal)
      details("Payload checks", item.checks.payload)
      details("Error correction", item.checks.corrected)
      details("Certainty", item.checks.certainty)
      details("Other checks", item.checks.other)
      details("Source", item.source)
      details("Setup", item.setup)
      ForEach(item.runs.indices, id: \.self) { index in
        details("Decoder run \(index + 1)", item.runs[index])
      }
      if !item.copies.isEmpty {
        DisclosureGroup("Other receptions") {
          ForEach(item.copies) { copy in
            NavigationLink {
              ItemView(id: copy.id)
            } label: {
              VStack(alignment: .leading) {
                Text(frequencyLabel(copy.freqHz))
                if let snr = copy.snrDb { Text("\(snr.formatted()) dB above noise") }
                if copy.favourite { Text("Viewer favourite") }
                if copy.note { Text("Has a note") }
                if !copy.tags.isEmpty { Text(copy.tags.joined(separator: ", ")) }
              }
            }
          }
        }
      }
    }
  }

  @ViewBuilder private func details(_ title: String, _ rows: [Part]) -> some View {
    if !rows.isEmpty {
      DisclosureGroup(title) { Parts(rows: rows) }
    }
  }
}
