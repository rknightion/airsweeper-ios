import Foundation

public enum FrequencyBand: String, CaseIterable, Sendable {
  case airband = "Airband"
  case twoMetres = "2 m"
  case seventyCentimetres = "70 cm"
  case pmr446 = "PMR446"

  // UK band plan, matching the viewer. The upper edge is excluded.
  var edges: (String, String) {
    switch self {
    case .airband: ("117.975", "137")
    case .twoMetres: ("144", "146")
    case .seventyCentimetres: ("430", "440")
    case .pmr446: ("446", "446.2")
    }
  }
}

public enum SearchTimePreset: String, CaseIterable, Sendable {
  case lastHour = "Last hour"
  case today = "Today"
  case yesterday = "Yesterday"
  case lastDay = "Last 24 hours"
  case lastWeek = "Last 7 days"

  public func bounds(now: Date, calendar: Calendar) -> (from: Date, to: Date?) {
    switch self {
    case .lastHour: return (now.addingTimeInterval(-3_600), nil)
    case .lastDay: return (now.addingTimeInterval(-86_400), nil)
    case .lastWeek: return (now.addingTimeInterval(-7 * 86_400), nil)
    case .today:
      return (calendar.startOfDay(for: now), calendar.dateInterval(of: .day, for: now)?.end)
    case .yesterday:
      let midnight = calendar.startOfDay(for: now)
      // One instant on the preceding day works even where the clock skips midnight.
      return (calendar.startOfDay(for: midnight.addingTimeInterval(-1)), midnight)
    }
  }
}

public enum DigitalCallStatus: String, CaseIterable, Sendable {
  case audio
  case encrypted = "encrypted-skip"
  case failed

  public var title: String {
    switch self {
    case .audio: "Audio stored"
    case .encrypted: "Encrypted, not recorded"
    case .failed: "Failed"
    }
  }
}

extension SearchOptions {
  public func frequencyText(locale: Locale = .current) -> String {
    if !frequencyMHz.isEmpty || !belowMHz.isEmpty { return frequencyMHz }
    guard let hz = Int(frequency) else { return frequency }
    return (Double(hz) / 1_000_000).formatted(
      .number.locale(locale).grouping(.never).precision(.fractionLength(0...6)))
  }

  public mutating func setFrequency(_ band: FrequencyBand) {
    frequency = ""
    (frequencyMHz, belowMHz) = band.edges
  }

  public mutating func setTime(_ preset: SearchTimePreset, now: Date, calendar: Calendar) {
    (from, to) = preset.bounds(now: now, calendar: calendar)
  }

  /// Keep the server's actual recording-day boundaries, including DST changes.
  @discardableResult public mutating func setLatestDay(_ day: Day) -> Bool {
    guard ["ready", "pending"].contains(day.state), day.from < day.to else { return false }
    (from, to) = (day.from, day.to)
    return true
  }

  /// Apply the viewer's suggestion without replacing the other filters or the query text.
  public mutating func useSuggestedDates(_ dates: Problem.Dates) {
    (from, to) = (dates.from, dates.to)
  }

  public var frequencyProblem: String? {
    if !clean(frequencyMHz).isEmpty || !clean(belowMHz).isEmpty {
      let start = FrequencyInput.hertz(frequencyMHz)
      let end = FrequencyInput.hertz(belowMHz)
      if (!clean(frequencyMHz).isEmpty && start == nil) || (!clean(belowMHz).isEmpty && end == nil)
      {
        return "Enter a frequency in MHz, using up to six decimal places (0 to 9,999,999.999999)."
      }
      if let start, let end, start > end { return "The first frequency must be the lower one." }
    } else if !frequency.isEmpty, !(0...FrequencyInput.maximum).contains(Int(frequency) ?? -1) {
      return "Enter a whole frequency in Hz."
    }
    return nil
  }

  public var lengthProblem: String? {
    let low = decimal(minimumSeconds)
    let high = decimal(belowSeconds)
    if (!clean(minimumSeconds).isEmpty && (low ?? -1) < 0)
      || (!clean(belowSeconds).isEmpty && (high ?? -1) < 0)
    {
      return "Enter non-negative lengths in seconds."
    }
    if let low, let high, low >= high { return "The first length must be the shorter one." }
    if high == 0 { return "The upper length must be above zero." }
    return nil
  }

