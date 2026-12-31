import Foundation

public struct FilterChip: Identifiable, Sendable {
  public enum ID: Hashable, Sendable {
    case kind, check, encrypted, frequency, length, strength, identity, talkgroup, radio, status,
      slot, colour, audio, favourite, note, routine, fuzzy, time
    case type(String)
    case receiver(String)
    case tag(String)
  }

  public let id: ID
  public let title: String
}

extension SearchOptions {
  public var chips: [FilterChip] {
    var labels: [FilterChip] = []
    func add(_ id: FilterChip.ID, _ title: String) { labels.append(.init(id: id, title: title)) }
    if let kind { add(.kind, kind.rawValue.capitalized) }
    if let checked { add(.check, checked == .none ? "No check" : "Check \(checked.rawValue)") }
    if let encrypted { add(.encrypted, encrypted ? "Encrypted" : "Clear") }
    if case .exact(let hz, _) = draftFrequency {
      add(.frequency, frequencyLabel(hz))
    } else if case .range = draftFrequency {
      add(.frequency, rangeLabel(clean(frequencyMHz), clean(belowMHz), unit: "MHz"))
    }
    let short = clean(minimumSeconds)
    let long = clean(belowSeconds)
    if !short.isEmpty || !long.isEmpty { add(.length, rangeLabel(short, long, unit: "s")) }
    if !clean(minimumSNR).isEmpty { add(.strength, "At least \(clean(minimumSNR)) dB SNR") }
    for choice in selectedTypes { add(.type(choice.id), "Type: \(choice.title)") }
    for choice in selectedReceivers { add(.receiver(choice.id), "Receiver: \(choice.title)") }
    for choice in selectedTags { add(.tag(choice.id), "Tag: \(choice.title)") }
    if let talkgroup { add(.talkgroup, "Talkgroup: \(talkgroup.title)") }
    if let radio { add(.radio, "Radio: \(radio.title)") }
    if !clean(identity).isEmpty { add(.identity, "Identity: \(clean(identity))") }
    if let status { add(.status, "Status: \(status.title)") }
    if let slot { add(.slot, "Slot \(slot)") }
    if let colourCode { add(.colour, "Colour code \(colourCode)") }
    if audio { add(.audio, "Has audio") }
    if favourite { add(.favourite, "Viewer favourite") }
    if note { add(.note, "Has a note") }
    if routine { add(.routine, "Including routine frames") }
    if fuzzy { add(.fuzzy, "Spelling variations") }
    switch (from, to) {
    case (let start?, let end?):
      add(.time, "From \(start.formatted()) to before \(end.formatted())")
    case (let start?, nil): add(.time, "From \(start.formatted())")
    case (nil, let end?): add(.time, "Before \(end.formatted())")
    case (nil, nil): break
    }
    return labels
  }

  public mutating func removeChip(_ id: FilterChip.ID) {
    switch id {
    case .kind: kind = nil
    case .check: checked = nil
    case .encrypted: encrypted = nil
    case .frequency: (frequency, frequencyMHz, belowMHz) = ("", "", "")
    case .length: (minimumSeconds, belowSeconds) = ("", "")
    case .strength: minimumSNR = ""
    case .type(let value):
      typeChoices.removeAll { clean($0.id) == value }
      if clean(type) == value { type = "" }
    case .receiver(let value):
      receiverChoices.removeAll { clean($0.id) == value }
      if clean(receiver) == value { receiver = "" }
    case .tag(let value):
      tagChoices.removeAll { clean($0.id) == value }
      if clean(tag) == value { tag = "" }
    case .identity: identity = ""
    case .talkgroup: talkgroup = nil
    case .radio: radio = nil
    case .status: status = nil
    case .slot: slot = nil
    case .colour: colourCode = nil
    case .audio: audio = false
    case .favourite: favourite = false
    case .note: note = false
    case .routine: routine = false
    case .fuzzy: fuzzy = false
    case .time: (from, to) = (nil, nil)
    }
  }
}

private func rangeLabel(_ low: String, _ high: String, unit: String) -> String {
  if low.isEmpty { return "Below \(high) \(unit)" }
  if high.isEmpty { return "At least \(low) \(unit)" }
  return "\(low) to below \(high) \(unit)"
}
