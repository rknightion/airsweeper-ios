import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

public enum AudioCopy: String, Sendable { case original, cleaned }

public struct AudioState: Decodable, Sendable {
  public let original, cleaned: Copy

  public struct Copy: Decodable, Sendable {
    public let state: String
    public let bytes: Int?
    public let etag: String?
    public let checked, retry: Bool?
    public let message: String?
    public var available: Bool { state == "available" }
  }
}

/// A single HTTP byte range. Both ends of a closed range are included.
public enum ByteRange: Sendable {
  case bytes(ClosedRange<Int>)
  case from(Int)
  case suffix(Int)

  var header: String {
    get throws {
      switch self {
      case .bytes(let span) where span.lowerBound >= 0:
        return "bytes=\(span.lowerBound)-\(span.upperBound)"
      case .from(let offset) where offset >= 0: return "bytes=\(offset)-"
      case .suffix(let count) where count > 0: return "bytes=-\(count)"
      default: throw ViewerError.invalidRequest
      }
    }
  }

  func span(size: Int) throws -> ClosedRange<Int> {
    guard size > 0 else { throw ViewerError.unexpectedReply }
    switch self {
    case .bytes(let span) where span.lowerBound < size:
      return span.lowerBound...min(span.upperBound, size - 1)
    case .from(let offset) where offset < size: return offset...(size - 1)
    case .suffix(let count): return max(0, size - count)...(size - 1)
    default: throw ViewerError.unexpectedReply
    }
  }
}

/// A nil range is a full replacement, including a 200 reply to a conditional resume.
public struct AudioBytes: Sendable {
  public let data: Data
  public let etag: String
  public let size: Int
  public let range: ClosedRange<Int>?
}

extension Viewer {
  public func audioState(_ id: ItemRef) async throws -> AudioState {
    try await json(id.path("/audio/state"), ["recording": id.recording])
  }

  /// Give this URL to a streaming player after checking the chosen copy is available.
  public func audioURL(_ id: ItemRef, copy: AudioCopy = .original) throws -> URL {
    try server.endpoint(id.path("/audio"), ["recording": id.recording, "copy": copy.rawValue])
  }

  /// Fetch an MP3 or verify a single range. Keep the quoted ETag unchanged for the next request.
  public func audio(
    _ id: ItemRef, copy: AudioCopy = .original, range: ByteRange? = nil,
    ifRange: String? = nil
  ) async throws -> AudioBytes {
    var request = URLRequest(url: try audioURL(id, copy: copy))
    request.setValue(try range?.header, forHTTPHeaderField: "Range")
    if let ifRange {
      guard range != nil, !ifRange.contains(where: \.isNewline) else {
        throw ViewerError.invalidRequest
      }
      request.setValue(ifRange, forHTTPHeaderField: "If-Range")
    }
    let (data, response) = try await send(request)
    guard let etag = response.value(forHTTPHeaderField: "ETag"), response.mimeType == "audio/mpeg",
      let length = response.value(forHTTPHeaderField: "Content-Length"), Int(length) == data.count
    else { throw ViewerError.unexpectedReply }
    if response.statusCode == 200 {
      return AudioBytes(data: data, etag: etag, size: data.count, range: nil)
    }
    guard response.statusCode == 206, let range, ifRange == nil || ifRange == etag,
      let header = response.value(forHTTPHeaderField: "Content-Range"),
      let total = header.split(separator: "/").last, let size = Int(total)
    else { throw ViewerError.unexpectedReply }
    let span = try range.span(size: size)
    guard header == "bytes \(span.lowerBound)-\(span.upperBound)/\(size)", data.count == span.count
    else { throw ViewerError.unexpectedReply }
    return AudioBytes(data: data, etag: etag, size: size, range: span)
  }
}

/// A finite snapshot of the selected calls. Recheck each copy before starting a stream.
public struct Playback: Sendable {
  public struct Track: Sendable {
    public let id: ItemRef
    public let url: URL
    public let index: Int
  }
  public let items: [ItemRef]
  public let copy: AudioCopy

  public init(_ items: [ItemRef], copy: AudioCopy = .original) {
    self.items = items
    self.copy = copy
  }

  public func next(from index: Int, using viewer: Viewer) async throws -> Track? {
    guard items.indices.contains(index) else { return nil }
    for i in index..<items.count {
      let state = try await viewer.audioState(items[i])
      if state[copy].available {
        return Track(id: items[i], url: try viewer.audioURL(items[i], copy: copy), index: i)
      }
    }
    return nil
  }
}
