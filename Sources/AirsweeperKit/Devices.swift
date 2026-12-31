import Foundation

public struct Devices: Decodable, Sendable {
  public let devices: [Device]
  private let cursor, legacy: String?
  public var after: String? { cursor ?? legacy }
  public var next: String? { after }
  enum CodingKeys: String, CodingKey {
    case devices, recent, series, moreSeries
    case cursor = "after"
    case legacy = "next"
  }
  public let recent: [Reception]
  public let series: [Series]
  public let moreSeries: Bool

  public struct Device: Decodable, Sendable {
    public let device: Identity
    public let receptions, readings: Int
    public let lastHeard: Reception
    public let lastMeasured: Reception?
    public let freqHz: Int?
    public let intervalS: Double?
    public let names: [String]?
  }

  public struct Reception: Located, Decodable {
    public let key, recording, readingState: String
    public let t: Date
    public let checked: Check
    public let name, unit: String?
    public let value: Double?
  }

  public struct Series: Decodable, Sendable {
    public let name: String
    public let unit: String?
    public let readings: Int
    public let points: [Point]
    public let buckets: [Bucket]?
  }

  /// A dense series may be returned as ranges instead of individual readings.
  public struct Bucket: Decodable, Sendable {
    public let t, until: Date
    public let min, max: Double
    public let samples: Int
  }

  public struct Point: Located, Decodable {
    public let key, recording: String
    public let t: Date
    public let checked: Check
    public let value: Double
    private let reportedBreak: Bool?
    public var breakBefore: Bool { reportedBreak ?? false }

    private enum CodingKeys: String, CodingKey {
      case key, recording, t, checked, value
      case reportedBreak = "breakBefore"
    }
  }
}

public enum DeviceTab: String, Sendable { case sensors, meters }

extension Viewer {
  /// Pass the last reply’s after unchanged. Select a device by its public id to get readings.
  public func devices(
    _ tab: DeviceTab = .sensors, device: String? = nil, name: String? = nil,
    unit: String? = nil, from: Date? = nil, to: Date? = nil, after: String? = nil
  ) async throws -> Devices {
    try await json(
      "/api/v1/devices",
      [
        "tab": tab.rawValue, "device": device, "name": name,
        "unit": unit, "from": from.map(timestamp), "to": to.map(timestamp), "after": after,
      ])
  }
}
