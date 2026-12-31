import AirsweeperKit
import SwiftUI

struct DayDetails: View {
  let day: Day
  let page: Day.Summary

  var body: some View {
    Section("First heard") {
      sightings("Talkgroups", page.first.talkgroup, opens: .entity)
      sightings("Devices", page.first.device, opens: .device)
      sightings("Protocols", page.first.protocol)
      sightings("Unknown signals", page.first.unknown)
    }
    Section("Devices") {
      DeviceDirectoryLinks()
      if !page.devices.isEmpty {
        DisclosureGroup("Reporting devices") {
          ForEach(page.devices, id: \.id) { device in
            deviceLink(device.id, title: device.value, detail: "\(device.reports) reports")
          }
        }
      }
    }
    if !page.channels.isEmpty {
      Section("Busy channels") {
        ForEach(page.channels, id: \.hz) { channel in
          NavigationLink {
            SearchRows(query: day.search(hz: channel.hz), scope: .everything)
              .navigationTitle(frequencyLabel(channel.hz))
          } label: {
            VStack(alignment: .leading) {
              Text(frequencyLabel(channel.hz)).font(.headline)
              Text("\(channel.items) items")
              if let rate = channel.rate { Text("\(rate.formatted()) per recorded hour") }
              if let normal = channel.normal { Text("Usually \(normal.formatted()) per hour") }
            }.accessibilityElement(children: .combine)
          }
        }
      }
    }
    if !page.pictures.isEmpty {
      DisclosureGroup("Pictures") {
        ForEach(page.pictures) { picture in
          NavigationLink(picture.source) { ItemView(id: picture.id) }
        }
      }
    }
    bands("Bands recorded", page.bands, showDuration: true)
    bands("Bands absent", page.absent, showDuration: false)
  }

  private func bands(_ title: String, _ bands: [Day.Band], showDuration: Bool) -> some View {
    DisclosureGroup(title) {
      if bands.isEmpty { Text("None") }
      ForEach(bands.indices, id: \.self) { index in
        let band = bands[index]
        VStack(alignment: .leading) {
          Text("\(frequencyLabel(band.low)) to \(frequencyLabel(band.high))")
          if showDuration { Text("Recorded for \(dayDuration(band.seconds))") }
        }
        .accessibilityElement(children: .combine)
      }
    }
  }

  private func deviceLink(_ id: String, title: String, detail: String) -> some View {
    NavigationLink {
      DeviceReportView(id: id, title: title, from: day.from, to: day.to)
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.body.weight(.medium))
        Text(detail).font(.body)
      }
      .foregroundStyle(.primary)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityElement(children: .combine)
    }
    .accessibilityLabel(title)
    .accessibilityValue(detail)
  }

  private enum SightingDestination { case item, entity, device }

  private func sightings(
    _ title: String, _ sightings: Day.Sightings, opens: SightingDestination = .item
  ) -> some View {
    DisclosureGroup("\(title) (\(sightings.total))") {
      if sightings.total == 0 { Text("None") }
      ForEach(sightings.items.indices, id: \.self) { index in
        let item = sightings.items[index]
        let label = item.value ?? item.hz.map(frequencyLabel) ?? item.t.formatted()
        let time = item.t.formatted(date: .omitted, time: .standard)
        if opens == .entity {
          EntityLink(id: item.id, title: label, subtitle: time)
        } else if opens == .device, let id = item.id, !id.isEmpty {
          deviceLink(id, title: label, detail: time)
        } else if let link = item.link {
          NavigationLink(label) { ItemView(id: link) }
        } else {
          LabeledContent(label, value: time)
        }
      }
    }
  }
}

/// Include this in the Day conversation row, not as a separate duplicate list.
struct DayConversationDuration: View {
  let group: Day.Group

  var body: some View {
    Text("Call audio length \(dayDuration(group.seconds))")
      .accessibilityIdentifier("day-conversation-length")
  }
}

private func dayDuration(_ seconds: Double) -> String {
  Duration.seconds(seconds).formatted(
    .units(
      allowed: [.hours, .minutes, .seconds], width: .abbreviated, fractionalPart: .show(length: 1)))
}
