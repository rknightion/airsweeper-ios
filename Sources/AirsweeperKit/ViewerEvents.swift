import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

public enum ViewerEvent: Sendable, Equatable {
  case ready(unread: Int)
  case alert(unread: Int)
  case arrival
}

extension Viewer {
  func eventRequest() throws -> URLRequest {
    var request = URLRequest(url: try server.endpoint("/api/v1/events"))
    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
    return try authorised(request)
  }

  /// Read committed change hints until disconnected or cancelled. Reconnecting starts with ready.
  public func events(_ receive: @Sendable (ViewerEvent) async -> Void) async throws {
    let request = try eventRequest()
    let (stream, records) = AsyncThrowingStream<ViewerEvent, any Error>.makeStream(
      bufferingPolicy: .bufferingOldest(32))
    let configuration = URLSessionConfiguration.ephemeral
    // The viewer sends a heartbeat every 15 seconds.
    configuration.timeoutIntervalForRequest = request.timeoutInterval
    configuration.timeoutIntervalForResource = 600
    configuration.urlCache = nil
    configuration.httpShouldSetCookies = false
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    let session = URLSession(
      configuration: configuration, delegate: EventReader(records), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let unregister = try startStream(session.dataTask(with: request))
    defer { unregister() }
    do {
      for try await event in stream {
        try checkActive()
        await receive(event)
      }
      try checkActive()
    } catch let error as URLError where error.code == .cancelled {
      throw CancellationError()
    }
  }
}

/// URLSession supplies a serial delegate queue. Parser state is confined to that queue.
private final class EventReader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  let records: AsyncThrowingStream<ViewerEvent, any Error>.Continuation
  var parser = ViewerEventParser()

  init(_ records: AsyncThrowingStream<ViewerEvent, any Error>.Continuation) {
    self.records = records
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
  ) {
    guard let http = response as? HTTPURLResponse else {
      records.finish(throwing: ViewerError.unexpectedReply)
      completionHandler(.cancel)
      return
    }
    guard http.statusCode == 200 && http.mimeType == "text/event-stream" else {
      records.finish(throwing: ViewerError.http(http.statusCode, nil))
      completionHandler(.cancel)
      return
    }
    completionHandler(.allow)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    do {
      try parser.feed(data) { event in
        switch records.yield(event) {
        case .enqueued: break
        case .dropped: throw ViewerError.unexpectedReply
        case .terminated: throw CancellationError()
        @unknown default: throw ViewerError.unexpectedReply
        }
      }
    } catch {
      records.finish(throwing: error)
      dataTask.cancel()
    }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
  ) {
    records.finish(throwing: error)
  }
}

/// The viewer uses UTF-8 LF framing. Also accept CRLF and allow records to span chunks.
struct ViewerEventParser {
  private var line = Data()
  private var name = ""
  private var payload = Data()

  mutating func feed(_ bytes: Data, emit: (ViewerEvent) throws -> Void) throws {
    for byte in bytes {
      if byte == 10 {
        if line.last == 13 { line.removeLast() }
        defer { line.removeAll(keepingCapacity: true) }
        if line.isEmpty {
          if let event = record() { try emit(event) }
          name = ""
          payload.removeAll(keepingCapacity: true)
        } else if line.starts(with: "event:".utf8) {
          name = String(decoding: value(after: 6), as: UTF8.self)
        } else if line.starts(with: "data:".utf8) {
          if !payload.isEmpty { payload.append(10) }
          payload.append(contentsOf: value(after: 5))
          guard payload.count <= 64 * 1024 else { throw ViewerError.unexpectedReply }
        }
      } else {
        guard line.count < 64 * 1024 else { throw ViewerError.unexpectedReply }
        line.append(byte)
      }
    }
  }

  private func value(after length: Int) -> Data.SubSequence {
    let value = line.dropFirst(length)
    return value.first == 32 ? value.dropFirst() : value
  }

  private func record() -> ViewerEvent? {
    if name == "arrival" { return .arrival }
    guard name == "alert" || name == "ready" else { return nil }
    struct Badge: Decodable { let unread: Int }
    guard let badge = try? Viewer.decode(payload) as Badge, badge.unread >= 0 else { return nil }
    return name == "ready" ? .ready(unread: badge.unread) : .alert(unread: badge.unread)
  }
}
