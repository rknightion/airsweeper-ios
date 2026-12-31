import AirsweeperKit
import SwiftUI

struct WebViewerButton: View {
  let link: ViewerWebLink?
  @Environment(\.openURL) private var openURL
  @State private var confirming = false
  @State private var pending: ViewerWebLink?

  var body: some View {
    if let link {
      Button("Open in web viewer", systemImage: "safari") {
        if link.handoff == .direct {
          openURL(link.url)
        } else {
          pending = link
          confirming = true
        }
      }
      .accessibilityIdentifier("open-in-web-viewer")
      .alert("Open in web viewer?", isPresented: $confirming, presenting: pending) { link in
        Button(link.handoff == .withoutSearch ? "Open without this search" : "Open search") {
          pending = nil
          openURL(link.url)
        }
        Button("Cancel", role: .cancel) { pending = nil }
      } message: { link in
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
