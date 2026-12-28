import Foundation

extension Identity {
  public var display: String { name.map { "\($0) (\(value))" } ?? value }
}

extension Value {
  public var display: String {
    switch self {
    case .null: "None"
    case .string(let value): value
    case .integer(let value): String(value)
    case .number(let value): value.formatted(.number.precision(.significantDigits(1...12)))
    case .bool(let flag): flag ? "Yes" : "No"
    case .array(let values): values.map(\.display).joined(separator: ", ")
    case .object(let fields):
      fields.keys.sorted().compactMap { key in fields[key].map { "\(key) = \($0.display)" } }
        .joined(separator: "\n")
    }
  }
}

extension Part {
  /// Hidden values and unknown call lengths must not appear as zero measurements.
  public var display: String {
    if let hidden { return hidden }
    guard let value else { return self.as == "length" ? "Length unknown" : "Unknown" }
    if let says { return says.hasPrefix(value.display) ? says : "\(says) (\(value.display))" }
    switch (self.as, value) {
    case ("time", .string(let text)):
      let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)
      return date?.formatted(date: .abbreviated, time: .standard) ?? text
    case ("mhz", .integer(let hz)): return frequencyLabel(Int(hz))
    case ("hz", _): return value.display + " Hz"
    case ("db", _): return value.display + " dB"
    case ("dbfs", _): return value.display + " dBFS"
    case ("length", _), ("seconds", _): return value.display + " s"
    default: return value.display + (unit.map { " " + $0 } ?? "")
    }
  }
}

/// Show enough digits to distinguish neighbouring channels down to a single hertz.
public func frequencyLabel(_ hz: Int) -> String {
  (Double(hz) / 1_000_000).formatted(.number.precision(.fractionLength(0...6))) + " MHz"
}
