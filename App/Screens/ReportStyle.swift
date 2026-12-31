import SwiftUI

struct ReportTitle: View {
  let title: String

  var body: some View {
    Text(title)
      .font(.title2)
      .bold()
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
      .accessibilityAddTraits(.isHeader)
  }
}

/// Sentence order gives long values the whole row width when they wrap.
struct ReportFact: View {
  let label: String
  let value: String

  var body: some View {
    Text("\(label): \(value)")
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
      // Pushed reports use Back. An opaque toolbar background alone does not stop
      // the floating tab bar from covering rows on newer iOS versions.
      .toolbar(.hidden, for: .tabBar)
      .toolbarBackground(Color(uiColor: .systemBackground), for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
      .navigationBarTitleDisplayMode(.inline)
  }
}

extension View {
  func reportChrome() -> some View { modifier(ReportChrome()) }
}
