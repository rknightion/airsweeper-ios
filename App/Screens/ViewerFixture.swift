#if DEBUG
  @testable import AirsweeperKit
  import Foundation
  #if canImport(FoundationNetworking)
    import FoundationNetworking
  #endif

  /// The test host and UI runner opt in independently. Never fall back to the network.
  enum ViewerFixture: String, CaseIterable {
    case light, dark, largest

    static var selected: Self? {
      // An explicit UI style takes precedence over the scheme's default -fixture-light.
      let arguments = ProcessInfo.processInfo.arguments
      return allCases.last { arguments.contains("-fixture-\($0.rawValue)") }
    }

    static let server = try! Server("https://fixture.invalid")
    static let viewer = Viewer(server: server) { request in
      if let editReply = try await ItemEditFixture.reply(to: request) { return editReply }
      guard let url = request.url, request.httpMethod == "GET",
        let response = HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
      else { throw ViewerError.invalidRequest }
      if let reply = try guideResponse(for: url) { return reply }
      if let reply = try await ListLifecycleFixture.shared.reply(to: url) { return reply }
      if let reply = FilterFixture.response(to: url) { return reply }
      if let reply = await ConversationFixture.response(for: url) {
        return (Data(reply.utf8), response)
      }
      if let reply = try await DownloadFixture.day.reply(for: url) { return (reply, response) }
      if let reply = try MessagesDataFixture.reply(for: url) {
        return (Data(reply.utf8), response)
      }
      let reply: String
      switch url.path {
      case "/readyz": reply = #"{"status":"ready"}"#
      case "/api/v1/search", "/api/v1/calls/conversations": reply = try orderReply(url)
      case "/api/v1/day":
        reply = """
          {"date":"2025-01-02","calendar":[],"from":"2025-01-02T00:00:00Z",
           "to":"2025-01-03T00:00:00Z","loading":false,"history":0,"state":"empty"}
          """
      case "/api/v1/alerts": reply = #"{"alerts":[],"loading":false,"writable":false}"#
      case "/api/v1/alerts/count": reply = #"{"unread":0}"#
      case "/api/v1/search/arrivals": reply = #"{"count":0,"state":"exact"}"#
      default: throw ViewerError.invalidRequest
      }
      return (Data(reply.utf8), response)
    }
  }
#endif
