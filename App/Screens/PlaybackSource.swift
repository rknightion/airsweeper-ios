import AVFoundation
import AirsweeperKit
import Foundation
import UniformTypeIdentifiers

/// Keep this with the player item. AVFoundation only sees an opaque in-memory MP3 for
/// protected streams. It cannot forward a credential or follow an authenticated redirect.
@MainActor final class PlaybackSource {
  let item: AVPlayerItem
  private let bytes: MemoryAudio?

  private static func localItem(_ url: URL) throws -> AVPlayerItem {
    guard url.isFileURL, (url.host ?? "").isEmpty else { throw ViewerError.invalidRequest }
    return AVPlayerItem(url: url)
  }

  init(localURL: URL) throws {
    bytes = nil
    item = try Self.localItem(localURL)
  }

  init(_ track: Playback.Track, viewer: Viewer, localURL: URL? = nil) async throws {
    try viewer.checkActive()
    if let localURL {
      bytes = nil
      item = try Self.localItem(localURL)
      return
    }
    guard viewer.requiresToken else {
      bytes = nil
      item = AVPlayerItem(url: track.url)
      return
    }
    let audio = try await viewer.audio(track.id, copy: track.copy)
    try viewer.checkActive()
    guard let url = URL(string: "airsweeper-audio://local/\(UUID().uuidString).mp3") else {
      throw ViewerError.invalidRequest
    }
    let asset = AVURLAsset(url: url)
    let loader = MemoryAudio(audio.data)
    asset.resourceLoader.setDelegate(loader, queue: DispatchQueue(label: "Airsweeper.audio"))
    bytes = loader
    item = AVPlayerItem(asset: asset)
  }
}

private final class MemoryAudio: NSObject, AVAssetResourceLoaderDelegate {
  let data: Data
  init(_ data: Data) { self.data = data }

  func resourceLoader(
    _ resourceLoader: AVAssetResourceLoader,
    shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest
  ) -> Bool {
    if let info = request.contentInformationRequest {
      info.contentType = UTType.mp3.identifier
      info.contentLength = Int64(data.count)
      info.isByteRangeAccessSupported = true
    }
    if let range = request.dataRequest {
      guard let start = Int(exactly: range.currentOffset), (0...data.count).contains(start),
        range.requestedLength >= 0
      else { return false }
      let available = data.count - start
      let length =
        range.requestsAllDataToEndOfResource ? available : min(available, range.requestedLength)
      range.respond(with: data.subdata(in: start..<(start + length)))
    }
    request.finishLoading()
    return true
  }
}
