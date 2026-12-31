import AirsweeperKit
import SwiftUI

struct Parts: View {
  let rows: [Part]

  var body: some View {
    ForEach(rows.indices, id: \.self) { index in
      let part = rows[index]
      if let children = part.parts, part.hidden == nil {
        DisclosureGroup(part.label) { Parts(rows: children) }
      } else if let find = part.find, part.hidden == nil {
        NavigationLink {
          SearchRows(query: Search(find), scope: .everything).navigationTitle(part.label)
        } label: {
          LabeledContent(part.label, value: part.display)
        }
        .accessibilityHint("Find related items")
      } else {
        LabeledContent(part.label, value: part.display).textSelection(.enabled)
      }
    }
  }
}
