import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// The root of one viewer, shared by JSON requests, the write Origin and AVPlayer.
public struct Server: Sendable, Hashable {
  public let url: URL

  public init(_ address: String) throws {
    let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard var parts = URLComponents(string: text, encodingInvalidCharacters: false),
      let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
      let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
      parts.query == nil, parts.fragment == nil, ["", "/"].contains(parts.path),
      !text.trimmingCharacters(in: CharacterSet(charactersIn: "/")).hasSuffix(":"),
      (1...65535).contains(parts.port ?? 80)
    else { throw ViewerError.invalidServer }
    // Foundation omits a default port in Host. The viewer compares that header with Origin.
    if parts.port == (scheme == "https" ? 443 : 80) { parts.port = nil }
    parts.scheme = scheme
    parts.host = host.lowercased()
    parts.path = ""
    guard let url = parts.url else { throw ViewerError.invalidServer }
    self.url = url
  }

  func endpoint(_ path: String, _ parameters: [String: String?] = [:]) throws -> URL {
    guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
      throw ViewerError.invalidServer
    }
    parts.path = path
    let items = parameters.compactMap { key, value in
      value.map { URLQueryItem(name: key, value: $0) }
    }
    if !items.isEmpty {
      parts.queryItems = items.sorted { $0.name < $1.name }
      // The viewer decodes application/x-www-form-urlencoded queries.
      parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(
        of: "+", with: "%2B")
    }
    guard let result = parts.url else { throw ViewerError.invalidRequest }
    return result
  }
}

/// The server can point to a bad query term, suggest dates or return both sides of an edit.
public struct Problem: Decodable, Sendable, Equatable {
  public let code: String
  public let message: String
  public let retry: Bool
  public let at: [Int]?
  public let suggest: Dates?
  public let current: Value?
  public let yours: Value?

  public struct Dates: Decodable, Sendable, Equatable {
    public let from, to: Date
  }

  public var needsFreshPage: Bool { code == "list_expired" || code == "other_search" }

  enum CodingKeys: CodingKey { case code, message, retry, at, suggest, current, yours }

  public init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    code = try fields.decode(String.self, forKey: .code)
    message = try fields.decode(String.self, forKey: .message)
    retry = try fields.decode(Bool.self, forKey: .retry)
    at = try fields.decodeIfPresent([Int].self, forKey: .at)
    suggest = try fields.decodeIfPresent(Dates.self, forKey: .suggest)
    // Null means a removal. Absent means there was no comparison.
    current = fields.contains(.current) ? try fields.decode(Value.self, forKey: .current) : nil
    yours = fields.contains(.yours) ? try fields.decode(Value.self, forKey: .yours) : nil
  }
}

public enum ViewerError: LocalizedError, Sendable, Equatable {
  case invalidServer, invalidRequest, unexpectedReply, offline, timedOut, writeUnconfirmed
  case network(URLError.Code)
  case invalidToken
  case http(Int, Problem?)
  case rangeNotSatisfiable(size: Int?)
  case several([ItemRef])
  case conversationChanged

  public var errorDescription: String? {
    switch self {
    case .invalidServer:
      "Enter the viewer’s HTTP or HTTPS address, including its port if needed. Leave out page paths and login details."
    case .invalidRequest: "Check the item identifier, filter or byte range."
    case .unexpectedReply:
      "The viewer sent an unexpected reply. Check the server address and API version."
    case .offline:
      "Cannot reach the viewer. Check your Wi-Fi, local network permission and server address."
    case .timedOut: "The viewer took too long. Try again or narrow the search."
    case .writeUnconfirmed: "The change may have been saved. Check the history before trying again."
    case .invalidToken: "Enter the access token without spaces or line breaks."
    case .network(.appTransportSecurityRequiresSecureConnection):
      "The phone blocked this plain HTTP address. Use the viewer’s HTTPS address instead."
    case .network(let code): URLError(code).localizedDescription
    case .http(401, _): "Check the access token for this viewer in Server settings."
    case .http(let status, let problem): problem?.message ?? "Viewer returned HTTP \(status)."
    case .rangeNotSatisfiable: "That part of the audio no longer exists. Check the size again."
    case .conversationChanged: "The viewer regrouped these calls. Reload the conversation."
    case .several: "Choose which recording to open."
    }
  }
}

/// Keep search terms and changes on the selected origin.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

/// The lock serialises closing and taking a reference for a new request.
private final class Connection: @unchecked Sendable {
  private let lock = NSLock()
  private var session: URLSession?
  private var streams: [ObjectIdentifier: URLSessionDataTask] = [:]

  init() {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForResource = 120
    configuration.urlCache = nil
    configuration.httpShouldSetCookies = false
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
  }

