import Foundation

/// Deliberately omit transcripts, identities, titles and arbitrary viewer fields.
public struct OfflineCall: Codable, Identifiable, Sendable {
  public let id: ItemRef
  public let time, frequency, type, length: String

  public init?(item: Item) {
    guard item.kind == .call, !item.encrypted else { return nil }
    // Use typed measurements, not Part.display: that can include decoder-supplied text.
    let heard = item.heard.filter { $0.hidden == nil }
    var date: Date?
    if case .string(let stamp) = heard.first(where: { $0.name == "t" })?.value {
      date =
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(stamp))
        ?? (try? Date.ISO8601FormatStyle().parse(stamp))
    }
    let seconds = ["seconds", "audio_seconds"].lazy.compactMap { name -> Double? in
      switch heard.first(where: { $0.name == name })?.value {
      case .integer(let value): return Double(value)
      case .number(let value): return value
      default: return nil
      }
    }.first
    self.init(item.id, date, item.callFrequency, item.type, seconds)
  }

  private init(_ id: ItemRef, _ t: Date?, _ hz: Int?, _ type: String, _ seconds: Double?) {
    self.id = id
    time = t?.formatted(date: .abbreviated, time: .standard) ?? "Time unknown"
    frequency = hz.map(frequencyLabel) ?? "Frequency unknown"
    self.type = type
    length = seconds.map { $0.formatted() + " s" } ?? "Length unknown"
  }

  public init?(hit: Hit) {
    guard hit.canQueue else { return nil }
    self.init(hit.id, hit.t, hit.freqHz, hit.type, hit.seconds)
  }

  public init?(call: Call) {
    guard call.playable else { return nil }
    self.init(call.id, call.t, call.freqHz, call.type ?? "Call", call.seconds)
  }
}

public struct OfflineDay: Codable, Sendable {
  public let date: String
  public let saved: Date
  public let recordings, incomplete, calls, messages, signals, frames, positions: Int
  public let seconds: Double

  public init?(_ day: Day) {
    guard let page = day.page else { return nil }
    date = day.date
    saved = Date()
    recordings = page.recordings
    incomplete = page.incomplete
    seconds = page.seconds
    calls = page.counts.call
    messages = page.counts.message
    signals = page.counts.signal
    frames = page.counts.frame
    positions = page.counts.positions
  }
}

public struct OfflineFile: Identifiable, Sendable {
  public var id: ItemRef { call.id }
  public let call: OfflineCall
  public let url: URL?
  public let bytes: Int
  public let total: Int
}

public enum DownloadFailure: Error { case limit, busy, changed }

