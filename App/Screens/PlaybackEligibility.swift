import AirsweeperKit

/// Apply the current channel skips before AVQueuePlayer can buffer the next item.
@MainActor final class PlaybackEligibility {
  let viewer: Viewer
  let history: ListeningHistory?
  let channel: (@MainActor @Sendable (ItemRef) -> Int?)?
  private(set) var attemptedPlayback = false

  init(
    viewer: Viewer, history: ListeningHistory?, channel: (@MainActor @Sendable (ItemRef) -> Int?)?
  ) {
    self.viewer = viewer
    self.history = history
    self.channel = channel
  }

  func allows(_ id: ItemRef) async -> Bool {
    if let history, history.isSkippingChannels {
      let frequency: Int?
      if let known = channel?(id) {
        frequency = known
      } else if let item = try? await viewer.item(id), item.id == id {
        frequency = item.callFrequency
      } else {
        frequency = nil
      }
      guard history.allows(frequency) else { return false }
    }
    attemptedPlayback = true
    return true
  }
}
