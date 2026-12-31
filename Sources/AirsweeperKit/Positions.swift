import Foundation

public struct ReportCoordinate: Equatable, Sendable {
  public let latitude, longitude: Double

  public init?(latitude: Double, longitude: Double) {
    guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
    self.latitude = latitude
    self.longitude = longitude
  }
}

extension Item {
  /// Use only the viewer's published position fields, never unverified decoder fields.
  public var reportCoordinate: ReportCoordinate? {
    guard !encrypted else { return nil }
    func number(_ name: String) -> Double? {
      let matches = position.filter { $0.name == name }
      guard matches.count == 1, let part = matches.first, part.hidden == nil else { return nil }
      switch part.value {
      case .integer(let value): return Double(value)
      case .number(let value): return value
      default: return nil
      }
    }
    guard let latitude = number("latitude"), let longitude = number("longitude") else { return nil }
    return ReportCoordinate(latitude: latitude, longitude: longitude)
  }
}

public struct PositionReport: Located, Decodable {
  public let key, recording, report: String
  public let t: Date
  private let latitude, longitude: Double

  public var coordinate: ReportCoordinate? {
    ReportCoordinate(latitude: latitude, longitude: longitude)
  }
}

public struct PositionPage: Decodable, Sendable {
  public let points: [PositionReport]
  public let after: String?
  public let loading, indexing: Bool
}

extension Viewer {
  /// The viewer applies the same search terms and filter, and restricts them to checked positions.
  public func positions(_ query: Search = Search(), after: String? = nil) async throws
    -> PositionPage
  {
    try await json("/api/v1/positions", query.page(after))
  }
}
