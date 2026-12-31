import AirsweeperKit
import SwiftUI

/// Keep an identity without a public id visible, but do not guess a destination for it.
struct EntityLink: View {
  let id: String?
  let title: String
  var subtitle: String? = nil

  init(id: String?, title: String, subtitle: String? = nil) {
    self.id = id
    self.title = title
    self.subtitle = subtitle
  }

  init(identity: Identity) {
    self.init(id: identity.id, title: identity.display, subtitle: identity.role?.capitalized)
  }

  var body: some View {
    if let id, !id.isEmpty {
      NavigationLink {
        EntityView(id: id, title: title)
      } label: {
        label
      }
    } else {
      label
    }
  }

  private var label: some View {
    VStack(alignment: .leading) {
      Text(title)
      if let subtitle { Text(subtitle).foregroundStyle(.secondary) }
    }
    .accessibilityElement(children: .combine)
  }
}

struct EntityView: View {
  let id: String
  let title: String
  @Environment(Library.self) private var library
  @State private var state = ReadState<IdentityActivity>()
  @State private var request = UUID()

  var body: some View {
    List {
      ReadStatus(state: state) { request = UUID() }
      if let report = state.value {
        totals(report)
        contacts(report)
        Section("Activity by hour (UTC)") {
          if let hours = report.hoursUTC {
            EntityHours(hours: hours)
          } else {
            Text("Hourly activity is not available.")
          }
        }
        NavigationLink("Name suggestions") {
          NameSuggestionsView(subject: id) { request = UUID() }
        }
      }
    }
    .navigationTitle(state.value?.identity.display ?? title)
    .toolbar { Button("Refresh", systemImage: "arrow.clockwise") { request = UUID() } }
    .task(id: request) {
      await state.load {
        let reply = try await library.viewer.identityActivity(id)
        guard reply.identity.id == id else { throw ViewerError.unexpectedReply }
        return reply
      }
    }
  }

  private func totals(_ report: IdentityActivity) -> some View {
    Section("Totals") {
      if report.state != "exact" {
        Text("Totals may be out of date. Refresh for the latest activity.")
      } else if report.loading {
        Text("The viewer is still updating activity.")
      }
      LabeledContent("Items", value: report.events.formatted())
      ForEach(report.kinds) { kind in
        LabeledContent(kind.kind.capitalized, value: kind.events.formatted())
      }
      if let query = report.callSearch {
        NavigationLink("All calls") {
          SearchRows(query: query, scope: .calls).navigationTitle("All calls")
        }
        .accessibilityIdentifier("entity-all-calls")
      }
      if let first = report.first { LabeledContent("First heard", value: first.formatted()) }
      if let last = report.last { LabeledContent("Last heard", value: last.formatted()) }
    }
  }

  private func contacts(_ report: IdentityActivity) -> some View {
    Section("Contacts") {
      if report.met.isEmpty { Text("No contacts to show.") }
      if let count = report.metCount, count > report.met.count {
        Text("Showing \(report.met.count) of \(count) contacts.")
      }
      ForEach(report.met, id: \.id) { contact in
        EntityLink(
          id: contact.id, title: contact.display, subtitle: "\(contact.events) shared items")
      }
    }
  }
}
