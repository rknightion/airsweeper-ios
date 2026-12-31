import AirsweeperKit
import SwiftUI

struct UnreadFeed: ViewModifier {
  let viewer: Viewer
  let phase: ScenePhase
  @Binding var unread: Int
  @State private var notices = ViewerNotices()

  func body(content: Content) -> some View {
    content
      .environment(notices)
      .task(id: phase) {
        guard phase == .active else { return }
        let badge = $unread
        await notices.listen(
          connect: { [viewer] receive in
            #if DEBUG
              if ViewerFixture.selected != nil {
                try await ListLifecycleFixture.shared.events(receive)
                return
              }
            #endif
            try await viewer.events(receive)
          },
          poll: { [viewer] in try await viewer.unreadAlerts() },
          badge: { badge.wrappedValue = $0 }
        )
      }
  }
}