  func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
    guard let active = lock.withLock({ session }) else { throw CancellationError() }
    return try await active.data(for: request)
  }

  var closed: Bool { lock.withLock { session == nil } }

  // Each event stream has a private parser delegate and session. Register its task before
  // starting so a concurrent profile change either prevents it or cancels it.
  func start(_ task: URLSessionDataTask) throws -> @Sendable () -> Void {
    let id = ObjectIdentifier(task)
    try lock.withLock {
      guard session != nil else { throw CancellationError() }
      streams[id] = task
      task.resume()
    }
    return { [self] in lock.withLock { streams[id] = nil } }
  }

  func close() {
    lock.withLock {
      session?.invalidateAndCancel()
      session = nil
      for stream in streams.values { stream.cancel() }
      streams.removeAll()
    }
  }

  deinit { close() }
}

/// Cancellable, uncached requests. Callers decide when to retry and whether a write needs reconciliation.
public struct Viewer: Sendable {
  public let server: Server
  typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
  private let transport: Transport

  private let connection: Connection?
  private let token: String?
  public var requiresToken: Bool { token != nil }

  public init(server: Server, token: String? = nil) {
    let connection = Connection()
    self.server = server
    self.token = token
    self.connection = connection
    transport = { request in try await connection.send(request) }
  }

  /// Cancel outstanding requests on every copy when a profile changes.
  public func close() { connection?.close() }

  /// Do not present a result prepared for a profile which has since been replaced.
  public func checkActive() throws {
    try Task.checkCancellation()
    if connection?.closed == true { throw CancellationError() }
  }

  func startStream(_ task: URLSessionDataTask) throws -> @Sendable () -> Void {
    // An injected transport must never escape to the network.
    guard let connection else { throw ViewerError.invalidRequest }
    return try connection.start(task)
  }

  init(server: Server, token: String? = nil, transport: @escaping Transport) {
    self.server = server
    self.token = token
    self.transport = transport
    connection = nil
  }

  /// Check the search database before accepting a new address.
  public func checkConnection() async throws {
    struct Ready: Decodable { let status: String }
    let reply: Ready = try await json("/readyz")
    guard reply.status == "ready" else { throw ViewerError.unexpectedReply }
  }

  static func decode<T: Decodable>(_ data: Data) throws -> T {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    decoder.dateDecodingStrategy = .custom { decoder in
      let value = try decoder.singleValueContainer().decode(String.self)
      if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value) {
        return date
      }
      return try Date.ISO8601FormatStyle().parse(value)
    }
    return try decoder.decode(T.self, from: data)
  }

  func json<T: Decodable>(
    _ path: String, _ query: [String: String?] = [:], body: Data? = nil, idempotencyKey: UUID? = nil
  )
    async throws -> T
  {
    var request = URLRequest(url: try server.endpoint(path, query))
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if let body {
      request.httpMethod = "POST"
      request.httpBody = body
      request.setValue(idempotencyKey?.uuidString, forHTTPHeaderField: "Idempotency-Key")
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.setValue(server.url.absoluteString, forHTTPHeaderField: "Origin")
    }
    let (data, _) = try await send(request, editing: idempotencyKey != nil)
    do { return try Self.decode(data) } catch {
      throw idempotencyKey == nil ? ViewerError.unexpectedReply : ViewerError.writeUnconfirmed
    }
  }

  func authorised(_ request: URLRequest) throws -> URLRequest {
    try checkActive()
    var request = request
    guard let url = request.url, url.scheme == server.url.scheme, url.host == server.url.host,
      url.port == server.url.port, url.user == nil, url.password == nil
    else { throw ViewerError.invalidRequest }
    if let token {
      guard !token.isEmpty, token.utf8.allSatisfy({ (33...126).contains($0) }) else {
        throw ViewerError.invalidToken
      }
      request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    }
    switch url.path {
    case "/readyz": request.timeoutInterval = 12
    case "/api/v1/events": request.timeoutInterval = 40
    default: request.timeoutInterval = 45
    }
    return request
  }

  func send(_ request: URLRequest, editing: Bool = false) async throws -> (Data, HTTPURLResponse) {
    let request = try authorised(request)
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await transport(request)
      try checkActive()
    } catch {
      if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled
      {
        throw CancellationError()
      }
      if editing { throw ViewerError.writeUnconfirmed }
      let code = (error as? URLError)?.code ?? .unknown
      switch code {
      case .timedOut: throw ViewerError.timedOut
      case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
        .dnsLookupFailed:
        throw ViewerError.offline
      default: throw ViewerError.network(code)
      }
    }
    guard let http = response as? HTTPURLResponse else { throw ViewerError.unexpectedReply }
    guard (200...299).contains(http.statusCode) else {
      if http.statusCode == 416 {
        let header = http.value(forHTTPHeaderField: "Content-Range") ?? ""
        let size = header.hasPrefix("bytes */") ? Int(header.dropFirst(8)) : nil
        throw ViewerError.rangeNotSatisfiable(size: size)
      }
      struct Envelope: Decodable { let error: Problem }
      let problem: Envelope? = try? Self.decode(data)
      throw ViewerError.http(http.statusCode, problem?.error)
    }
    return (data, http)
  }
}
