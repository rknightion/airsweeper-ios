/// Playback intent is independent of buffering and the audio session's observed rate.
public struct Transport: Sendable {
  public init() {}
  public private(set) var requested = false
  public private(set) var interrupted = false
  public var playing: Bool { requested && !interrupted }

  public mutating func play() {
    if !interrupted { requested = true }
  }

  public mutating func pause() { requested = false }

  public mutating func interrupt() { interrupted = true }

  public mutating func endInterruption(shouldResume: Bool) {
    guard interrupted else { return }
    interrupted = false
    if !shouldResume { pause() }
  }

  public static func target(_ seconds: Double, duration: Double) -> Double? {
    guard duration.isFinite, duration > 0, seconds.isFinite else { return nil }
    return min(max(0, seconds), duration)
  }
}

extension Transcript {
  public func activeSegment(at seconds: Double) -> Int? {
    segments?.lastIndex { $0.start <= seconds && seconds < $0.end }
  }
}
