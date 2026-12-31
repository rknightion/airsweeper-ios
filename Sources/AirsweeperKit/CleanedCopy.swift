import Foundation

extension Viewer {
  /// The viewer serialises requests for the same recording and reuses the resulting copy.
  /// After an unconfirmed request, read audio state rather than automatically resending it.
  public func makeCleanedCopy(_ id: ItemRef) async throws -> AudioState {
    let state: AudioState = try await json(
      id.path("/audio/cleaned"), ["recording": id.recording], body: Data("{}".utf8))
    guard state.cleaned.available else { throw ViewerError.unexpectedReply }
    return state
  }
}
