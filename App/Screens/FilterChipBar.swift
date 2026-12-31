import AirsweeperKit
import SwiftUI

/// Place at the start of the results list. The owner of the query keeps the selected order.
struct FilterChipBar: View {
  let chips: [FilterChip]
  let remove: (FilterChip.ID) -> Void
  let clear: () -> Void
  @Environment(\.dynamicTypeSize) private var textSize

  var body: some View {
    if !chips.isEmpty {
      Section("Active filters") {
        LazyVGrid(
          columns: textSize.isAccessibilitySize
            ? [GridItem(.flexible(), alignment: .leading)]
            : [GridItem(.adaptive(minimum: 145), alignment: .leading)],
          alignment: .leading, spacing: 4
        ) {
          ForEach(chips) { chip in
            Button {
              remove(chip.id)
            } label: {
              Label(chip.title, systemImage: "xmark").multilineTextAlignment(.leading)
                .frame(minHeight: 36)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .accessibilityLabel("Remove \(chip.title)")
          }
        }
        Button("Clear all filters", systemImage: "xmark.circle", action: clear)
      }
    }
  }
}

struct FilterDateSuggestion: View {
  let error: ViewerError?
  let apply: (Problem.Dates) -> Void

  var body: some View {
    if case .http(_, let problem?) = error, let dates = problem.suggest, dates.from < dates.to {
      Button("Use suggested dates", systemImage: "calendar") { apply(dates) }
    }
  }
}
