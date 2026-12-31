import Foundation

extension Edits {
  public var canWrite: Bool { available && writable == true }
}

/// The viewer supplies both values, including explicit null for a removed value.
public struct EditComparison: Sendable, Equatable {
  public let current, yours: Value

  init?(_ error: ViewerError) {
    guard case .http(409, let problem?) = error, problem.code == "changed_meanwhile",
      let current = problem.current, let yours = problem.yours
    else { return nil }
    self.current = current
    self.yours = yours
  }
}

extension Edit {
  /// Use only after showing the comparison and getting confirmation. A third writer can still win.
  public func confirmedReplacement(_ comparison: EditComparison) -> Edit? {
    func text(_ value: Value) -> String? {
      if case .string(let text) = value { return text }
      return nil
    }
    let was = comparison.current
    switch self {
    case .note(let item, _, let value) where was == .null || text(was) != nil:
      return .note(item, was: text(was), value: value)
    case .name(let identity, _, let value) where was == .null || text(was) != nil:
      return .name(identity: identity, was: text(was), value: value)
    case .correction(let item, let field, _, let value):
      return .correction(item, field: field, was: was, value: value)
    default: return nil
    }
  }
}

public enum EditOperation: Sendable {
  case save(Edit)
  case undo(UUID)

  fileprivate var documentedPath: String {
    switch self {
    case .save: "/api/v1/changes"
    case .undo: "/api/v1/changes/{id}/undo"
    }
  }
}

/// Owns one immutable operation, origin and receipt key. Never starts a fresh write on retry.
public actor EditAttempt {
  public enum Result: Sendable {
    case confirmed(ChangeResult)
    case conflict(EditComparison)
    case refused(ViewerError)
    case unconfirmed(canRetry: Bool)
  }

  private enum State {
    case ready, sending, uncertain
    case finished(Result)
  }

  private let viewer: Viewer
  private let operation: EditOperation
  private let key = UUID()
  private let clock = ContinuousClock()
  private let deadline: ContinuousClock.Instant
  private var state = State.ready
  private var receipts = false

  public init(_ operation: EditOperation, using viewer: Viewer) {
    self.init(operation, using: viewer, replayFor: .seconds(23 * 60 * 60))
  }

  // Stay short of the viewer's 24-hour retention, even after the phone has slept.
  init(_ operation: EditOperation, using viewer: Viewer, replayFor: Duration) {
    self.operation = operation
    self.viewer = viewer
    deadline = ContinuousClock().now.advanced(by: replayFor)
  }

  public func send() async -> Result? {
    let retrying: Bool
    switch state {
    case .ready: retrying = false
    case .uncertain: retrying = true
    case .sending: return nil
    case .finished(let result): return result
    }
    state = .sending
    // Older editable viewers did not keep receipts. If support is missing or not verifiable,
    // never replay an ambiguous request. Recheck on retry in case the viewer was downgraded.
    if !retrying || (receipts && clock.now < deadline) {
      receipts = await viewer.documentsReceipts(for: operation)
    }
    if retrying && (!receipts || clock.now >= deadline) {
      return finish(.unconfirmed(canRetry: false))
    }
    do {
      let change: ChangeResult
      switch operation {
      case .save(let edit):
        change = .completed(try await viewer.save(edit, idempotencyKey: key))
      case .undo(let id):
        change = try await viewer.undo(id, idempotencyKey: key)
      }
      return finish(.confirmed(change))
    } catch let error as ViewerError {
      if let comparison = EditComparison(error) { return finish(.conflict(comparison)) }
      if case .http(let status, _) = error, (400..<500).contains(status), status != 408 {
        // This reply may have refused only the replay (for example, access was revoked).
        return finish(retrying ? .unconfirmed(canRetry: false) : .refused(error))
      }
      return uncertain()
    } catch {
      // Cancellation may arrive after the viewer committed; do not discard the key on that basis.
      return uncertain()
    }
  }

  private func finish(_ result: Result) -> Result {
    state = .finished(result)
    return result
  }

  private func uncertain() -> Result {
    let canRetry = receipts && clock.now < deadline
    let result = Result.unconfirmed(canRetry: canRetry)
    if canRetry { state = .uncertain } else { state = .finished(result) }
    return result
  }
}

extension Viewer {
  private struct APIDocument: Decodable {
    let paths: [String: [String: Method]]
    struct Method: Decodable {
      let parameters: [Parameter]?
    }
    struct Parameter: Decodable {
      let name: String?
      let `in`: String?
    }
  }

  fileprivate func documentsReceipts(for operation: EditOperation) async -> Bool {
    guard let document: APIDocument = try? await json("/api/v1/openapi.json") else { return false }
    return document.paths[operation.documentedPath]?["post"]?.parameters?.contains {
      $0.in == "header" && $0.name?.lowercased() == "idempotency-key"
    } == true
  }
}
