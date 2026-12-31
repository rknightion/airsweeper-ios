import AirsweeperKit
import SwiftUI

struct ReadStatus<Output: Sendable>: View {
  let state: ReadState<Output>
  let retry: () -> Void

  var body: some View {
    if state.loading {
      ProgressView("Loading")
    } else if let update = state.updateRequired {
      Label(update.localizedDescription, systemImage: "exclamationmark.triangle")
    } else if let error = state.error {
      Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
      if case .several(let choices) = error {
        RecordingChoices(choices: choices)
      } else {
        Button("Try again", action: retry)
      }
    }
  }
}
