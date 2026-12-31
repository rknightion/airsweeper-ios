import AirsweeperKit

extension CallPlayer {
  func start(_ plan: ConversationPlaybackPlan, using viewer: Viewer) {
    start(plan.initial, using: viewer, updates: plan.updates)
  }
}
