import AirsweeperKit
import SwiftUI

struct FilterSheet: View {
  let calls: Bool
  @State var draft: SearchOptions
  let apply: (SearchOptions) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(Library.self) private var library
  @FocusState private var focus: NumberField?
  @State private var catalogue = ReadState<Catalogue>()
  @State private var searchChoices = ReadState<SearchFilterChoices>()
  @State private var callChoices = ReadState<CallFilterChoices>()
  @State private var tags = ReadState<[FilterChoice]>()
  @State private var wantsLatest = false
  @State private var latestProblem: String?

  private enum NumberField: Hashable { case frequency, belowMHz, minimumSeconds, belowSeconds, snr }

  var body: some View {
    NavigationStack {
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
      }
      .autocorrectionDisabled()
      .textInputAutocapitalization(.never)
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle("Filters")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          if focus != nil {
            Button("Done") { focus = nil }.accessibilityLabel("Hide keyboard")
          } else {
            Button("Apply") {
              apply(draft)
              dismiss()
            }.disabled(draft.validation != nil)
          }
        }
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
      .task(id: wantsLatest) { await loadLatestDay() }
    }
  }

  private var frequency: some View {
    Section {
      TextField(
        "Frequency in MHz",
        text: Binding(
          get: { draft.frequencyText() },
          set: {
            draft.frequency = ""
            draft.frequencyMHz = $0
          })
      )
      .accessibilityLabel("Frequency in MHz")
      .keyboardType(.decimalPad)
      .focused($focus, equals: .frequency)
      if let problem = draft.frequencyProblem { Text(problem).foregroundStyle(.primary) }
      TextField(
        "Below (MHz)",
        text: Binding(
          get: { draft.belowMHz },
          set: {
            let start = draft.frequencyText()
            draft.frequency = ""
            draft.frequencyMHz = start
            draft.belowMHz = $0
          })
      )
      .keyboardType(.decimalPad)
      .focused($focus, equals: .belowMHz)
      Menu("UK band presets") {
        ForEach(FrequencyBand.allCases, id: \.self) { band in
          Button(band.rawValue) { draft.setFrequency(band) }
        }
      }
    } header: {
      Text("Frequency")
    } footer: {
      Text("Leave Below empty for one frequency, or enter both ends for a range.")
    }
  }

  private var measurements: some View {
    Section("Length and strength") {
      TextField("Length at least (seconds)", text: $draft.minimumSeconds)
        .keyboardType(.decimalPad).focused($focus, equals: .minimumSeconds)
      TextField("Length below (seconds)", text: $draft.belowSeconds)
        .keyboardType(.decimalPad).focused($focus, equals: .belowSeconds)
      if let problem = draft.lengthProblem { Text(problem) }
      TextField("Minimum signal-to-noise ratio (dB)", text: $draft.minimumSNR)
        .keyboardType(.numbersAndPunctuation).focused($focus, equals: .snr)
      if let problem = draft.strengthProblem { Text(problem) }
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
    Section("Channel and tags") {
      choiceLink("Signal types", options: types, selected: $draft.typeChoices, legacy: $draft.type)
      choiceLink(
        "Receivers", options: searchChoices.value?.receivers.map(\.choice) ?? [],
        selected: $draft.receiverChoices, legacy: $draft.receiver)
      choiceLink("Tags", options: tags.value ?? [], selected: $draft.tagChoices, legacy: $draft.tag)
      identityLink("Talkgroup", kind: .talkgroup, selected: $draft.talkgroup)
      identityLink("Radio", kind: .radio, selected: $draft.radio)
      TextField("Other radio or group identity", text: $draft.identity)
      if let problem = draft.choiceProblem { Text(problem) }
      if searchChoices.error != nil || tags.error != nil {
        Text("Some lists are unavailable. You can still enter a filter manually.")
      }
    }
  }

  private func choiceLink(
    _ title: String, options: [FilterChoice], selected: Binding<[FilterChoice]>,
    legacy: Binding<String>
  ) -> some View {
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
    return NavigationLink {
      TypePicker(title: title, options: options, selection: selection, manual: true)
    } label: {
      LabeledContent(title, value: selection.wrappedValue.map(\.title).joined(separator: ", "))
    }
    .accessibilityIdentifier("filter-choices-\(title)")
  }

  private func identityLink(
    _ title: String, kind: CallIdentityKind, selected: Binding<FilterChoice?>
  )
    -> some View
  {
    NavigationLink {
      IdentityPicker(
        title: title, kind: kind, initial: callChoices.value, selected: selected)
    } label: {
      LabeledContent(title, value: selected.wrappedValue?.title ?? "")
    }
    .accessibilityIdentifier("filter-choices-\(title)")
  }

  private var time: some View {
    Section("Time on this phone") {
      Menu("Time presets") {
        ForEach(SearchTimePreset.allCases, id: \.self) { preset in
          Button(preset.rawValue) {
            resetTimeRequest()
            draft.setTime(preset, now: .now, calendar: .current)
          }
        }
      }
      Button("Latest recorded day") {
        latestProblem = nil
        wantsLatest = true
      }.disabled(wantsLatest)
      if wantsLatest { ProgressView("Finding the latest recorded day") }
      if let latestProblem { Text(latestProblem) }
      TimeEdge(title: "From", date: timeEdge($draft.from))
      TimeEdge(title: "Before", date: timeEdge($draft.to))
      if let problem = draft.timeProblem { Text(problem) }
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
    wantsLatest = false
    latestProblem = nil
  }

  private func loadLatestDay() async {
    guard wantsLatest else { return }
    do {
      let day = try await library.viewer.day()
      try Task.checkCancellation()
      guard wantsLatest else { return }
      if !draft.setLatestDay(day) { latestProblem = "The viewer has no latest recorded day." }
    } catch is CancellationError {
      return
    } catch {
      guard wantsLatest, !Task.isCancelled else { return }
      latestProblem = "The latest day is unavailable. You can still choose dates."
    }
    wantsLatest = false
  }

  private var match: some View {
    Section("Match") {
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
    }
  }

  private var checks: some View {
    Section(calls ? "Digital calls" : "Checks") {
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
