import AVFoundation
import AirsweeperKit
import Foundation
import MediaPlayer
import Observation

/// Keep at most one following item in AVQueuePlayer. It can buffer and advance without
/// waiting for the main actor, the state endpoint or a transcript request at the boundary.
@MainActor @Observable final class CallPlayer {
  @MainActor private final class Slot {
    let track: Playback.Track
    let source: PlaybackSource
    var item: AVPlayerItem { source.item }
    var observation: NSKeyValueObservation?
    var failure: NSObjectProtocol?
    var end: NSObjectProtocol?
    private let history: ListeningHistory?
    private var recorded = false

    init(_ track: Playback.Track, source: PlaybackSource, history: ListeningHistory?) {
      self.track = track
      self.source = source
      self.history = history
      item.audioTimePitchAlgorithm = .timeDomain
    }

    func recordPlayback() {
      guard !recorded else { return }
      recorded = true
      history?.mark(track.id)
    }

    isolated deinit {
      if let failure { NotificationCenter.default.removeObserver(failure) }
      if let end { NotificationCenter.default.removeObserver(end) }
    }
  }

  private let player = AVQueuePlayer()
  private let session: MPNowPlayingSession
  private var observation: NSKeyValueObservation?
  private var clock: Any?
  private var notifications: [NSObjectProtocol] = []
  private var preparation: Task<Void, Never>?
  private var updates: AsyncThrowingStream<[ItemRef], Error>?
  private var tailTask: Task<Void, Never>?
  private var awaitingTail = false
  private var tailFailed = false
  private var details: Task<Void, Never>?
  private var slots: [Slot] = []
  private var playlist: Playback?
  private var offline: [OfflineFile] = []
  private var viewer: Viewer?
  private var history: ListeningHistory?
  private var channel: (@MainActor @Sendable (ItemRef) -> Int?)?
  private var resolvedChannel: Int?
  private var honoursChannelSkips = false
  private var transport = Transport()
  private var seekOnReady: Double = 0
  private var exhausted = false
  private var skipped = false
  private(set) var current: ItemRef?
  private(set) var index = 0
  private(set) var elapsed: Double = 0
  private(set) var duration: Double = 0
  private(set) var transcript: Transcript?
  private(set) var waiting = false
  var error: String?
  var speed: Float = 1 {
    didSet {
      if !paused && hasItem { player.rate = speed }
      publish()
    }
  }
  var paused: Bool { !transport.playing }
  var hasItem: Bool { current != nil }
  var preparing: Bool { !hasItem && (preparation != nil || awaitingTail) }
  /// The loaded playlist snapshot, including later batches in playback order.
  var queue: [ItemRef] { playlist?.items ?? [] }
  var total: Int { playlist?.items.count ?? 0 }
  var canAdvance: Bool { index + 1 < total && !exhausted }
  var copy: AudioCopy { slots.first?.track.copy ?? .original }
  var audioState: AudioState? { slots.first?.track.state }
  var canSkipChannel: Bool { history != nil && currentChannel != nil }
  private var currentChannel: Int? {
    guard let current, let hz = channel?(current) ?? resolvedChannel, hz > 0 else { return nil }
    return hz
  }
  #if DEBUG
    var queuedItems: [AVPlayerItem] { player.items() }
  #endif

