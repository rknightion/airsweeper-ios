import Foundation

extension Devices.Series {
  /// Never bridge a known source break, a reception without a readable value, or a gap
  /// longer than six hours (the viewer's chart interval). Unknown values stay absent.
  public func segments(recent: [Devices.Reception]) -> [[Devices.Point]] {
    let missing = Set(recent.lazy.filter { $0.readingState != "measured" }.map(\.t)).sorted()
    var index = 0
    var prior: Date?
    var groups: [[Devices.Point]] = []
    for point in points.sorted(by: { $0.t < $1.t }) {
      if let prior {
        while index < missing.count && missing[index] <= prior { index += 1 }
        let missingBetween = index < missing.count && missing[index] < point.t
        if point.breakBefore || missingBetween || point.t.timeIntervalSince(prior) > 6 * 3600 {
          groups.append([])
        }
      } else {
        groups.append([])
      }
      groups[groups.count - 1].append(point)
      prior = point.t
    }
    return groups
  }
}

public struct DeviceReport: Sendable {
  public let tab: DeviceTab
  public let device: Devices.Device
  public let series: [Devices.Series]
  public let recent: [Devices.Reception]
  public let moreSeries: Bool
}

extension Viewer {
  /// A daily device row carries an exact id, but not a tab. Let the server classify
  /// its reports; the same id may appear in both tabs.
  public func deviceReports(
    _ id: String, tab: DeviceTab? = nil, from: Date? = nil, to: Date? = nil
  ) async throws -> [DeviceReport] {
    guard !id.isEmpty else { throw ViewerError.invalidRequest }
    if let tab {
      return try await deviceReport(id, tab, from: from, to: to).map { [$0] } ?? []
    }
    async let sensor = deviceReport(id, .sensors, from: from, to: to)
    async let meter = deviceReport(id, .meters, from: from, to: to)
    return try await [sensor, meter].compactMap { $0 }
  }

  private func deviceReport(_ id: String, _ tab: DeviceTab, from: Date?, to: Date?) async throws
    -> DeviceReport?
  {
    let reply = try await devices(tab, device: id, from: from, to: to)
    guard !reply.devices.isEmpty else { return nil }
    guard let row = reply.devices.first(where: { $0.device.id == id }) else {
      throw ViewerError.unexpectedReply
    }
    return DeviceReport(
      tab: tab, device: row, series: reply.series, recent: reply.recent,
      moreSeries: reply.moreSeries)
  }
}
