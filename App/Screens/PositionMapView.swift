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
      Text("Map results")
        .font(.body)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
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
  @State private var work = ScreenRequest<Load>(.first)
  @State private var lastLoad = Load.first
  @State private var consent = false

  private enum Load {
    case first
    case more(after: String)
  }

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
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        switch source {
        case .item(let coordinate):
          map([coordinate])
          GroupBox {
            coordinates(coordinate)
              .frame(maxWidth: .infinity, alignment: .leading)
          } label: {
            heading("Position")
          }
        case .results(let query):
          results(pageSize: query.limit)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
    }
    .font(.body)
    .foregroundStyle(.primary)
    .tint(Color.primary)
    .background(Color(uiColor: .systemGroupedBackground))
    .toolbar(.hidden, for: .tabBar)
    .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
    .toolbarBackground(.visible, for: .navigationBar)
    .navigationTitle("Position map")
    .navigationBarTitleDisplayMode(.inline)
    .task(id: work.id) { [request = work.id] in
      guard case .results(let query) = source else { return }
      await work.perform(request) { action in
        let after: String?
        var matches: Matches
        switch action {
        case .first:
          after = nil
          matches = Matches()
        case .more(let cursor):
          after = cursor
          matches = positions.value ?? Matches()
        }
        await positions.load {
          let next = try await library.viewer.positions(query, after: after)
          matches.add(next)
          return matches
        }
      }
    }
  }

  @ViewBuilder private func results(pageSize: Int) -> some View {
    let matches = positions.value
    let reports = matches?.reports ?? []
    if !reports.isEmpty {
      map(reports.compactMap(\.coordinate))
      VStack(alignment: .leading, spacing: 8) {
        heading("Matching positions")
        // Keep the bounded first page mounted as text grows; load later rows lazily.
        ForEach(reports.prefix(pageSize)) { positionLink($0) }
        if reports.count > pageSize {
          LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(reports.dropFirst(pageSize)) { positionLink($0) }
          }
        }
      }
    }
    if let page = matches?.page {
      let incomplete = page.loading || page.indexing
      if incomplete { Text("The viewer is still indexing positions.") }
      if positions.error == nil && !positions.loading {
        if incomplete {
          action("Refresh positions") { load(.first) }
        }
        if let after = page.after {
          action("Load more positions") { load(.more(after: after)) }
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
          load(.first)
        } else {
          load(lastLoad)
        }
      }
      .buttonStyle(.bordered)
      .controlSize(.large)
    }
  }

  @ViewBuilder private func positionLink(_ report: PositionReport) -> some View {
    if let coordinate = report.coordinate {
      NavigationLink {
        ItemView(id: report.id)
      } label: {
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 4) {
            Text(report.report).font(.headline)
            coordinates(coordinate)
            Text(report.t.formatted(date: .abbreviated, time: .shortened)).font(.subheadline)
          }
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityElement(children: .combine)
          .frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "chevron.forward")
            .accessibilityHidden(true)
        }
        .foregroundStyle(.primary)
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
      }
      .buttonStyle(.plain)
    }
  }

  private func map(_ points: [ReportCoordinate]) -> some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 12) {
        if consent {
          background(points)
            .frame(height: 200)
            .clipShape(.rect(cornerRadius: 12))
          action("Hide Apple map") { consent = false }
        } else {
          Text(
            "Apple’s map service receives the area shown as you pan or zoom. We don’t request your phone’s location or send the report to Apple."
          )
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("map-privacy-notice")
          action("Show Apple map") { consent = true }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    } label: {
      heading("Map background")
    }
  }

  private func heading(_ title: LocalizedStringKey) -> some View {
    Text(title)
      .font(.headline)
      .foregroundStyle(.primary)
      .accessibilityAddTraits(.isHeader)
  }

  private func action(_ title: LocalizedStringKey, perform: @escaping () -> Void) -> some View {
    Button(action: perform) {
      Text(title).fixedSize(horizontal: false, vertical: true)
    }
    .buttonStyle(.bordered)
    .controlSize(.large)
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

  private func load(_ action: Load) {
    lastLoad = action
    work.send(action)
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