/// One owner per profile directory. Partial files are never handed to a player. The
/// on-disk length is the resume offset, even if the process died during a write.
public actor OfflineStore {
  public static let audioLimit = 250_000_000
  private let directory: URL
  private let server: Server
  private let limit: Int
  private let chunk: Int
  private var busy = false
  private var retired = false
  private let fm = FileManager.default

  public init(directory: URL, server: Server, limit: Int = audioLimit, chunk: Int = 512 * 1024) {
    self.directory = directory
    self.server = server
    self.limit = max(0, limit)
    self.chunk = max(1, min(chunk, Self.audioLimit))
  }

  private struct Record: Codable {
    let call: OfflineCall
    let name: UUID
    let etag: String
    let size: Int
  }

  private struct Index: Codable {
    var records: [Record] = []
    var day: OfflineDay?
  }

  private var manifest: URL { directory.appendingPathComponent("index.json") }

  private func audio(_ record: Record) -> URL {
    directory.appendingPathComponent(record.name.uuidString + ".mp3")
  }

  private func read() throws -> Index {
    guard fm.fileExists(atPath: manifest.path) else { return Index() }
    return try JSONDecoder().decode(Index.self, from: Data(contentsOf: manifest))
  }

  private func exclude(_ path: URL) throws {
    #if canImport(Darwin)
      var url = path
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try url.setResourceValues(values)
    #endif
  }

  private func write(_ data: Data, to path: URL) throws {
    #if os(iOS)
      try data.write(to: path, options: [.atomic, .completeFileProtectionUnlessOpen])
    #else
      try data.write(to: path, options: .atomic)
    #endif
    try exclude(path)
  }

  private func save(_ index: Index) throws {
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    try exclude(directory)
    try write(JSONEncoder().encode(index), to: manifest)
  }

  private func checkWriter(_ viewer: Viewer) throws {
    guard !retired else { throw CancellationError() }
    guard viewer.server == server else { throw ViewerError.invalidRequest }
    try viewer.checkActive()
  }

  public func remember(_ day: Day, using viewer: Viewer) throws {
    try checkWriter(viewer)
    guard let summary = OfflineDay(day) else { return }
    var index = try read()
    index.day = summary
    try save(index)
  }

  public func summary() throws -> OfflineDay? { try read().day }

  private func file(_ record: Record) throws -> OfflineFile {
    let url = audio(record)
    let bytes =
      fm.fileExists(atPath: url.path)
      ? try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 : 0
    return OfflineFile(
      call: record.call, url: bytes == record.size && bytes > 0 ? url : nil,
      bytes: bytes, total: record.size)
  }

  public func files() throws -> [OfflineFile] { try read().records.map(file) }

  public func removeAll(retiring: Bool = false) throws {
    guard !busy else { throw DownloadFailure.busy }
    if fm.fileExists(atPath: directory.path) { try fm.removeItem(at: directory) }
    if retiring { retired = true }
  }

  /// A failed profile update may leave the profile in use, but does not restore deleted files.
  public func restoreWrites() { retired = false }

  private func discard(_ record: Record) throws {
    var index = try read()
    if fm.fileExists(atPath: audio(record).path) { try fm.removeItem(at: audio(record)) }
    index.records.removeAll { $0.name == record.name }
    try save(index)
  }

  /// Only an explicit download or resume invokes this. A full 200 after If-Range
  /// replaces the old representation; a mismatched 206 must never be appended.
  public func download(_ call: OfflineCall, using viewer: Viewer) async throws {
    try checkWriter(viewer)
    guard !busy else { throw DownloadFailure.busy }
    busy = true
    defer { busy = false }
    var record = try read().records.first { $0.call.id == call.id }
    var offset = try record.map { try file($0).bytes } ?? 0
    if let record, offset == record.size { return }
    let used = try files().reduce(0) { $0 + $1.bytes } - offset
    let available = limit - used
    guard available > 0 else { throw DownloadFailure.limit }
    while true {
      try Task.checkCancellation()
      let reply: AudioBytes
      do {
        let end = min(record?.size ?? available, offset + chunk) - 1
        guard end >= offset else { throw DownloadFailure.changed }
        reply = try await viewer.audio(call.id, range: .bytes(offset...end), ifRange: record?.etag)
      } catch let error as ViewerError {
        try checkWriter(viewer)
        switch error {
        case .rangeNotSatisfiable, .unexpectedReply, .http(401, _), .http(403, _), .http(404, _),
          .http(410, _):
          if let record { try discard(record) }
        default: break
        }
        throw error
      }
      try checkWriter(viewer)
      if let previous = record, reply.range == nil || previous.size != reply.size {
        try discard(previous)
        guard reply.range == nil else { throw DownloadFailure.changed }
        record = nil
        offset = 0
      }
      guard reply.size <= available else { throw DownloadFailure.limit }
      guard reply.size > 0 else { throw ViewerError.unexpectedReply }
      if reply.data.count < reply.size {
        let tag = reply.etag.utf8
        guard tag.count >= 2, tag.first == 34, tag.last == 34,
          tag.dropFirst().dropLast().allSatisfy({ $0 == 33 || (35...126).contains($0) })
        else { throw ViewerError.unexpectedReply }
      }
      let target = record ?? Record(call: call, name: UUID(), etag: reply.etag, size: reply.size)
      if record == nil {
        var index = try read()
        index.records.append(target)
        try save(index)
        record = target
      }
      if offset == 0 {
        try write(reply.data, to: audio(target))
      } else {
        let handle = try FileHandle(forWritingTo: audio(target))
        defer { try? handle.close() }
        guard try handle.seekToEnd() == UInt64(offset) else { throw DownloadFailure.changed }
        try handle.write(contentsOf: reply.data)
      }
      offset += reply.data.count
      if offset == reply.size { return }
    }
  }
}
