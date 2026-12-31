import AirsweeperKit
import Observation
import SwiftUI

@MainActor @Observable final class EditSubmission {
  private(set) var result: EditAttempt.Result?
  private(set) var busy = false
  private var attempt: EditAttempt?

  var uncertain: Bool {
    if case .unconfirmed = result { return true }
    return false
  }

  func start(_ operation: EditOperation, using viewer: Viewer, then finish: @escaping () -> Void) {
    guard !busy && !uncertain else { return }
    attempt = EditAttempt(operation, using: viewer)
    send(then: finish)
  }

  func retry(then finish: @escaping () -> Void) {
    guard case .unconfirmed(canRetry: true) = result else { return }
    send(then: finish)
  }

  private func send(then finish: @escaping () -> Void) {
    guard !busy, let attempt else { return }
    // Lock before yielding, so a rapid second tap cannot create another attempt.
    busy = true
    Task {
      result = await attempt.send()
      busy = false
      finish()
    }
  }
}

struct WriteStatus: View {
  let submission: EditSubmission
  let retry: () -> Void

  var body: some View {
    if submission.busy {
      ProgressView("Waiting for the viewer")
    } else {
      switch submission.result {
      case .refused(let error):
        Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
      case .unconfirmed(let canRetry):
        Section("Save not confirmed") {
          Text("The viewer may already have saved this change.")
          if canRetry { Button("Retry the same request", action: retry) }
          Text("Check Recent changes before making a new request.")
            .foregroundStyle(.secondary)
        }
      default: EmptyView()
      }
    }
  }
}
