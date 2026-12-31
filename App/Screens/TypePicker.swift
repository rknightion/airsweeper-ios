import AirsweeperKit
import SwiftUI

struct TypePicker: View {
  let entries: [Catalogue.Entry]
  let select: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var term = ""

  var body: some View {
    List(entries) { entry in
      if let type = entry.type,
        term.isEmpty || entry.name.localizedCaseInsensitiveContains(term)
          || type.localizedCaseInsensitiveContains(term)
      {
        Button {
          select(type)
          dismiss()
        } label: {
          VStack(alignment: .leading) {
            Text(entry.name)
            Text(type).font(.caption).foregroundStyle(.secondary)
          }
        }
      }
    }
    .navigationTitle("Signal type")
    .searchable(text: $term)
  }
}
