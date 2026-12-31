import Foundation
import Testing

@testable import AirsweeperKit

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@Test func authorisedDataAndAudio() async throws {
  let credential = UUID().uuidString
  let viewer = Viewer(server: try Server(origin), token: credential) { request in
    let authorised = request.value(forHTTPHeaderField: "Authorization") == "Bearer " + credential
    #expect(authorised)
    let privateURL = request.url?.absoluteString.contains(credential) == false
    #expect(privateURL)
    if request.url?.path == "/readyz" {
      #expect(request.timeoutInterval == 12)
      return try reply(request, #"{"status":"ready"}"#)
    }
    #expect(request.timeoutInterval > 12)
    return try reply(
      request, "mp3",
      headers: ["Content-Type": "audio/mpeg", "Content-Length": "3", "ETag": "sample"])
  }
  try await viewer.checkConnection()
  let result = try await viewer.audio(location)
  #expect(result.size == 3)
}

@Test func originBoundary() async throws {
  let viewer = Viewer(server: try Server(origin), token: UUID().uuidString) { _ in
    Issue.record("Unexpected request outside profile")
    throw URLError(.badURL)
  }
  for address in [
    "https://viewer.invalid:8000", "http://other.invalid:8000", "http://viewer.invalid:8001",
  ] {
    let url = try #require(URL(string: address))
    await #expect(throws: ViewerError.invalidRequest) {
      _ = try await viewer.send(URLRequest(url: url))
    }
  }
  let malformed = Viewer(server: try Server(origin), token: "\n") { _ in
    Issue.record("Invalid header reached transport")
    throw URLError(.badURL)
  }
  await #expect(throws: ViewerError.invalidToken) { try await malformed.checkConnection() }
}

@Test func legacyViewerNeedsNoCredential() async throws {
  let viewer = Viewer(server: try Server(origin)) { request in
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    return try reply(request, #"{"status":"ready"}"#)
  }
  try await viewer.checkConnection()
}
