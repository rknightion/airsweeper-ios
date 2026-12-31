import AirsweeperKit
import SwiftUI

struct WebViewerButton: View {
  let link: ViewerWebLink?
  @Environment(\.openURL) private var openURL
  @State private var confirming = false

  var body: some View {
    if let link {
      Button("Open in web viewer", systemImage: "safari") {
        if link.handoff == .direct {
          openURL(link.url)
        } else {
          confirming = true
        }
      }
      .alert("Open in web viewer?", isPresented: $confirming) {
        Button(link.handoff == .withoutSearch ? "Open without this search" : "Open search") {
          openURL(link.url)
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        switch link.handoff {
        case .withoutSearch:
          Text(
            "The browser cannot reproduce this search. You can open the destination without it and set filters there."
          )
        case .withoutOrder:
          Text(
            "The browser will use its default order. It can keep search words and filters in its history. Only continue if they are safe to open there."
          )
        case .confirmSearch, .direct:
          Text(
            "The browser can keep search words and filters in its history. Only continue if they are safe to open there."
          )
        }
      }
    }
  }
}
