import AirsweeperKit
import SwiftUI

struct DayView: View {
  @Environment(Library.self) private var library
  @State private var state = ReadState<Day>()
  @State private var date: String?
  @State private var words = ""
  @State private var submitted = ""
  @State private var request = UUID()

  var body: some View {
    List {
      ReadStatus(state: state) { request = UUID() }
      if let day = state.value {
        Section {
          DatePicker(
            "London date",
            selection: Binding(
              get: { day.pickerDate }, set: { select(Day.dateLabel($0)) }
            ), displayedComponents: .date
          )
          .environment(\.timeZone, .gmt)
          if !day.calendar.isEmpty {
            Menu("Recorded dates this month") {
              ForEach(day.calendar, id: \.self) { label in
                Button(label) { select(label) }
              }
            }
          }
          Button("Latest recording day") { select(nil) }
        }
        if let page = day.page {
          if day.loading { Text("The viewer is still updating this day.") }
          if page.incomplete > 0 { Text("\(page.incomplete) incomplete recordings") }
          Section("Recorded activity") {
            LabeledContent("Recordings", value: page.recordings.formatted())
            if page.seconds > 0 {
              LabeledContent("Time covered", value: Duration.seconds(page.seconds).formatted())
            }
            activity(day, .call, "Calls", page.counts.call)
            activity(day, .message, "Messages", page.counts.message)
            activity(day, .signal, "Signals", page.counts.signal)
            activity(day, .frame, "Frames", page.counts.frame)
            LabeledContent("Positions", value: page.counts.positions.formatted())
          }
          Section("Conversations") {
            TextField("Find words in calls", text: $words).submitLabel(.search)
              .onSubmit { search() }
            if words.count > 80 {
              Text("Choose up to 80 characters.")
            } else {
              Button("Find in this day") { search() }
            }
            if let matches = page.matches {
              Button("Clear word search") {
                words = ""
                search()
              }
              if matches.isEmpty { Text("No matching calls") }
            }
            ForEach(page.matches ?? page.conversations) { group in
              NavigationLink {
                ConversationView(id: group.id, query: day.search())
              } label: {
                VStack(alignment: .leading) {
                  Text(group.t.formatted(date: .omitted, time: .standard))
                  Text("\(group.calls) calls · \(group.speakers) speakers")
                  Text(frequencyLabel(group.hz)).foregroundStyle(.secondary)
                  if group.longest { Text("Longest conversation") }
                  if group.most { Text("Most speakers") }
                }.accessibilityElement(children: .combine)
              }
            }
          }
          DayDetails(day: day, page: page)
          if let built = day.built {
            Text("Prepared \(built.formatted())").font(.footnote).foregroundStyle(.secondary)
          }
        } else if day.state == "pending" {
          Text("The viewer is preparing this day. Refresh shortly.")
        } else {
          Text(day.loading ? "No recordings loaded for this day yet." : "No recordings this day.")
        }
      }
    }
    .navigationTitle("Daily summary")
    .toolbar {
      Button("Refresh", systemImage: "arrow.clockwise") { request = UUID() }
    }
    .task(id: request) {
      await state.load {
        try await library.viewer.day(date: date, words: submitted.isEmpty ? nil : submitted)
      }
    }
  }

  private func select(_ label: String?) {
    date = label
    request = UUID()
  }

  private func search() {
    guard words.count <= 80 else { return }
    submitted = words.trimmingCharacters(in: .whitespacesAndNewlines)
    select(state.value?.date)
  }

  private func activity(_ day: Day, _ kind: Kind, _ title: String, _ count: Int) -> some View {
    NavigationLink {
      SearchRows(query: day.search(kind: kind), scope: .everything).navigationTitle(title)
    } label: {
      LabeledContent(title, value: count.formatted())
    }
  }
}

private struct DayDetails: View {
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
