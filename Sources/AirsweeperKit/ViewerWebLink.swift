import Foundation

/// A browser destination at the configured viewer, not a share link or an API request.
public struct ViewerWebLink: Sendable {
  public enum Handoff: Equatable, Sendable {
    case direct, confirmSearch, withoutOrder, withoutSearch
  }

  public let url: URL
  public let handoff: Handoff
}

extension Server {
  public func webItem(_ item: ItemRef, kind: Kind) -> ViewerWebLink? {
    guard (try? item.path()) != nil else { return nil }
    if kind == .signal {
      return webLink("workbench", [("recording", item.recording), ("key", item.key)])
    }
    return webLink("search", [("item", item.key), ("rec", item.recording)])
  }

  public func webConversation(_ anchor: ItemRef, query: Search = Search()) -> ViewerWebLink? {
    guard (try? anchor.path()) != nil else { return nil }
    return webResults(query, scope: .conversations, anchor: anchor)
  }

  public func webSearch(_ query: Search, scope: Scope) -> ViewerWebLink? {
    webResults(query, scope: scope)
  }

  private func webResults(
    _ query: Search, scope: Scope, anchor: ItemRef? = nil
  ) -> ViewerWebLink? {
    let calls = scope != .everything
    // An anchored conversation uses chronological turns, not the order of the result list.
    let order = anchor == nil && query.sort != .newest ? query.sort : nil
    // The browser order control does not display Shortest even on viewers whose API accepts it.
    let searchOrder =
      switch order {
      case .oldest, .longest, .strongest, .frequency: true
      default: false
      }
    // Only the browser Search route applies sort. Individual calls use the same Search API.
    let sortedCalls = scope == .calls && searchOrder
    let screen = calls && !sortedCalls ? "calls" : "search"
    var route: [(String, String)] = []
    if scope == .calls && !sortedCalls { route.append(("tab", "calls")) }
    if let anchor { route += [("item", anchor.key), ("rec", anchor.recording)] }
    guard let filters = BrowserSearch.filters(query, calls: calls) else {
      // Keep the chosen list, not a mixed Search, when its filters cannot be translated.
      if sortedCalls { return webLink("calls", [("tab", "calls")], handoff: .withoutSearch) }
      return webLink(screen, route, handoff: .withoutSearch)
    }

    var address = filters + route
    if sortedCalls { address.append(("kind", "call")) }
    // The web Calls list otherwise defaults to visible calls. The app's unconstrained list
    // includes short and quiet calls. The panel, unlike the list, needs no such restriction.
    if calls && anchor == nil && !filters.contains(where: { $0.0 == "call_visibility" }) {
      address.append(("call_visibility", "all"))
    }
    if let order {
      guard scope != .conversations && searchOrder else {
        return webLink(screen, address, handoff: .withoutOrder)
      }
      address.append(("sort", order.rawValue))
    }
    return webLink(screen, address, handoff: filters.isEmpty ? .direct : .confirmSearch)
  }

  private func webLink(
    _ screen: String, _ values: [(String, String)], handoff: ViewerWebLink.Handoff = .direct
  ) -> ViewerWebLink? {
    guard var browser = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
    var parameters = URLComponents()
    parameters.queryItems = values.map { URLQueryItem(name: $0.0, value: $0.1) }
    // core/address.js uses URLSearchParams, which treats a literal plus as a space.
    let query = parameters.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B") ?? ""
    browser.path = "/"
    browser.percentEncodedFragment = "/" + screen + (query.isEmpty ? "" : "?" + query)
    guard let destination = browser.url else { return nil }
    return ViewerWebLink(url: destination, handoff: handoff)
  }
}

private enum BrowserSearch {
  // The viewer's core/results.js question() is the other half of this allow-list.
  // Do not send generic API objects, cursors, authentication or unknown filter fields to Safari.
  private static let lists = [
    "kinds": "kind", "types": "type", "checks": "check", "receivers": "receiver",
    "recordings": "recording", "decoders": "decoder", "frame_types": "frame",
    "modulations": "modulation", "signal_groups": "signal_group", "roles": "role",
    "tags": "tag", "has": "has",
  ]
  private static let ranges = [
    "snr_db": "snr", "level_db": "level", "width_hz": "width", "seconds": "length",
  ]

  static func filters(_ query: Search, calls: Bool) -> [(String, String)]? {
    guard let parameters = try? query.parameters(), let json = parameters["filter"] ?? nil,
      let object = try? JSONDecoder().decode([String: Value].self, from: Data(json.utf8)),
      let mode = parameters["mode"] ?? nil, ["exact", "fuzzy"].contains(mode)
    else { return nil }
    let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
    // The browser gets its zone from its own settings, not its address.
    guard text.range(of: #"(?i)\b(from|to|on):"#, options: .regularExpression) == nil else {
      return nil
    }
    var result: [(String, String)] = []
    if !text.isEmpty { result.append(("q", text)) }
    if mode != "exact" { result.append(("mode", mode)) }
    for name in object.keys.sorted() {
      guard let value = object[name], let one = encode(name, value, calls: calls) else {
        return nil
      }
      result += one
    }
    return result
  }

