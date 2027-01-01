import AirsweeperKit
import Foundation
import Observation

@MainActor @Observable final class ListLifecycle {
  enum Action {
    case refresh(ItemRef?, keepPosition: Bool = true)
    case next
  }
  struct Snapshot: Equatable {
    let id = UUID()
    let marker: String
  }
  struct Restore: Equatable {
    let id = UUID()
    let row: ItemRef
  }

  private(set) var page: ResultsList?
  private(set) var loading = false
  private(set) var continuing = false
  private(set) var stopped = false
  private(set) var error: ViewerError?
  private(set) var updateRequired: ViewerUpdateRequired?
  private(set) var needsRestart = false
  private(set) var action: Action = .refresh(nil)
  private(set) var snapshot: Snapshot?
  private(set) var restore: Restore?
  private(set) var count: AirsweeperKit.Count?
  private(set) var counting = false
  private(set) var arrivals: AirsweeperKit.Count?
  private var loadID = UUID()
  private var pageTokens = Set<String>()
  private var countTokens = Set<String>()
  private var countFinished = false

  func stop() {
    loadID = UUID()
    loading = false
    continuing = false
    stopped = true
  }

  func load(_ action: Action, query: Search, scope: Scope, viewer: Viewer) async {
    let id = UUID()
    loadID = id
    self.action = action
    loading = true
    continuing = false
    stopped = false
    error = nil
    updateRequired = nil
    needsRestart = false
    defer {
      if loadID == id {
        loading = false
        continuing = false
      }
    }
    let anchor: ItemRef?
    var replacing: Bool
    var start: ResultsList
    var tokens: Set<String>
    let oldRows: [ResultsList.Row]
    // Don't walk the whole catalogue if the row has disappeared. Look a little beyond the old depth.
    let restorePages = pageTokens.count + 2
    switch action {
    case .refresh(let row, let keepPosition):
      anchor = keepPosition ? row : nil
      oldRows = keepPosition ? page?.rows ?? [] : []
      replacing = true
      start = ResultsList(query, scope: scope)
      tokens = []
    case .next:
      guard let page, page.after != nil else { return }
      anchor = nil
      oldRows = []
      replacing = false
      start = page
      tokens = pageTokens
      continuing = page.rows.isEmpty
    }
    do {
      while !Task.isCancelled && loadID == id {
        let next = try await start.next(using: viewer)
        guard !Task.isCancelled && loadID == id else { return }
        if let cursor = next.after, !tokens.insert(cursor).inserted {
          needsRestart = true
          error = .unexpectedReply
          return
        }
        let found = anchor.map { id in next.rows.contains { $0.id == id } } ?? true
        // Keep both the anchor and its loaded neighbours. Finding the anchor alone may leave
        // too little content for List to keep the previous offset, clamping it upwards.
        let restoring =
          replacing && (!found || next.rows.count < oldRows.count)
          && tokens.count < restorePages && next.after != nil
        if !restoring {
          if replacing {
            restore = nil
            if let anchor, let row = nearest(to: anchor, old: oldRows, new: next.rows) {
              let headerChanged =
                page?.notes != next.notes || page?.indexing != next.indexing
                || (arrivals?.count ?? 0) > 0
              let preceding = oldRows.prefix { $0.id != row }.map(\.id)
              // A native List keeps its offset for stable rows. Realigning that case jumps.
              if headerChanged || preceding != next.rows.prefix(while: { $0.id != row }).map(\.id) {
                restore = Restore(row: row)
              }
            }
            if let marker = next.marker { snapshot = Snapshot(marker: marker) }
            count = nil
            countTokens = []
            countFinished = false
            counting = false
            arrivals = nil
            replacing = false
          }
          page = next
          pageTokens = tokens
        }
        guard next.after != nil, restoring || next.rows.count == start.rows.count else { return }
        continuing = true
        start = next
        // Yield time to render the progress row and avoid a tight request loop on empty slices.
        try await Task.sleep(for: .milliseconds(150))
      }
    } catch {
      guard loadID == id, !Task.isCancelled, !(error is CancellationError) else { return }
      if let update = error as? ViewerUpdateRequired {
        updateRequired = update
        return
      }
      self.error = error as? ViewerError ?? .unexpectedReply
      if case .http(_, let problem?) = self.error { needsRestart = problem.needsFreshPage }
    }
  }

  private func nearest(
    to id: ItemRef, old: [ResultsList.Row], new: [ResultsList.Row]
  ) -> ItemRef? {
    let present = Set(new.map(\.id))
    if present.contains(id) { return id }
    guard let index = old.firstIndex(where: { $0.id == id }) else { return nil }
    return old[index...].first { present.contains($0.id) }?.id
      ?? old[..<index].last { present.contains($0.id) }?.id
  }

  func countMatches(_ snapshot: Snapshot, query: Search, scope: Scope, viewer: Viewer) async {
    guard self.snapshot == snapshot && !countFinished && !Task.isCancelled else { return }
    counting = true
    defer { if self.snapshot == snapshot { counting = false } }
    let (search, kind) = countedQuery(query, scope: scope)
    do {
      while !Task.isCancelled && self.snapshot == snapshot {
        let result = try await viewer.count(
          search, in: kind, marker: snapshot.marker, after: count?.after)
        guard !Task.isCancelled && self.snapshot == snapshot else { return }
        count = result
        guard result.state == "working", let cursor = result.after,
          countTokens.insert(cursor).inserted
        else {
          countFinished = true
          return
        }
        try await Task.sleep(for: .milliseconds(150))
      }
    } catch {
      // An old viewer need not provide the count endpoint. Keep the loaded-row tally.
    }
  }

  func watchArrivals(
    _ snapshot: Snapshot, query: Search, scope: Scope, viewer: Viewer, streamConnected: Bool
  ) async {
    let (search, kind) = countedQuery(query, scope: scope)
    let pollInterval = Duration.seconds(45)
    while !Task.isCancelled && self.snapshot == snapshot {
      let delay: Duration
      do {
        let result = try await viewer.arrivals(search, in: kind, since: snapshot.marker)
        guard !Task.isCancelled && self.snapshot == snapshot else { return }
        arrivals = result
        if streamConnected { return }
        delay = pollInterval
      } catch {
        // Retry a failed read even on a healthy stream: there may not be another arrival hint.
        #if DEBUG
          delay = ListLifecycleFixture.arrivalRetryDelay ?? pollInterval
        #else
          delay = pollInterval
        #endif
      }
      do { try await Task.sleep(for: delay) } catch { return }
    }
  }

  private func countedQuery(_ query: Search, scope: Scope) -> (Search, ListKind) {
    var search = query
    if scope == .calls { search.filter.kinds = [.call] }
    return (search, scope == .conversations ? .conversations : .search)
  }
}
