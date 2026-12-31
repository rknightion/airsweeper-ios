import AirsweeperKit

extension CallPlayer {
  func start(_ plan: ConversationPlaybackPlan, using viewer: Viewer, history: ListeningHistory) {
    start(plan.initial, using: viewer, updates: plan.updates, history: history)
  }
}