  private static func encode(_ name: String, _ value: Value, calls: Bool) -> [(String, String)]? {
    if let label = lists[name], case .array(let items) = value {
      if calls && name == "kinds" { return items == [.string("call")] ? [] : nil }
      let strings = items.compactMap { item -> String? in
        if case .string(let text) = item, !text.isEmpty { return text }
        return nil
      }
      return strings.count == items.count ? strings.map { (label, $0) } : nil
    }
    switch (name, value) {
    case ("mode", .string(let mode)) where ["exact", "fuzzy"].contains(mode): return []
    case ("encrypted", .bool(let flag)), ("routine", .bool(let flag)),
      ("historical", .bool(let flag)), ("checked_clear", .bool(let flag)):
      return [(name, flag ? "yes" : "no")]
    case ("from", .string(let text)), ("to", .string(let text)):
      guard
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)) != nil
          || (try? Date.ISO8601FormatStyle().parse(text)) != nil
      else { return nil }
      return [(name, text)]
    case ("message_group", .string(let group))
    where ["messages", "pages", "batches", "reports"].contains(group):
      return [(name, group)]
    case ("call_visibility", .string(let visibility))
    where ["visible", "hidden", "all"].contains(visibility):
      return [(name, visibility)]
    case ("identities", .array(let items)):
      return mapped(items) { fields in
        // question() distinguishes ids from values by the two literal separators.
        if fields.count == 1, case .string(let id) = fields["id"],
          id.split(separator: ":", omittingEmptySubsequences: false).count == 3
        {
          return ("id", id)
        }
        if fields.count == 1, case .string(let value) = fields["value"], !value.isEmpty,
          value.split(separator: ":", omittingEmptySubsequences: false).count != 3
        {
          return ("id", value)
        }
        return nil
      }
    case ("words", .array(let items)):
      return mapped(items) { fields in
        guard fields.count == 2, case .string(let place) = fields["place"],
          ["text", "said", "note", "name", "place", "correction"].contains(place),
          case .string(let word) = fields["text"], !word.isEmpty
        else { return nil }
        return (place, word)
      }
    case ("fields", .array(let items)):
      return mapped(items) { fields in
        // These are the structured call controls. The viewer matches the string and number forms
        // of slot and colour equally; do not forward arbitrary decoder fields as URL keys.
        guard fields.count == 2, case .string(let name) = fields["name"],
          let value = fields["value"]
        else { return nil }
        switch (name, value) {
        case ("status", .string(let status)) where DigitalCallStatus(rawValue: status) != nil:
          return ("field.status", status)
        case ("slot", .integer(let slot)) where (1...2).contains(slot):
          return ("field.slot", String(slot))
        case ("colour", .integer(let colour)) where (0...15).contains(colour):
          return ("field.colour", String(colour))
        default: return nil
        }
      }
    case ("frequencies", .array(let items)):
      return mapped(items) { fields in
        if case .integer(let hz) = fields["hz"], hz >= 0 {
          if fields.count == 1 { return ("freq", String(hz)) }
          if fields.count == 2, case .integer(let tolerance) = fields["tolerance"], tolerance >= 0 {
            return ("freq", "\(hz)~\(tolerance)")
          }
          return nil
        }
        return range(fields).map { ("freq", $0) }
      }
    case (_, .object(let fields)):
      guard let label = ranges[name], let bounds = range(fields) else { return nil }
      return [(label, bounds)]
    default: return nil
    }
  }

  private static func mapped(
    _ values: [Value], _ transform: ([String: Value]) -> (String, String)?
  ) -> [(String, String)]? {
    let result = values.compactMap { value in
      if case .object(let fields) = value { return transform(fields) }
      return nil
    }
    return result.count == values.count ? result : nil
  }

  private static func range(_ fields: [String: Value]) -> String? {
    func decimal(_ value: Value) -> String? {
      switch value {
      case .integer(let number): return String(number)
      case .number(let number):
        let text = String(number)
        return text.range(of: #"^-?\d+(\.\d+)?$"#, options: .regularExpression) != nil ? text : nil
      default: return nil
      }
    }
    if fields.count == 2, let low = fields["low"], let upper = fields["upto"], low == upper {
      return decimal(low)
    }
    guard !fields.isEmpty, fields.keys.allSatisfy({ ["low", "high"].contains($0) }) else {
      return nil
    }
    let low = fields["low"].map(decimal) ?? ""
    let high = fields["high"].map(decimal) ?? ""
    guard let low, let high else { return nil }
    return low + ".." + high
  }
}
