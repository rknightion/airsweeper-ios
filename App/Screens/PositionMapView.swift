import AirsweeperKit
import MapKit
import SwiftUI

struct ItemPositionMapLink: View {
  let item: Item

  var body: some View {
    if let coordinate = item.reportCoordinate {
      NavigationLink {
        PositionMapView(source: .item(coordinate))
      } label: {
        Label("Reported position", systemImage: "mappin")
      }
      .accessibilityIdentifier("item-position-map")
    }
  }
}

struct FilteredPositionMapLink: View {
  let query: Search

  var body: some View {
    NavigationLink {
      PositionMapView(source: .results(query))
    } label: {
      Label("Map matching positions", systemImage: "map")
        .labelStyle(.iconOnly)
    }
    .accessibilityIdentifier("filtered-position-map")
  }
}

private struct PositionMapView: View {
  enum Source {
    case item(ReportCoordinate)
    case results(Search)
  }

  let source: Source
  @Environment(Library.self) private var library
  @State private var positions = ReadState<Matches>()
  @State private var request = UUID()
  @State private var append = false
  @State private var consent = false

  private struct Matches: Sendable {
    var reports: [PositionReport] = []
    var page: PositionPage?

    mutating func add(_ next: PositionPage) {
      var seen = Set(reports.map(\.id))
      reports += next.points.filter { $0.coordinate != nil && seen.insert($0.id).inserted }
      page = next
    }
  }

  var body: some View {
    List {
      switch source {
      case .item(let coordinate):
        map([coordinate])
        Section("Position") { coordinates(coordinate) }
      case .results:
        let matches = positions.value
        let reports = matches?.reports ?? []
        if !reports.isEmpty {
          map(reports.compactMap(\.coordinate))
          Section("Matching positions") {
            ForEach(reports) { report in
              if let coordinate = report.coordinate {
                NavigationLink {
                  ItemView(id: report.id)
                } label: {
                  VStack(alignment: .leading) {
                    Text(report.report)
                    coordinates(coordinate)
                    Text(report.t.formatted()).foregroundStyle(.secondary)
                  }
                }
              }
            }
          }
        }
        if let page = matches?.page {
          let incomplete = page.loading || page.indexing
          if incomplete { Text("The viewer is still indexing positions.") }
          if positions.error == nil && !positions.loading {
            if incomplete {
              Button("Refresh positions") { load(append: false) }
            }
            if page.after != nil {
              Button("Load more positions") { load(append: true) }
            } else if reports.isEmpty && !incomplete {
              ContentUnavailableView("No matching positions", systemImage: "mappin.slash")
            }
          }
        }
        if case .http(404, _) = positions.error {
          ContentUnavailableView(
            "Positions unavailable", systemImage: "mappin.slash",
            description: Text("This viewer does not provide a list of positions."))
        } else {
          ReadStatus(state: positions) {
            if case .http(_, let problem?) = positions.error, problem.needsFreshPage {
              load(append: false)
            } else {
              load(append: append)
            }
          }
        }
      }
    }
    .navigationTitle("Position map")
    .navigationBarTitleDisplayMode(.inline)
    .task(id: request) {
      guard case .results(let query) = source else { return }
      var matches = append ? positions.value ?? Matches() : Matches()
      await positions.load {
        let next = try await library.viewer.positions(query, after: matches.page?.after)
        matches.add(next)
        return matches
      }
    }
  }

  @ViewBuilder private func map(_ points: [ReportCoordinate]) -> some View {
    Section("Map background") {
      if consent {
        background(points)
          .frame(height: 200)
          .listRowInsets(EdgeInsets())
        Button("Hide Apple map") { consent = false }
      } else {
        Text(
          "Apple’s map service receives the area shown as you pan or zoom. We don’t request your phone’s location or send the report to Apple."
        )
        .accessibilityIdentifier("map-privacy-notice")
        Button("Show Apple map") { consent = true }
      }
    }
  }

  @ViewBuilder private func background(_ points: [ReportCoordinate]) -> some View {
    #if DEBUG
      if ViewerFixture.selected != nil {
        SyntheticPositionMap(points: points)
      } else {
        ApplePositionMap(points: points)
      }
    #else
      ApplePositionMap(points: points)
    #endif
  }

  private func coordinates(_ coordinate: ReportCoordinate) -> some View {
    let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...6))
    return Text(
      "Latitude \(coordinate.latitude.formatted(format))°, longitude \(coordinate.longitude.formatted(format))°"
    )
  }

  private func load(append: Bool) {
    self.append = append
    request = UUID()
  }
}

private struct ApplePositionMap: View {
  let points: [ReportCoordinate]

  var body: some View {
    Map {
      ForEach(points.indices, id: \.self) { index in
        let point = points[index]
        Marker(
          "Reported position",
          coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
      }
    }
  }
}
