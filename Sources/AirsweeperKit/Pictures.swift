import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

extension Viewer {
  /// Read the viewer's re-encoded PNG. A missing picture or an older viewer's missing route is nil.
  public func picture(_ id: ItemRef) async throws -> Data? {
    _ = try id.path()
    guard id.key.utf8.count == 64 else { throw ViewerError.invalidRequest }
    let url = try server.endpoint("/api/v1/pictures/\(id.recording)/\(id.key)/image")
    var request = URLRequest(url: url)
    request.setValue("image/png", forHTTPHeaderField: "Accept")
    do {
      let (data, response) = try await send(request)
      let media = response.mimeType?.lowercased()
      // The viewer bounds both the encoded file and the decoded raster. Check those same limits
      // before passing bytes from even a misconfigured viewer to the platform image decoder.
      guard media == "image/png", (33...(16 << 20)).contains(data.count),
        data.prefix(16).elementsEqual([
          137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
        ])
      else { throw ViewerError.unexpectedReply }
      let width = data.dropFirst(16).prefix(4).reduce(0) { $0 * 256 + Int($1) }
      let height = data.dropFirst(20).prefix(4).reduce(0) { $0 * 256 + Int($1) }
      guard (1...8192).contains(width), (1...8192).contains(height), width * height <= 8_000_000
      else { throw ViewerError.unexpectedReply }
      return data
    } catch ViewerError.http(404, _) {
      return nil
    }
  }
}
