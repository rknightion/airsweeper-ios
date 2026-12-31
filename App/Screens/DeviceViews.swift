import AirsweeperKit
import SwiftUI

struct DeviceDirectoryLinks: View {
  var body: some View {
    NavigationLink("Sensors") { DeviceListView(tab: .sensors) }
      .accessibilityIdentifier("device-directory-sensors")
    NavigationLink("Meters") { DeviceListView(tab: .meters) }
      .accessibilityIdentifier("device-directory-meters")
  }
}

struct DeviceListView: View {
  let tab: DeviceTab
  @Environment(Library.self) private var library
  @State private var state = ReadState<Directory>()
  @State private var request = UUID()
  @State private var completed: UUID?
  @State private var append = false

  private struct Directory: Sendable {
    let devices: [Devices.Device]
    let after: String?
  }

  var body: some View {
    List {
      if let page = state.value {
        ForEach(page.devices.indices, id: \.self) { index in
          let row = page.devices[index]
          if let id = row.device.id, !id.isEmpty {
            NavigationLink {
              DeviceReportView(id: id, title: row.device.display, tab: tab)
            } label: {
              summary(row)
            }
          } else {
            summary(row)
          }
        }
        if page.after != nil && !state.loading && state.error == nil {
          Button("Load more") { fetch(append: true) }
        } else if page.devices.isEmpty && page.after == nil {
          Text("No \(tab.rawValue) reported.")
        }
      }
      ReadStatus(state: state) { fetch(append: append) }
    }
    .navigationTitle(tab.title)
    .reportChrome()
    .toolbar { Button("Refresh", systemImage: "arrow.clockwise") { fetch(append: false) } }
    .task(id: request) {
      let pending = request
      guard completed != pending else { return }
      let previous = append ? state.value : nil
      await state.load {
        let page = try await library.viewer.devices(tab, after: previous?.after)
        if let cursor = page.after, cursor == previous?.after { throw ViewerError.unexpectedReply }
        var ids = Set(previous?.devices.compactMap(\.device.id) ?? [])
        let rows = page.devices.filter { row in
          row.device.id.map { ids.insert($0).inserted } ?? true
        }
        return Directory(devices: (previous?.devices ?? []) + rows, after: page.after)
      }
      if !Task.isCancelled { completed = pending }
    }
  }

  private func summary(_ row: Devices.Device) -> some View {
    VStack(alignment: .leading) {
      Text(row.device.display).font(.headline)
      Text("\(row.receptions) receptions · \(row.readings) readings")
      Text("Last heard \(row.lastHeard.t.formatted())")
    }
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
  }

  private func fetch(append: Bool) {
    self.append = append
    request = UUID()
  }
}

struct DeviceReportView: View {
  let id: String
  let title: String
  var tab: DeviceTab? = nil
  var from: Date? = nil
  var to: Date? = nil
  @Environment(Library.self) private var library
  @State private var state = ReadState<[DeviceReport]>()
  @State private var request = UUID()

  var body: some View {
    List {
      ReadStatus(state: state) { request = UUID() }
      if let reports = state.value {
        ReportTitle(title: reports.first?.device.device.display ?? title)
        if reports.isEmpty { Text("No device receptions in this period.") }
        ForEach(reports, id: \.tab) { report in
          sections(report)
        }
      }
    }
    .navigationTitle(state.value?.first?.device.device.value ?? "Device")
    .reportChrome()
    .toolbar { Button("Refresh", systemImage: "arrow.clockwise") { request = UUID() } }
    .task(id: request) {
      await state.load { try await library.viewer.deviceReports(id, tab: tab, from: from, to: to) }
    }
  }

  @ViewBuilder private func sections(_ report: DeviceReport) -> some View {
    Section {
      ReportFact(label: "Receptions", value: report.device.receptions.formatted())
      ReportFact(label: "Readings", value: report.device.readings.formatted())
      ReportFact(label: "Last heard", value: report.device.lastHeard.t.formatted())
      if let last = report.device.lastMeasured {
        ReportFact(label: "Last measured", value: last.t.formatted())
      }
    } header: {
      ReportHeading(title: report.tab.title)
    }
    if report.series.isEmpty { Text("No measured values to plot.") }
    ForEach(report.series.indices, id: \.self) { index in
      let series = report.series[index]
      let name = series.name.replacingOccurrences(of: "_", with: " ")
      Section {
        DeviceSeriesChart(series: series, recent: report.recent)
      } header: {
        ReportHeading(title: series.unit.map { "\(name) (\($0))" } ?? "\(name) (unit unknown)")
      }
    }
    if report.moreSeries { Text("The viewer returned only the first 12 reading series.") }
    if !report.recent.isEmpty {
      Section {
        ForEach(report.recent.indices, id: \.self) { index in
          let row = report.recent[index]
          NavigationLink {
            ItemView(id: row.id)
          } label: {
            VStack(alignment: .leading) {
              Text(row.t.formatted()).font(.body)
              Text(reading(row)).font(.body.weight(.medium))
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
          }
        }
      } header: {
        ReportHeading(title: "Recent receptions")
      }
    }
  }

  private func reading(_ row: Devices.Reception) -> String {
    switch row.readingState {
    case "measured":
      if let value = row.value {
        return [row.name, value.formatted(), row.unit].compactMap { $0 }.joined(separator: " ")
      }
      return "Reading unavailable"
    case "encrypted": return "Encrypted"
    case "not_decoded": return "Not decoded"
    case "missing": return "Reading missing"
    default: return "Reading unavailable"
    }
  }
}

extension DeviceTab {
  fileprivate var title: String { rawValue.capitalized }
}
