import AirsweeperKit
import SwiftUI

struct OrderedResults: View {
  let query: Search
  let scope: Scope
  let groups: Binding<Bool>?
  let applied: String
  let clear: (() -> Void)?
  let chips: [FilterChip]
  let removeChip: ((FilterChip.ID) -> Void)?
  let useSuggestedDates: ((Problem.Dates) -> Void)?
  @AppStorage private var order: String
  @AppStorage private var speech: Bool
  @AppStorage private var includeShort: Bool
  @State private var savedDraft: SavedSearchDraft?

  private struct SavedSearchDraft: Identifiable {
    let id = UUID()
    let query: Search
  }

  init(
    query: Search, scope: Scope, groups: Binding<Bool>?, applied: String,
    clear: (() -> Void)?, chips: [FilterChip] = [], removeChip: ((FilterChip.ID) -> Void)? = nil,
    useSuggestedDates: ((Problem.Dates) -> Void)? = nil
  ) {
    self.query = query
    self.scope = scope
    self.groups = groups
    self.applied = applied
    self.clear = clear
    self.chips = chips
    self.removeChip = removeChip
    self.useSuggestedDates = useSuggestedDates
    let key = "results.\(scope.rawValue)"
    _order = AppStorage(wrappedValue: "", "\(key).order")
    _speech = AppStorage(wrappedValue: false, "\(key).speech")
    _includeShort = AppStorage(wrappedValue: false, "\(key).includeShort")
  }

  private var ordered: Search {
    query.ordered(
      ResultOrder(rawValue: order), scope: scope, speech: speech, includeShort: includeShort)
  }

  var body: some View {
    let appliedQuery = ordered
    let saveSearch: (() -> Void)? =
      scope == .conversations
      ? nil : { savedDraft = SavedSearchDraft(query: appliedQuery) }
    SearchRows(
      query: appliedQuery, scope: scope, groups: groups, applied: applied, clear: clear,
      controls: OrderControls(
        scope: scope, order: $order, speech: $speech, includeShort: $includeShort,
        saveSearch: saveSearch),
      chips: chips, removeChip: removeChip, useSuggestedDates: useSuggestedDates
    )
    .id([order, String(speech), String(includeShort)])
    .navigationBarTitleDisplayMode(.inline)
    .sheet(item: $savedDraft) { SaveSearchSheet(query: $0.query) }
  }
}

struct OrderControls: View {
  let scope: Scope
  @Binding var order: String
  @Binding var speech: Bool
  @Binding var includeShort: Bool
  let saveSearch: (() -> Void)?
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    Group {
      if size.isAccessibilitySize {
        VStack { buttons }
      } else {
        ViewThatFits(in: .horizontal) {
          HStack { buttons }.fixedSize(horizontal: true, vertical: false)
          VStack { buttons }
        }
      }
    }
    .buttonStyle(.bordered)
    .tint(Color.primary)
    .font(.subheadline)
    .frame(maxWidth: .infinity)
    .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
  }

  @ViewBuilder private var buttons: some View {
    Menu {
      Picker("Order", selection: $order) {
        Text("Viewer order").tag("")
        ForEach(
          ResultOrder.choices(in: scope == .conversations ? .conversations : .search),
          id: \.self
        ) { choice in
          Text(choice.title).tag(choice.rawValue)
        }
      }
      if scope != .everything {
        Toggle("Include short and silent calls", isOn: $includeShort)
      }
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "arrow.up.arrow.down")
        Text(ResultOrder(rawValue: order)?.title ?? "Viewer order")
          .fixedSize(horizontal: false, vertical: true)
          .padding(2)
      }
    }
    .accessibilityIdentifier("result-order")
    if scope != .everything {
      Toggle(isOn: $speech) {
        if speech {
          Label("With speech", systemImage: "checkmark")
        } else {
          Text("With speech")
        }
      }
      .toggleStyle(.button)
      .accessibilityIdentifier("result-speech")
    }
    if let saveSearch { SavedSearchAction(action: saveSearch) }
  }
}