  init() {
    session = MPNowPlayingSession(players: [player])
    // Never derive Now Playing fields from media tags, URLs or the viewer.
    session.automaticallyPublishesNowPlayingInfo = false
    configureCommands()
    observation = player.observe(\.currentItem, options: [.new]) { @Sendable [weak self] _, _ in
      Task { @MainActor in self?.reconcile() }
    }
    clock = player.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.updateTime() }
    }
    observeAudioSession()
  }

  isolated deinit {
    tailTask?.cancel()
    if let clock { player.removeTimeObserver(clock) }
    for observer in notifications { NotificationCenter.default.removeObserver(observer) }
  }

  /// Supply ordered batches on demand. Only Stop or a replacement queue cancels the feed.
  func start(
    _ list: Playback, using viewer: Viewer, at position: Int = 0,
    updates: AsyncThrowingStream<[ItemRef], Error>? = nil, history: ListeningHistory? = nil,
    channel: (@MainActor @Sendable (ItemRef) -> Int?)? = nil
  ) {
    stop()
    error = nil
    let fromFeed = list.items.isEmpty && position == 0 && updates != nil
    guard list.items.indices.contains(position) || fromFeed else { return }
    self.viewer = viewer
    self.updates = updates
    self.history = history?.server == viewer.server ? history : nil
    self.channel = channel
    honoursChannelSkips = updates != nil || list.items.count > 1
    playlist = list
    transport.play()
    if fromFeed { requestTail() } else { load(position) }
  }

  /// No viewer is retained: neither a state probe nor transcript or feed requests
  /// can run while the queue is playing the selected local copies.
  func startOffline(_ files: [OfflineFile], history: ListeningHistory) {
    stop()
    error = nil
    offline = files.filter { $0.url?.isFileURL == true }
    guard !offline.isEmpty else { return }
    self.history = history
    playlist = Playback(offline.map(\.id))
    transport.play()
    load(0)
  }

  func skipChannel() {
    guard let history, let currentChannel else { return }
    history.skip(currentChannel)
    // Discard the buffered slot as it may be tuned to the same channel.
    if honoursChannelSkips { load(index + 1) } else { stop() }
  }

  func previous() {
    if index > 0 { load(index - 1, backwards: true) }
  }

  func advance() {
    guard canAdvance else { return }
    if slots.count > 1 {
      player.advanceToNextItem()
      reconcile()
    } else {
      load(index + 1)
    }
  }

  func select(_ copy: AudioCopy) {
    guard let playlist, copy != self.copy, audioState?[copy].available == true else { return }
    self.playlist = Playback(playlist.items, copy: copy)
    load(index, offset: elapsed)
  }

  private func load(_ position: Int, backwards: Bool = false, offset: Double = 0) {
    clearQueue()
    index = position
    seekOnReady = offset
    prepare(position, backwards: backwards)
  }

  private static func nextSlot(
    in playlist: Playback, from position: Int, backwards: Bool, viewer: Viewer,
    eligibility: PlaybackEligibility, history: ListeningHistory?
  ) async throws -> Slot? {
    try viewer.checkActive()
    var index = position
    while let track = try await playlist.track(
      from: index, using: viewer, backwards: backwards, fallback: true,
      allowing: { await eligibility.allows($0) })
    {
      try viewer.checkActive()
      #if DEBUG
        let localURL =
          ViewerFixture.selected != nil && !viewer.requiresToken
          ? try PlayerFixture.audio() : nil
      #else
        let localURL: URL? = nil
      #endif
      do {
        let source = try await PlaybackSource(track, viewer: viewer, localURL: localURL)
        return Slot(track, source: source, history: history)
      } catch let failure as ViewerError where !failure.endsPlayback {
        // The copy can disappear between its state check and the authenticated download.
        index = track.index + (backwards ? -1 : 1)
      }
    }
    return nil
  }

  private func prepare(_ position: Int, backwards: Bool = false) {
    if !offline.isEmpty {
      guard offline.indices.contains(position),
        let track = offline[position].track(index: position),
        let source = try? PlaybackSource(localURL: track.url)
      else {
        finishQueue(failed: true)
        return
      }
      enqueue(Slot(track, source: source, history: history))
      return
    }
    guard let viewer, let playlist else { return }
    let eligibility = PlaybackEligibility(
      viewer: viewer, history: honoursChannelSkips ? history : nil, channel: channel)
    preparation = Task { [weak self, history] in
      do {
        let slot = try await Self.nextSlot(
          in: playlist, from: position, backwards: backwards, viewer: viewer,
          eligibility: eligibility, history: history)
        try viewer.checkActive()
        guard let self else { return }
        self.preparation = nil
        guard let slot else {
          self.noTrack(
            in: playlist, backwards: backwards, unavailable: eligibility.attemptedPlayback)
          return
        }
        self.enqueue(slot)
      } catch {
        guard let self, !Task.isCancelled else { return }
        self.preparation = nil
        if error is CancellationError {
          self.stop()
        } else if let failure = error as? ViewerError, !failure.endsPlayback {
          self.noTrack(in: playlist, backwards: backwards)
        } else {
          self.finishQueue(failed: true)
        }
      }
    }
  }

  private func noTrack(in snapshot: Playback, backwards: Bool, unavailable: Bool = true) {
    guard !backwards else {
      finishQueue(failed: unavailable)
      return
    }
    skipped = skipped || unavailable
    // A page may have arrived while a previous/next request checked an older snapshot.
    if total > snapshot.items.count { prepare(snapshot.items.count) } else { requestTail() }
  }

  /// Pull only when there is no following file to buffer. A seek or copy change can
  /// withdraw demand, but must not cancel an in-flight read and lose its page.
  private func requestTail() {
    guard let updates, let viewer else {
      if skipped || tailFailed || slots.isEmpty { finishQueue(failed: skipped || tailFailed) }
      return
    }
    awaitingTail = true
    guard tailTask == nil else { return }
    tailTask = Task { [weak self] in
      do {
        try viewer.checkActive()
        let batch = try await Playback.nextBatch(from: updates)
        try viewer.checkActive()
        self?.receive(batch)
      } catch is CancellationError {
        if !Task.isCancelled { self?.stop() }
      } catch {
        guard let self, !Task.isCancelled else { return }
        self.tailFailed = true
        self.receive(nil)
      }
    }
  }

  private func receive(_ batch: [ItemRef]?) {
    tailTask = nil
    let needed = awaitingTail
    awaitingTail = false
    guard let batch, let playlist else {
      updates = nil
      if needed { finishQueue(failed: skipped || tailFailed || total == 0) }
      return
    }
    let first = total
    self.playlist = Playback(playlist.items + batch, copy: playlist.copy)
    if needed { prepare(first) }
    publish()
  }

  private func finishQueue(failed: Bool) {
    exhausted = true
    skipped = failed
    if slots.isEmpty {
      stop()
      if failed { error = "No more audio is available. Refresh the calls and try again." }
    } else {
      publish()
    }
  }

  private func enqueue(_ slot: Slot) {
    slot.observation = slot.item.observe(\.status, options: [.initial, .new]) {
      @Sendable [weak self, weak slot] _, _ in
      Task { @MainActor in
        guard let self, let slot else { return }
        if slot.item.status == .failed {
          self.failed(slot)
        } else if self.player.currentItem === slot.item {
          self.updateTime()
        }
      }
    }
    slot.failure = NotificationCenter.default.addObserver(
      forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: slot.item, queue: .main
    ) { [weak self, weak slot] _ in
      Task { @MainActor in
        if let slot { self?.failed(slot) }
      }
    }
    slot.end = NotificationCenter.default.addObserver(
      forName: AVPlayerItem.didPlayToEndTimeNotification, object: slot.item, queue: .main
    ) { [weak slot] _ in
      MainActor.assumeIsolated { slot?.recordPlayback() }
    }
    slots.append(slot)
    player.insert(slot.item, after: player.items().last)
    reconcile()
  }

  private func failed(_ slot: Slot) {
    guard let position = slots.firstIndex(where: { $0 === slot }) else { return }
    if position == 0 {
      skipped = true
      if player.currentItem === slot.item { player.advanceToNextItem() }
      reconcile()
    } else {
      slots.remove(at: position)
      player.remove(slot.item)
      prepare(slot.track.index + 1)
    }
  }

  /// Status, end-of-playback and manual skip can all race. Use the actual queue head
  /// rather than incrementing an index once per notification.
  private func reconcile() {
    guard !slots.isEmpty else { return }
    guard let item = player.currentItem else {
      let failed = skipped || slots.contains { $0.item.status == .failed }
      slots.removeAll()
      current = nil
      skipped = failed
      if preparation == nil && !awaitingTail { finishQueue(failed: failed) }
      return
    }
    guard let position = slots.firstIndex(where: { $0.item === item }) else { return }
    slots.removeFirst(position)
    let track = slots[0].track
    guard current == nil || index != track.index else { return }
    if track.index != index { seekOnReady = 0 }
    current = track.id
    index = track.index
    elapsed = 0
    duration = 0
    skipped = false
    transcript = nil
    resolvedChannel = nil
    details?.cancel()
    if let viewer {
      details = Task { [weak self] in
        guard let detail = try? await viewer.item(track.id), !Task.isCancelled,
          !detail.encrypted, detail.id == track.id
        else { return }
        self?.resolvedChannel = detail.callFrequency
        self?.transcript =
          detail.transcripts.first { $0.segments?.isEmpty == false } ?? detail.transcripts.first
      }
    }
    if index + 1 < total { prepare(index + 1) } else { requestTail() }
    updateTime()
    if !paused && seekOnReady == 0 { resume() } else { publish() }
  }

  private func updateTime() {
    guard let item = player.currentItem, slots.first?.item === item else { return }
    waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
    if player.timeControlStatus == .playing && item.currentTime().seconds > 0 {
      slots.first?.recordPlayback()
    }
    let end = item.duration.seconds
    guard end.isFinite, end > 0 else { return }
    let changed = duration != end
    duration = end
    if seekOnReady > 0 {
      let offset = seekOnReady
      seekOnReady = 0
      seek(offset)
      if !paused { resume() }
    } else if let time = Transport.target(item.currentTime().seconds, duration: duration) {
      elapsed = time
    }
    if changed { publish() }
  }

  func seek(_ seconds: Double) {
    guard let target = Transport.target(seconds, duration: duration) else { return }
    elapsed = target
    player.seek(
      to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero,
      toleranceAfter: .zero)
    publish()
  }

  func toggle() { paused ? resume() : pause() }

  private func pause() {
    transport.pause()
    player.pause()
    publish()
  }

  private func resume() {
    transport.play()
    guard !paused, hasItem, seekOnReady == 0 else { return }
    do {
      let audio = AVAudioSession.sharedInstance()
      try audio.setCategory(.playback, mode: .spokenAudio)
      try audio.setActive(true)
      session.becomeActiveIfPossible(completion: nil)
      player.rate = speed
      publish()
    } catch {
      stop()
      self.error = "Could not start audio playback. Try again."
    }
  }

  private func clearQueue() {
    awaitingTail = false
    preparation?.cancel()
    preparation = nil
    details?.cancel()
    details = nil
    transcript = nil
    resolvedChannel = nil
    current = nil
    skipped = false
    exhausted = false
    waiting = false
    slots.removeAll()
    player.pause()
    player.removeAllItems()
  }

  func stop() {
    guard playlist != nil else { return }
    transport.pause()
    tailTask?.cancel()
    tailTask = nil
    updates = nil
    tailFailed = false
    clearQueue()
    playlist = nil
    offline = []
    viewer = nil
    history = nil
    channel = nil
    honoursChannelSkips = false
    publish()
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  private func observeAudioSession() {
    let centre = NotificationCenter.default
    notifications.append(
      centre.addObserver(
        forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
      ) { [weak self] note in
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
        let flags = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        MainActor.assumeIsolated {
          guard let self else { return }
          if raw == AVAudioSession.InterruptionType.began.rawValue {
            self.transport.interrupt()
            self.player.pause()
            self.publish()
          } else if raw == AVAudioSession.InterruptionType.ended.rawValue {
            self.transport.endInterruption(
              shouldResume: AVAudioSession.InterruptionOptions(rawValue: flags).contains(
                .shouldResume))
            if self.transport.playing { self.resume() }
          }
        }
      })
    notifications.append(
      centre.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main)
      { [weak self] note in
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
          raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        else { return }
        MainActor.assumeIsolated { self?.pause() }
      })
  }

  private func configureCommands() {
    let commands = session.remoteCommandCenter
    handle(commands.playCommand) { $0.resume() }
    handle(commands.pauseCommand) { $0.pause() }
    handle(commands.togglePlayPauseCommand) { $0.toggle() }
    handle(commands.previousTrackCommand) { $0.previous() }
    handle(commands.nextTrackCommand) { $0.advance() }
    commands.skipBackwardCommand.preferredIntervals = [10]
    commands.skipForwardCommand.preferredIntervals = [10]
    handle(commands.skipBackwardCommand) { $0.seek($0.elapsed - 10) }
    handle(commands.skipForwardCommand) { $0.seek($0.elapsed + 10) }
    commands.changePlaybackPositionCommand.addTarget { @Sendable [weak self] event in
      guard let seconds = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else {
        return .commandFailed
      }
      Task { @MainActor in self?.seek(seconds) }
      return .success
    }
    publish()
  }

  private func handle(
    _ command: MPRemoteCommand, action: @escaping @MainActor @Sendable (CallPlayer) -> Void
  ) {
    command.isEnabled = true
    command.addTarget { @Sendable [weak self] _ in
      Task { @MainActor in
        if let self, self.playlist != nil { action(self) }
      }
      return .success
    }
  }

  private func publish() {
    let commands = session.remoteCommandCenter
    commands.nextTrackCommand.isEnabled = canAdvance
    commands.previousTrackCommand.isEnabled = hasItem && index > 0
    commands.changePlaybackPositionCommand.isEnabled = hasItem && duration > 0
    guard hasItem else {
      session.nowPlayingInfoCenter.nowPlayingInfo = nil
      return
    }
    session.nowPlayingInfoCenter.nowPlayingInfo = [
      MPMediaItemPropertyTitle: "Radio call", MPMediaItemPropertyArtist: "Airsweeper",
      MPMediaItemPropertyPlaybackDuration: duration,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
      MPNowPlayingInfoPropertyPlaybackRate: paused ? 0 : speed,
    ]
  }
}
