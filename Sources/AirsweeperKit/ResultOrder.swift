import Foundation

public enum ResultOrder: String, Sendable, CaseIterable {
  case newest, oldest, longest, shortest, strongest, frequency
  case mostCalls = "most_calls"

  public var title: String { self == .mostCalls ? "Most calls" : rawValue.capitalized }

  public static func choices(in list: ListKind) -> [Self] {
    allCases.filter { order in
      switch order {
      case .strongest, .frequency: list == .search
      case .mostCalls: list == .conversations
      default: true
      }
    }
  }
}

extension Search {
  /// The viewer's visibility filter implies kind:call. Never set it on a mixed search.
  public func ordered(
    _ order: ResultOrder?, scope: Scope, speech: Bool = false, includeShort: Bool = false
  ) -> Self {
    var result = self
    result.sort = order
    if scope != .everything {
      if speech { result.filter.requireSpeech() }
      if !includeShort { result.filter.callVisibility = .visible }
    }
    return result
  }
}

public struct ViewerUpdateRequired: LocalizedError, Sendable {
  let controls: String
  let recovery: String
  public var errorDescription: String? {
    "Update the viewer to use \(controls). \(recovery)"
  }
}

extension Viewer {
  func orderedPage<T>(_ query: Search, in list: ListKind, after: String?) async throws -> Page<T> {
    if let sort = query.sort, !ResultOrder.choices(in: list).contains(sort) {
      throw ViewerError.invalidRequest
    }
    let speech = query.filter.has?.contains(.transcript) == true
    let controls = [query.sort?.title, speech ? "With speech" : nil].compactMap { $0 }
    let update = ViewerUpdateRequired(
      controls: controls.joined(separator: " and "),
      recovery: speech ? "Turn off With speech and choose Viewer order." : "Choose Viewer order.")
    var page: Page<T>
    do {
      page = try await json("/api/v1/\(list.rawValue)", query.page(after))
    } catch ViewerError.http(400, let problem?) {
      if problem.code == "bad_filter", speech { throw update }
      if problem.code == "bad_sort", query.sort != nil { throw update }
      throw ViewerError.http(400, problem)
    }
    // Some viewers accept sort but ignore it. Never append such a page to an ordered list.
    if let sort = query.sort, page.sort != sort.rawValue {
      throw update
    }
    if speech && (page.sort == nil || page.filter.has?.contains(.transcript) != true) {
      throw update
    }
    if page.sort == nil {
      page.notes.append("Update the viewer to choose a sort order or use With speech.")
    }
    return page
  }
}
