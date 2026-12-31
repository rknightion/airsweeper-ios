import AirsweeperKit
import CryptoKit
import SwiftUI

/// Scope by the opaque profile identifier AND origin. Neither is a filename.
func downloadDirectory(server: Server, profile: UUID) -> URL {
  let scope = profile.uuidString + ":" + server.url.absoluteString
  let digest = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
  return URL.applicationSupportDirectory.appending(path: "Downloads").appending(path: digest)
}

/// Keep one writer for each directory, even when SwiftUI replaces the active Library.
@MainActor final class ProfileDownloads {
  static let shared = ProfileDownloads()
  private var stores: [URL: OfflineStore] = [:]

  func store(for server: Server, profile: UUID) -> OfflineStore {
    let folder = downloadDirectory(server: server, profile: profile)
    if let existing = stores[folder] { return existing }
    let created = OfflineStore(directory: folder, server: server)
    stores[folder] = created
    return created
  }
}

enum DownloadRequest {
  case calls([OfflineCall])
  case conversation(ConversationWindow)

  static func firstCalls(_ rows: [ResultsList.Row]) -> [OfflineCall] {
    Array(
      rows.lazy.compactMap { row -> OfflineCall? in
        guard case .item(let hit) = row else { return nil }
        return OfflineCall(hit: hit)
      }.prefix(10))
  }

  func resolve(using viewer: Viewer) async throws -> [OfflineCall] {
    switch self {
    case .calls(let calls): return calls
    case .conversation(var window):
      while window.earlier > 0 || window.later > 0 {
        try Task.checkCancellation()
        window = try await window.load(window.earlier > 0 ? .before : .after, using: viewer)
      }
      return window.lines.compactMap { line in
        guard let id = line.playableID, let selected = line.receptions.first(where: { $0.id == id })
        else { return nil }
        return OfflineCall(call: selected.call)
      }
    }
  }
}

struct DownloadLink: View {
  let title: String
  var request: DownloadRequest? = nil
  @Environment(Library.self) private var library
  @Environment(CallPlayer.self) private var player

  private var selection: DownloadRequest? {
    #if DEBUG
      if ViewerFixture.selected != nil, ProcessInfo.processInfo.arguments.contains("-offline") {
        return .calls([DownloadFixture.call])
      }
    #endif
    return request
  }

