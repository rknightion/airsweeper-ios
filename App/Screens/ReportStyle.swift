import SwiftUI

struct ReportTitle: View {
  let title: String

  var body: some View {
    Text(title)
      .font(.title2.bold())
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.isHeader)
  }
}

/// Put headings in the content order and let them wrap even in a narrow list.
struct ReportHeading: View {
  let title: String

  var body: some View {
    Text(title)
      .font(.headline)
      .foregroundStyle(.primary)
      .textCase(nil)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.isHeader)
  }
}

/// Keep the relationship between a label and its value without squeezing both onto one line.
struct ReportFact: View {
  let label: String
  let value: String
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let layout =
      typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
    layout {
      Text(label).font(.body).fixedSize(horizontal: false, vertical: true)
      if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
      Text(value).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
    }
    .foregroundStyle(.primary)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
    .accessibilityValue(value)
  }
}

private struct ReportChrome: ViewModifier {
  @Environment(\.colorScheme) private var scheme

  func body(content: Content) -> some View {
    content
      .foregroundStyle(.primary)
      .tint(
        scheme == .dark
          ? Color(red: 0.47, green: 0.72, blue: 1) : Color(red: 0, green: 0.28, blue: 0.68)
      )
      // An opaque bar keeps partially scrolled text from showing beneath its controls.
      .toolbarBackground(Color(uiColor: .systemBackground), for: .navigationBar, .tabBar)
      .toolbarBackground(.visible, for: .navigationBar, .tabBar)
      .navigationBarTitleDisplayMode(.inline)
  }
}

extension View {
  func reportChrome() -> some View { modifier(ReportChrome()) }
}
