import AirsweeperKit
import SwiftUI
import UIKit

struct FilterSheet: View {
  let calls: Bool
  @State var draft: SearchOptions
  let apply: (SearchOptions) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var textSize
  @Environment(Library.self) private var library
  @FocusState private var focus: Field?
  @ScaledMetric(relativeTo: .body) private var editorHeight: CGFloat = 30
  @State private var catalogue = ReadState<Catalogue>()
  @State private var searchChoices = ReadState<SearchFilterChoices>()
  @State private var callChoices = ReadState<CallFilterChoices>()
  @State private var tags = ReadState<[FilterChoice]>()
  @State private var choicePage: ChoicePage?
  @State private var latestRequest: UUID?
  @State private var latestProblem: String?

  private var canApply: Bool { latestRequest == nil && draft.validation == nil }

  private enum Field: Hashable {
    case frequency, belowMHz, minimumSeconds, belowSeconds, snr, identity

    var keyboard: UIKeyboardType {
      switch self {
      case .snr: .numbersAndPunctuation
      case .identity: .default
      default: .decimalPad
      }
    }
  }

  private enum ChoicePage: String, CaseIterable {
    case types = "Signal types"
    case receivers = "Receivers"
    case tags = "Tags"
    case talkgroup = "Talkgroup"
    case radio = "Radio"
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        actions
        form
      }
      .navigationTitle("Filters")
      .navigationBarTitleDisplayMode(.inline)
      .navigationDestination(item: $choicePage) { page in
        choicePicker(page)
      }
      .task {
        await searchChoices.load { try await library.viewer.searchFilterChoices() }
        if searchChoices.error != nil {
          await catalogue.load { try await library.viewer.catalogue() }
        }
      }
      .task {
        if calls { await callChoices.load { try await library.viewer.callFilterChoices() } }
      }
      .task { await tags.load { try await library.viewer.filterTagChoices() } }
    }
    .task(id: latestRequest) { [request = latestRequest] in
      if let request { await loadLatestDay(request) }
    }
  }

  private var form: some View {
    Form {
      frequency
      measurements
      choices
      time
      match
      checks
      Button("Reset filters") {
        resetTimeRequest()
        draft = SearchOptions()
      }
      .tint(Color.primary)
    }
    .autocorrectionDisabled()
    .textInputAutocapitalization(.never)
    .scrollDismissesKeyboard(.interactively)
  }

  private var actions: some View {
    let stack = textSize.isAccessibilitySize
    // Keep the same accessible controls when Dynamic Type changes their layout.
    let layout =
      stack
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 8))
    return layout {
      cancelAction
        .frame(maxWidth: stack ? nil : .infinity, alignment: .leading)
      confirmationAction
        .frame(maxWidth: stack ? nil : .infinity, alignment: .trailing)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .buttonStyle(.plain)
    .foregroundStyle(Color.primary)
    .padding(.horizontal, 20)
    .padding(.vertical, 4)
    .background(Color(uiColor: .systemBackground))
  }

  private var cancelAction: some View {
    Button {
      resetTimeRequest()
      dismiss()
    } label: {
      actionTitle("Cancel")
    }
  }

  @ViewBuilder private var confirmationAction: some View {
    if focus != nil {
      Button {
        focus = nil
      } label: {
        actionTitle("Done")
      }
      .accessibilityLabel("Hide keyboard")
    } else {
      Button {
        guard canApply else { return }
        apply(draft)
        dismiss()
      } label: {
        actionTitle("Apply")
      }
      .disabled(!canApply)
    }
  }

  private func actionTitle(_ title: LocalizedStringKey) -> some View {
    Text(title)
      .font(.body.weight(.semibold))
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 12)
      .padding(.vertical, 4)
      .frame(minHeight: 44)
      .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
      .overlay {
        RoundedRectangle(cornerRadius: 12)
          .strokeBorder(Color.primary.opacity(0.55))
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
  }

  private func field(
    _ title: LocalizedStringKey, text: Binding<String>, focus key: Field,
    help: LocalizedStringKey? = nil
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityHidden(true)
      TextField("", text: text)
        .accessibilityLabel(title)
        .keyboardType(key.keyboard)
        .focused($focus, equals: key)
        .padding(.horizontal, 8)
        .frame(minHeight: max(44, editorHeight))
        .overlay {
          RoundedRectangle(cornerRadius: 8)
            .strokeBorder(Color.primary.opacity(0.55))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
      if let help {
        Text(help)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .font(.body)
    .foregroundStyle(Color.primary)
  }

  private var frequency: some View {
    Section {
      field(
        "Frequency in MHz",
        text: Binding(
          get: { draft.frequencyText() },
          set: {
            draft.frequency = ""
            draft.frequencyMHz = $0
          }),
        focus: .frequency,
        help: "One frequency: leave Below empty."
      )
      if let problem = draft.frequencyProblem {
        Text(problem).fixedSize(horizontal: false, vertical: true)
      }
      field(
        "Below (MHz)",
        text: Binding(
          get: { draft.belowMHz },
          set: {
            let start = draft.frequencyText()
            draft.frequency = ""
            draft.frequencyMHz = start
            draft.belowMHz = $0
          }),
        focus: .belowMHz,
        help: "Range: fill in both fields."
      )
      Menu("UK band presets") {
        ForEach(FrequencyBand.allCases, id: \.self) { band in
          Button(band.rawValue) { draft.setFrequency(band) }
        }
      }
      .tint(Color.primary)
    } header: {
      FilterSectionTitle("Frequency")
    }
  }

  private var measurements: some View {
    Section {
      field("Length at least (seconds)", text: $draft.minimumSeconds, focus: .minimumSeconds)
      field("Length below (seconds)", text: $draft.belowSeconds, focus: .belowSeconds)
      if let problem = draft.lengthProblem { Text(problem) }
      field("Minimum signal-to-noise ratio (dB)", text: $draft.minimumSNR, focus: .snr)
      if let problem = draft.strengthProblem { Text(problem) }
    } header: {
      FilterSectionTitle("Length and strength")
    }
  }

  private var types: [FilterChoice] {
    if calls, let types = callChoices.value?.types { return types.map(\.choice) }
    if let types = searchChoices.value?.types { return types.map(\.choice) }
    return catalogue.value?.entries.compactMap { entry in
      entry.type.map { FilterChoice($0, title: entry.name) }
    } ?? []
  }

  private var choices: some View {
    Section {
      ForEach(ChoicePage.allCases, id: \.self) { page in
        choiceRow(page)
      }
      field("Other radio or group identity", text: $draft.identity, focus: .identity)
      if let problem = draft.choiceProblem { Text(problem) }
      if searchChoices.error != nil || tags.error != nil {
        Text("Some lists are unavailable. You can still enter a filter manually.")
      }
    } header: {
      FilterSectionTitle("Channel and tags")
    }
  }

  private enum ChoiceSource {
    case list([FilterChoice], Binding<[FilterChoice]>)
    case identity(CallIdentityKind, Binding<FilterChoice?>)

    var summary: String {
      switch self {
      case .list(_, let selection): selection.wrappedValue.map(\.title).joined(separator: ", ")
      case .identity(_, let selection): selection.wrappedValue?.title ?? ""
      }
    }
  }

  private func choiceSource(_ page: ChoicePage) -> ChoiceSource {
    switch page {
    case .types:
      return choiceList(types, selected: $draft.typeChoices, legacy: $draft.type)
    case .receivers:
      return choiceList(
        searchChoices.value?.receivers.map(\.choice) ?? [], selected: $draft.receiverChoices,
        legacy: $draft.receiver)
    case .tags:
      return choiceList(tags.value ?? [], selected: $draft.tagChoices, legacy: $draft.tag)
    case .talkgroup:
      return .identity(.talkgroup, $draft.talkgroup)
    case .radio:
      return .identity(.radio, $draft.radio)
    }
  }

  private func choiceList(
    _ options: [FilterChoice], selected: Binding<[FilterChoice]>, legacy: Binding<String>
  ) -> ChoiceSource {
    let selection = Binding(
      get: {
        let saved = legacy.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if saved.isEmpty || selected.wrappedValue.contains(where: { $0.id == saved }) {
          return selected.wrappedValue
        }
        return selected.wrappedValue + [options.first { $0.id == saved } ?? FilterChoice(saved)]
      },
      set: {
        legacy.wrappedValue = ""
        selected.wrappedValue = $0
      })
    return .list(options, selection)
  }

  @ViewBuilder private func choicePicker(_ page: ChoicePage) -> some View {
    switch choiceSource(page) {
    case .list(let options, let selection):
      TypePicker(title: page.rawValue, options: options, selection: selection, manual: true)
    case .identity(let kind, let selection):
      IdentityPicker(
        title: page.rawValue, kind: kind, initial: callChoices.value, selected: selection)
    }
  }

  private func choiceRow(_ page: ChoicePage) -> some View {
    let title = page.rawValue
    let value = choiceSource(page).summary
    // Keep the accessibility identity and hit area on the control that opens the picker.
    return Button {
      choicePage = page
    } label: {
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.body)
          if !value.isEmpty { Text(value).font(.subheadline) }
        }
        .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Image(systemName: "chevron.forward")
          .font(.footnote.weight(.semibold))
          .accessibilityHidden(true)
      }
      .foregroundStyle(Color.primary)
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(title))
    .accessibilityValue(Text(value.isEmpty ? "None selected" : value))
    .accessibilityIdentifier("filter-choices-\(title)")
  }

  private var time: some View {
    Section {
      Menu("Time presets") {
        ForEach(SearchTimePreset.allCases, id: \.self) { preset in
          Button(preset.rawValue) {
            resetTimeRequest()
            draft.setTime(preset, now: .now, calendar: .current)
          }
        }
      }
      .tint(Color.primary)
      Button("Latest recorded day") {
        guard latestRequest == nil else { return }
        latestProblem = nil
        latestRequest = UUID()
      }
      .tint(Color.primary)
      .disabled(latestRequest != nil)
      if latestRequest != nil { ProgressView("Finding the latest recorded day") }
      if let latestProblem { Text(latestProblem) }
      TimeEdge(title: "From", date: timeEdge($draft.from))
      TimeEdge(title: "Before", date: timeEdge($draft.to))
      if let problem = draft.timeProblem { Text(problem) }
    } header: {
      FilterSectionTitle("Time on this phone")
    }
  }

  private func timeEdge(_ value: Binding<Date?>) -> Binding<Date?> {
    Binding(
      get: { value.wrappedValue },
      set: {
        resetTimeRequest()
        value.wrappedValue = $0
      })
  }

  private func resetTimeRequest() {
    latestRequest = nil
    latestProblem = nil
  }

  private func loadLatestDay(_ request: UUID) async {
    guard latestRequest == request else { return }
    // An explicit date edit or a newer lookup can supersede this task before it finishes.
    defer { if latestRequest == request { latestRequest = nil } }
    do {
      let day = try await library.viewer.day()
      try Task.checkCancellation()
      guard latestRequest == request else { return }
      if !draft.setLatestDay(day) { latestProblem = "The viewer has no latest recorded day." }
    } catch is CancellationError {
      return
    } catch {
      guard latestRequest == request, !Task.isCancelled else { return }
      latestProblem = "The latest day is unavailable. You can still choose dates."
    }
  }

  private var match: some View {
    Section {
      if !calls {
        Picker("Kind", selection: $draft.kind) {
          Text("Any").tag(Kind?.none)
          ForEach(Kind.allCases, id: \.self) { kind in
            Text(kind.rawValue.capitalized).tag(Optional(kind))
          }
        }
      }
      Toggle("Allow spelling variations", isOn: $draft.fuzzy)
      Toggle("Has audio", isOn: $draft.audio)
      Toggle("Viewer favourite", isOn: $draft.favourite)
      Toggle("Has a note", isOn: $draft.note)
    } header: {
      FilterSectionTitle("Match")
    }
  }

  private var checks: some View {
    Section {
      Picker("Encryption", selection: $draft.encrypted) {
        Text("Any").tag(Bool?.none)
        Text("Clear").tag(Optional(false))
        Text("Encrypted").tag(Optional(true))
      }
      if calls {
        Picker("Status", selection: $draft.status) {
          Text("Any").tag(DigitalCallStatus?.none)
          ForEach(DigitalCallStatus.allCases, id: \.self) { status in
            Text(status.title).tag(Optional(status))
          }
        }
        numberPicker("Slot", selection: $draft.slot, values: 1...2)
        numberPicker("Colour code", selection: $draft.colourCode, values: 0...15)
      } else {
        Toggle("Include routine frames", isOn: $draft.routine)
        Picker("Check", selection: $draft.checked) {
          Text("Any").tag(Check?.none)
          Text("Passed").tag(Optional(Check.passed))
          Text("Failed").tag(Optional(Check.failed))
          Text("No check").tag(Optional(Check.none))
        }
      }
    } header: {
      FilterSectionTitle(calls ? "Digital calls" : "Checks")
    }
  }

  private func numberPicker(_ title: String, selection: Binding<Int?>, values: ClosedRange<Int>)
    -> some View
  {
    Picker(title, selection: selection) {
      Text("Any").tag(Int?.none)
      ForEach(values, id: \.self) { value in Text(value.formatted()).tag(Optional(value)) }
    }
  }
}
