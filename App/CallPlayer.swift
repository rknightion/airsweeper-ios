import AVFoundation
import Foundation
import MediaPlayer
import Observation

/// One player lives at app scope so switching tabs or locking the phone keeps the call playing.
@MainActor @Observable final class CallPlayer {
  private let player = AVPlayer()
  private let session: MPNowPlayingSession
  private var timeObservation: NSKeyValueObservation?
  private var itemObservation: NSKeyValueObservation?
  private var observers: [NSObjectProtocol] = []
  private var generation = UUID()
  private(set) var paused = true
  private(set) var waiting = false
  private(set) var hasItem = false
  var error: String?

  init() {
    session = MPNowPlayingSession(players: [player])
    session.automaticallyPublishesNowPlayingInfo = true
    let commands = session.remoteCommandCenter
    handle(commands.playCommand) { $0.resume() }
    handle(commands.pauseCommand) { $0.player.pause() }
    handle(commands.togglePlayPauseCommand) { $0.toggle() }
    timeObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) {
      [weak self] _, _ in
      Task { @MainActor in
        guard let self else { return }
        self.paused = self.player.timeControlStatus == .paused
        self.waiting = self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate
      }
    }
  }

  private func handle(
    _ command: MPRemoteCommand, action: @escaping @MainActor @Sendable (CallPlayer) -> Void
  ) {
    command.isEnabled = true
    command.addTarget { @Sendable [weak self] _ in
      Task { @MainActor in
        if let self, self.hasItem { action(self) }
      }
      return .success
    }
  }

  func start(_ url: URL) {
    stop()
    let token = generation
    let item = AVPlayerItem(url: url)
    // Never put transcripts or radio identities on the Lock Screen.
    item.nowPlayingInfo = [
      MPMediaItemPropertyTitle: "Radio call", MPMediaItemPropertyArtist: "Airwaves",
    ]
    itemObservation = item.observe(\.status, options: [.new]) { [weak self] _, _ in
      Task { @MainActor in
        guard let self, self.generation == token, self.player.currentItem?.status == .failed else {
          return
        }
        self.fail()
      }
    }
    for name in [
      AVPlayerItem.didPlayToEndTimeNotification, AVPlayerItem.failedToPlayToEndTimeNotification,
    ] {
      let failed = name == AVPlayerItem.failedToPlayToEndTimeNotification
      let observer = NotificationCenter.default.addObserver(
        forName: name, object: item, queue: .main
      ) { [weak self] _ in
        Task { @MainActor in
          guard let self, self.generation == token else { return }
          if failed { self.fail() } else { self.stop() }
        }
      }
      observers.append(observer)
    }
    player.replaceCurrentItem(with: item)
    hasItem = true
    resume()
  }

  func toggle() {
    if player.timeControlStatus == .paused { resume() } else { player.pause() }
  }

  private func resume() {
    guard hasItem else { return }
    do {
      let audio = AVAudioSession.sharedInstance()
      try audio.setCategory(.playback, mode: .spokenAudio)
      try audio.setActive(true)
      session.becomeActiveIfPossible(completion: nil)
      player.play()
    } catch {
      fail()
    }
  }

  private func fail() {
    stop()
    error = "Could not play this call. Check the viewer connection and try again."
  }

  func stop() {
    generation = UUID()
    itemObservation = nil
    for observer in observers { NotificationCenter.default.removeObserver(observer) }
    observers = []
    guard hasItem else { return }
    player.pause()
    player.replaceCurrentItem(with: nil)
    hasItem = false
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
}