  public var strengthProblem: String? {
    if !clean(minimumSNR).isEmpty && decimal(minimumSNR) == nil {
      return "Enter a minimum signal-to-noise ratio in dB."
    }
    return nil
  }

  public var timeProblem: String? {
    if let from, let to, from >= to { return "Choose an end after the start." }
    return nil
  }

  public var choiceProblem: String? {
    if [selectedTypes.count, selectedReceivers.count, selectedTags.count].contains(where: {
      $0 > 100
    }) {
      return "Choose at most 100 values for each filter."
    }
    let values =
      (selectedTypes + selectedReceivers + selectedTags).map(\.id)
      + [talkgroup?.id, radio?.id, clean(identity)].compactMap { $0 }
    if values.contains(where: { $0.unicodeScalars.count > 500 || $0.contains("\0") }) {
      return "Enter filter names and identities of up to 500 characters, without null characters."
    }
    return nil
  }

  public var selectedTypes: [FilterChoice] { combined(typeChoices, legacy: type) }
  public var selectedReceivers: [FilterChoice] { combined(receiverChoices, legacy: receiver) }
  public var selectedTags: [FilterChoice] { combined(tagChoices, legacy: tag) }

  var draftFrequency: Filter.Frequency? {
    let low = FrequencyInput.hertz(frequencyMHz)
    let high = FrequencyInput.hertz(belowMHz)
    switch (low, high) {
    case (nil, nil): return Int(frequency).map { .exact(hz: $0) }
    case (let hz?, nil): return .exact(hz: hz)
    case (let hz?, let end?) where hz == end: return .exact(hz: hz)
    default: return .range(.init(low: low.map(Double.init), high: high.map(Double.init)))
    }
  }

  func fillMeasurements(_ filter: inout Filter) {
    filter.frequencies = draftFrequency.map { [$0] }
    let start = decimal(minimumSeconds)
    let end = decimal(belowSeconds)
    if start != nil || end != nil { filter.seconds = .init(low: start, high: end) }
    if let snr = decimal(minimumSNR) { filter.snrDb = .init(low: snr) }
  }

  var digitalFields: [Filter.Field] {
    var fields: [Filter.Field] = []
    if let status { fields.append(.init("status", value: .string(status.rawValue))) }
    if let slot { fields.append(.init("slot", value: .integer(Int64(slot)))) }
    if let colourCode { fields.append(.init("colour", value: .integer(Int64(colourCode)))) }
    return fields
  }
}

func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

private func combined(_ choices: [FilterChoice], legacy: String) -> [FilterChoice] {
  var seen: Set<String> = []
  return (choices + [FilterChoice(legacy)]).compactMap { choice in
    let value = clean(choice.id)
    guard !value.isEmpty, seen.insert(value).inserted else { return nil }
    return value == choice.id ? choice : FilterChoice(value)
  }
}

private func decimal(_ text: String) -> Double? {
  // A decimal field accepts the phone's separator as well as a pasted dot or comma.
  let value = normalDecimal(text)
  guard value.wholeMatch(of: /-?[0-9]+(?:\.[0-9]+)?/) != nil,
    let number = Double(value), abs(number) <= 1e15
  else { return nil }
  return number
}

private func normalDecimal(_ text: String) -> String {
  var value = clean(text).replacingOccurrences(of: ",", with: ".")
  if let separator = Locale.current.decimalSeparator, separator != ".", separator != "," {
    value = value.replacingOccurrences(of: separator, with: ".")
  }
  return value
}

private enum FrequencyInput {
  static let maximum = 9_999_999_999_999

  static func hertz(_ text: String) -> Int? {
    let value = normalDecimal(text)
    guard let parts = value.wholeMatch(of: /([0-9]+)(?:\.([0-9]{1,6}))?/),
      let mhz = Int(parts.1), mhz <= maximum / 1_000_000
    else { return nil }
    let fraction = parts.2 ?? ""
    let padded = fraction.padding(toLength: 6, withPad: "0", startingAt: 0)
    return mhz * 1_000_000 + (Int(padded) ?? 0)
  }
}
