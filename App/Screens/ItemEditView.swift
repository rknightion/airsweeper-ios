import AirsweeperKit
import SwiftUI

struct ItemEdit: Identifiable {
  enum Field {
    case note(ItemRef, current: String?)
    case tag(ItemRef)
    case transcript(TranscriptEdit)
    case name(String, role: Identity.NameRole, value: String, current: String?)
    case favourite(ItemRef, enabled: Bool)
    case removeTag(ItemRef, name: String)

    var title: String {
      switch self {
      case .note: "Edit note"
      case .tag: "Add tag"
      case .transcript: "Correct transcript"
      case .name(_, let role, _, _): "Name \(role.rawValue)"
      case .favourite(_, let enabled): enabled ? "Star on viewer" : "Remove viewer star"
      case .removeTag: "Remove manual tag"
      }
    }

    var initial: String {
      switch self {
      case .note(_, let current), .name(_, _, _, let current): current ?? ""
      case .transcript(let transcript): transcript.saved ?? transcript.original
      default: ""
      }
    }

    func command(_ draft: String) -> Edit? {
      let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
      let value: String? = text.isEmpty ? nil : text
      switch self {
      case .note(let id, let current):
        return .note(id, was: current, value: value)
      case .tag(let id):
        guard let value, value.unicodeScalars.count <= 120 else { return nil }
        return .tag(id, name: value, enabled: true)
      case .transcript(let transcript): return transcript.correction(to: value)
      case .name(let id, _, _, let current):
        return .name(identity: id, was: current, value: value)
      case .favourite(let id, let enabled): return .favourite(id, enabled)
      case .removeTag(let id, let name): return .tag(id, name: name, enabled: false)
      }
    }
  }

  let id = UUID()
  let field: Field
}

struct ItemEditView: View {
  let field: ItemEdit.Field
  @Environment(Library.self) private var library
  @Environment(\.dismiss) private var dismiss
  @State private var submission = EditSubmission()
  @State private var draft: String
  @State private var originalCommand: Edit?
  @State private var confirmClose = false

  init(field: ItemEdit.Field) {
    self.field = field
    _draft = State(initialValue: field.initial)
  }

  var body: some View {
    Form {
      EditSheetClose(disabled: submission.busy) {
        if submission.uncertain { confirmClose = true } else { dismiss() }
      }
      WriteStatus(submission: submission) {
        submission.retry(then: finishIfSaved)
      }
      if case .conflict(let comparison) = submission.result {
        Section("Changed on the viewer") {
          Text("Someone saved a different version. Compare both versions before replacing it.")
          EditVersion(label: "Viewer version", value: comparison.current)
          EditVersion(label: "Your version", value: comparison.yours)
        }
        Section {
          if let replacement = originalCommand?.confirmedReplacement(comparison) {
            Button("Replace viewer version") { save(replacement) }
          }
          Button("Keep viewer version") { dismiss() }
        }
        .disabled(submission.busy)
      } else if !submission.uncertain {
        input.disabled(submission.busy)
        Section {
          Button("Save change") {
            if let command = field.command(draft) { save(command) }
          }
          .disabled(submission.busy || field.command(draft) == nil)
        }
      }
    }
    .navigationTitle(field.title)
    .navigationBarTitleDisplayMode(.inline)
    .interactiveDismissDisabled(submission.busy || submission.uncertain)
    .alert("Close without a confirmed save?", isPresented: $confirmClose) {
      Button("Close", role: .destructive) { dismiss() }
      Button("Stay here", role: .cancel) {}
    } message: {
      Text(
        "Check Recent changes before making a new request. This retry will no longer be available.")
    }
  }

  @ViewBuilder private var input: some View {
    switch field {
    case .note:
      Section {
        textField("Note")
      } footer: {
        hint("Leave blank to remove the note.")
      }
    case .tag:
      Section {
        TextField("Tag name", text: $draft)
          .accessibilityIdentifier("viewer-edit-text")
      } footer: {
        hint("Use up to 120 characters.")
      }
    case .transcript(let transcript):
      Section("Automatic transcript") { Text(transcript.original).textSelection(.enabled) }
      Section {
        textField("Corrected transcript")
      } footer: {
        hint("Leave blank to use the automatic transcript.")
      }
    case .name(_, let role, let value, _):
      Section(role == .radio ? "Radio" : "Talkgroup") { Text(value) }
      Section {
        TextField("Name", text: $draft)
          .accessibilityIdentifier("viewer-edit-text")
      } footer: {
        hint("Leave blank to remove the name.")
      }
    case .favourite(_, let enabled):
      Text(enabled ? "Star this item on the viewer." : "Remove this item’s star on the viewer.")
    case .removeTag(_, let name):
      Section("Manual tag") { Text(name) }
      Text("An automatic tag of the same name will stay on this item.")
    }
  }

  private func hint(_ text: LocalizedStringKey) -> some View {
    Text(text)
      .font(.footnote)
      .foregroundStyle(Color.primary)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func textField(_ title: String) -> some View {
    TextField(title, text: $draft, axis: .vertical)
      .lineLimit(3...8)
      .accessibilityIdentifier("viewer-edit-text")
  }

  private func save(_ command: Edit) {
    guard !submission.busy && !submission.uncertain else { return }
    if case .confirmed = submission.result { return }
    originalCommand = command
    submission.start(.save(command), using: library.viewer, then: finishIfSaved)
  }

  private func finishIfSaved() {
    if case .confirmed = submission.result { dismiss() }
  }
}

struct EditSheet<Content: View>: View {
  let parentTypeSize: DynamicTypeSize
  @ViewBuilder let content: () -> Content

  var body: some View {
    NavigationStack { content() }
      .modifier(EditControlTint())
      .transformEnvironment(\.dynamicTypeSize) { size in
        // Presentation can start with the system size rather than the presenting view's size.
        if parentTypeSize.isAccessibilitySize { size = max(size, parentTypeSize) }
      }
  }
}

struct EditSheetClose: View {
  let disabled: Bool
  let action: () -> Void

  var body: some View {
    Section {
      Button(action: action) {
        Text("Close")
          .font(.body)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 4)
      }
      .accessibilityIdentifier("viewer-edit-close")
      .disabled(disabled)
    }
  }
}

struct EditControlTint: ViewModifier {
  @Environment(\.colorScheme) private var scheme

  func body(content: Content) -> some View {
    content.tint(
      scheme == .dark
        ? Color(red: 0.45, green: 0.75, blue: 1)
        : Color(red: 0, green: 0.32, blue: 0.75))
  }
}

struct EditVersion: View {
  let label: String
  let value: Value

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(.headline)
      Text(value.display).textSelection(.enabled)
    }
    .accessibilityElement(children: .combine)
  }
}
