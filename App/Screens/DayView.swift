import AirsweeperKit
import SwiftUI

struct DayView: View {
  @Environment(Library.self) private var library
  @Environment(\.colorScheme) private var colorScheme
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
            .tint(colorScheme == .light ? Color(red: 0, green: 0.32, blue: 0.75) : nil)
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
                  DayConversationDuration(group: group)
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
