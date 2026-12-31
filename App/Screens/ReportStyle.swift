import SwiftUI

/// Detail responses are bounded. Keep their cards mounted when the text size changes
/// instead of recycling rows that move off screen as they grow.
struct ReportPage<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        content
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
    }
    .font(.body)
    .background(Color(uiColor: .systemGroupedBackground))
  }
}

struct ReportCard<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content

  var body: some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 12) {
        content
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, 4)
    } label: {
      ReportHeading(title: title)
    }
  }
}

struct ReportTitle: View {
  let title: String

  var body: some View {
    Text(title)
      .font(.title2)
      .bold()
      .accessibilityAddTraits(.isHeader)
  }
}

/// Put headings in the content order and let them wrap at larger text sizes.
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
      .font(.body)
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

  /// Outside a List, native button styling gives report links a visible affordance.
  func reportLinkStyle() -> some View { buttonStyle(.bordered).controlSize(.large) }
}