  var body: some View {
    NavigationLink {
      DownloadsView(store: library.downloads, request: selection) {
        player.startOffline($0, history: library.listening)
      }
    } label: {
      Text(title).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct OfflineSummary: View {
  let store: OfflineStore
  @State private var day: OfflineDay?

  var body: some View {
    Section {
      if let day {
        Text("Old Day summary · \(day.date)").font(.headline)
        Text("Saved \(day.saved.formatted()). Counts may have changed.")
        LabeledContent("Recordings", value: day.recordings.formatted())
        LabeledContent("Incomplete", value: day.incomplete.formatted())
        LabeledContent("Time covered", value: Duration.seconds(day.seconds).formatted())
        LabeledContent("Calls", value: day.calls.formatted())
        LabeledContent("Messages", value: day.messages.formatted())
        LabeledContent("Signals", value: day.signals.formatted())
        LabeledContent("Frames", value: day.frames.formatted())
        LabeledContent("Positions", value: day.positions.formatted())
      } else {
        Text("No Day summary saved.")
      }
    }.task { day = try? await store.summary() }
  }
}

/// Opening the screen only reads the index. Requests (including conversation
/// pagination) start on a separate tap and cancel on leaving the screen.
struct DownloadsView: View {
  let store: OfflineStore
  let request: DownloadRequest?
  let play: ([OfflineFile]) -> Void
  @Environment(Library.self) private var library
  @Environment(CallPlayer.self) private var player
  @State private var files: [OfflineFile] = []
  @State private var selection: [ItemRef] = []
  @State private var job: Task<Void, Never>?
  @State private var progress = ""
  @State private var message = ""
  @State private var confirm = false
  @State private var revision = UUID()

  private var ready: [OfflineFile] { files.filter { $0.url != nil } }
  private var ordered: [OfflineFile] {
    let lookup = Dictionary(ready.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return selection.compactMap { lookup[$0] }
  }
  private var used: String {
    ByteCountFormatter.string(
      fromByteCount: Int64(files.reduce(0) { $0 + $1.bytes }), countStyle: .file)
  }

  var body: some View {
    List {
      Section {
        if let job {
          Text(progress)
          Button("Pause downloads") { job.cancel() }
        } else if let request {
          Button("Download now", systemImage: "arrow.down.circle") { begin(request) }
        }
        if !message.isEmpty { Text(message) }
        Text(
          "\(used) of 250 MB for this server. Stay here while downloading. Saved details may be out of date."
        )
        if ordered.count > 1 {
          Button("Play selection offline", systemImage: "play.fill") { play(ordered) }
        }
        if ready.count > 1 {
          Button("Play all offline", systemImage: "play.fill") { play(ready) }
        }
        Button {
          confirm = true
        } label: {
          Text("Remove all downloads and Day summary")
            .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(job != nil)
      }
      ForEach(files) { file in
        Section {
          VStack(alignment: .leading) {
            Text(file.call.type).font(.headline)
            Text(file.call.time)
            Text(file.call.frequency)
            Text(file.call.length)
          }.accessibilityElement(children: .combine).privacySensitive()
          if file.url != nil {
            if player.current == file.id { Text("Current call") }
            Button("Play offline", systemImage: "play.fill") { play([file]) }
              .accessibilityHint(file.call.time)
          } else {
            ProgressView(value: Double(file.bytes), total: Double(file.total))
            Button("Resume download") { begin(.calls([file.call])) }
              .disabled(job != nil).accessibilityHint(file.call.time)
          }
        }
      }
      OfflineSummary(store: store).id(revision)
    }
    .modifier(EditControlTint())
    .multilineTextAlignment(.leading)
    .navigationTitle("Downloads")
    .navigationBarTitleDisplayMode(.inline)
    .task { await refresh() }
    .onDisappear { job?.cancel() }
    .confirmationDialog("Remove this server’s offline files?", isPresented: $confirm) {
      Button("Remove all", role: .destructive) {
        player.stop()
        job = Task {
          defer { job = nil }
          do {
            try await store.removeAll()
            selection = []
            message = "Downloads removed."
            revision = UUID()
          } catch { message = "Could not remove downloads. Try again." }
          await refresh()
        }
      }
    }
  }

  private func refresh() async {
    do { files = try await store.files() } catch {
      message = "Could not read downloads. Unlock the phone and try again."
    }
  }

  private func begin(_ request: DownloadRequest) {
    guard job == nil else { return }
    message = ""
    progress = "Checking calls…"
    job = Task {
      defer { job = nil }
      do {
        let calls = try await request.resolve(using: library.viewer)
        selection = calls.map(\.id)
        var unavailable = 0
        for (index, call) in calls.enumerated() {
          try Task.checkCancellation()
          progress = "Downloading \(index + 1) of \(calls.count)"
          do {
            try await store.download(call, using: library.downloadViewer)
          } catch ViewerError.http(404, _), ViewerError.http(410, _) {
            unavailable += 1
          }
          await refresh()
        }
        message = "\(calls.count - unavailable) ready offline. \(unavailable) unavailable."
      } catch is CancellationError { message = "Paused. Resume to continue." } catch DownloadFailure
        .limit
      { message = "Not enough space. Remove downloads and try again." } catch ViewerError.http(
        401, _), ViewerError.http(403, _)
      { message = "Download refused. Check server access." } catch {
        message = "Download interrupted or audio changed. Try again."
      }
      await refresh()
    }
  }
}
