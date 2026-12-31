import AirsweeperKit

/// The player captures the tail inside its existing start method. Other callers have no tail.
enum ConversationPlaybackHandoff {
  @TaskLocal static var updates: ConversationPlaybackPlan.Updates?
}

extension CallPlayer {
  func start(_ plan: ConversationPlaybackPlan, using viewer: Viewer) {
    ConversationPlaybackHandoff.$updates.withValue(plan.updates) {
      start(plan.initial, using: viewer)
    }
  }
}
