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
      Section {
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
              HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "xmark")
                  .font(.caption.weight(.semibold))
                  .accessibilityHidden(true)
                Text(chip.title)
                  .fixedSize(horizontal: false, vertical: true)
                  .multilineTextAlignment(.leading)
              }
              .font(.body)
              .foregroundStyle(Color.primary)
              .padding(.horizontal, 12)
              .padding(.vertical, 4)
              .frame(minHeight: 44, alignment: .leading)
              .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
              .overlay {
                RoundedRectangle(cornerRadius: 12)
                  .strokeBorder(Color.primary.opacity(0.55))
                  .allowsHitTesting(false)
                  .accessibilityHidden(true)
              }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(chip.title)")
          }
        }
        Button(action: clear) {
          Label("Clear all filters", systemImage: "xmark.circle")
            .font(.body)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Color.primary)
            .frame(minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
      } header: {
        FilterSectionTitle("Active filters")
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
        .tint(Color.primary)
    }
  }
}
