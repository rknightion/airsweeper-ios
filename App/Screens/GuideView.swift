import AirsweeperKit
import SwiftUI

struct GuideView: View {
  let type: String
  @Environment(Library.self) private var library
  @State private var guide = ReadState<Catalogue.Entry>()
  @State private var request = UUID()

  var body: some View {
    List {
      ReadStatus(state: guide) { request = UUID() }
      if let entry = guide.value {
        Text(entry.name).font(.title2)
        Text(entry.description)
        if let reason = entry.reason, !reason.isEmpty { Text(reason) }
        if let measurements = entry.measurements {
          ForEach(measurements.keys.sorted(), id: \.self) { key in
            LabeledContent(key, value: measurements[key] ?? "")
          }
        }
      }
    }
    .navigationTitle("Catalogue")
    .task(id: request) { await guide.load { try await library.viewer.entry("type:" + type) } }
  }
}
