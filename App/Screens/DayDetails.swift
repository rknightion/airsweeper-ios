import AirsweeperKit
import SwiftUI

struct DayDetails: View {
  let day: Day
  let page: Day.Summary

  var body: some View {
    Section("First heard") {
      sightings("Talkgroups", page.first.talkgroup)
      sightings("Devices", page.first.device)
      sightings("Protocols", page.first.protocol)
      sightings("Unknown signals", page.first.unknown)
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
    if !page.devices.isEmpty {
      DisclosureGroup("Reporting devices") {
        ForEach(page.devices, id: \.id) { device in
          LabeledContent(device.value, value: "\(device.reports) reports")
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
    bands("Bands recorded", page.bands)
    bands("Bands absent", page.absent)
  }

  private func bands(_ title: String, _ bands: [Day.Band]) -> some View {
    DisclosureGroup(title) {
      if bands.isEmpty { Text("None") }
      ForEach(bands.indices, id: \.self) { index in
        let band = bands[index]
        Text("\(frequencyLabel(band.low)) to \(frequencyLabel(band.high))")
      }
    }
  }

  private func sightings(_ title: String, _ sightings: Day.Sightings) -> some View {
    DisclosureGroup("\(title) (\(sightings.total))") {
      if sightings.total == 0 { Text("None") }
      ForEach(sightings.items.indices, id: \.self) { index in
        let item = sightings.items[index]
        let label = item.value ?? item.hz.map(frequencyLabel) ?? item.t.formatted()
        if let link = item.link {
          NavigationLink(label) { ItemView(id: link) }
        } else {
          LabeledContent(label, value: item.t.formatted(date: .omitted, time: .standard))
        }
      }
    }
  }
}
