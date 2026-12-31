import AirsweeperKit
import SwiftUI

struct NameSuggestionsView: View {
  let subject: String
  let changed: () -> Void
  @Environment(Library.self) private var library
  @State private var state = ReadState<Reply>()
  @State private var request = UUID()
  @State private var deciding = false
  @State private var current = false
  @State private var writeDenied = false
  @State private var message: String?
  @State private var refusing: NameSuggestions.Candidate?

  private enum Reply: Sendable {
    case available(NameSuggestions)
    case unavailable
  }

  var body: some View {
    List {
      ReadStatus(state: state) { reload() }
      if deciding { ProgressView("Sending decision") }
      if let message { Text(message) }
      switch state.value {
      case .available(let reply):
        let writable = reply.writable && !writeDenied
        if !writable { Text("This viewer is read-only.") }
        let proposals = reply.suggestions.first { $0.subject == subject }?.candidates ?? []
        if proposals.isEmpty { Text("No open suggestions.") }
        ForEach(proposals) { proposal in
          candidate(proposal, writable: writable)
        }
      case .unavailable:
        Text("Name suggestions are not available on this viewer.")
      case nil:
        EmptyView()
      }
    }
    .navigationTitle("Name suggestions")
    .reportChrome()
    .toolbar { Button("Refresh", systemImage: "arrow.clockwise") { reload() }.disabled(deciding) }
    .task(id: request) {
      await state.load {
        if let reply = try await library.viewer.nameSuggestions(for: subject) {
          return .available(reply)
        }
        return .unavailable
      }
      if !Task.isCancelled { current = state.error == nil }
    }
    .confirmationDialog(
      "Refuse this suggestion?",
      isPresented: Binding(
        get: { refusing != nil }, set: { if !$0 { refusing = nil } }
      ), presenting: refusing
    ) { proposal in
      Button("Refuse", role: .destructive) { decide(proposal, .refuse) }
    } message: { _ in
      Text("The same evidence will stay hidden on this viewer.")
    }
  }

  private func candidate(_ proposal: NameSuggestions.Candidate, writable: Bool) -> some View {
    Section {
      ReportHeading(title: proposal.name.map { "Suggested: \($0)" } ?? "Name withheld")
      Text(proposal.source)
      if !proposal.canAccept { Text("Background only. Cannot be used as a name.") }
      DisclosureGroup {
        reasons("For", proposal.for)
        reasons("Against", proposal.against)
      } label: {
        Text("Evidence").font(.body).fixedSize(horizontal: false, vertical: true)
      }
      if writable {
        if proposal.canAccept {
          Button {
            decide(proposal, .accept)
          } label: {
            Text("Accept name").font(.body).fixedSize(horizontal: false, vertical: true)
          }
          .accessibilityLabel(proposal.name.map { "Accept name: \($0)" } ?? "Accept name")
          .disabled(deciding || !current || state.loading)
        }
        Button(role: .destructive) {
          refusing = proposal
        } label: {
          Text("Refuse suggestion").font(.body).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityLabel(proposal.name.map { "Refuse suggestion: \($0)" } ?? "Refuse suggestion")
        .disabled(deciding || !current || state.loading)
      }
    }
  }

  private func reasons(_ title: String, _ lines: [String]) -> some View {
    VStack(alignment: .leading) {
      Text(title).font(.headline)
      ForEach(lines.indices, id: \.self) { Text(lines[$0]) }
    }
  }

  private func reload() {
    current = false
    request = UUID()
  }

  private func decide(_ proposal: NameSuggestions.Candidate, _ action: SuggestionAction) {
    guard current, !deciding, !writeDenied, !state.loading,
      case .available(let reply) = state.value,
      reply.writable,
      reply.suggestions.contains(where: { suggestion in
        suggestion.subject == subject
          && suggestion.candidates?.contains { $0.id == proposal.id } == true
      }), action == .refuse || proposal.canAccept
    else { return }
    deciding = true
    message = nil
    Task { @MainActor in
      do {
        switch try await library.viewer.decideNameSuggestion(proposal.id, action) {
        case .accepted:
          message = "Name accepted."
          changed()
        case .refused:
          message = "Suggestion refused."
        }
      } catch ViewerError.writeUnconfirmed {
        message =
          "The viewer did not confirm the decision. Check the refreshed suggestions and name before trying again."
        changed()
      } catch ViewerError.http(403, let problem)
        where problem?.code == "owner_required" || problem?.code == "read_only"
      {
        writeDenied = true
        message = problem?.message
      } catch {
        message = error.localizedDescription
        changed()
      }
      reload()
      deciding = false
    }
  }
}
