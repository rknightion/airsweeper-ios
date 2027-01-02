import SwiftUI
import UIKit

/// The standard toolbar button bridge drops the SwiftUI accessibility value.
struct FilterToolbarButton: UIViewRepresentable {
  let applied: Bool
  @Binding var isPresented: Bool

  func makeUIView(context: Context) -> UIButton {
    var configuration = UIButton.Configuration.plain()
    configuration.image = UIImage(systemName: "line.3.horizontal.decrease.circle")
    configuration.baseForegroundColor = .label
    configuration.contentInsets = .zero
    let button = UIButton(
      configuration: configuration, primaryAction: UIAction { _ in isPresented = true })
    button.isAccessibilityElement = true
    button.accessibilityLabel = String(localized: "Filters")
    return button
  }

  func updateUIView(_ button: UIButton, context: Context) {
    button.accessibilityValue = applied ? String(localized: "Applied") : String(localized: "None")
  }
}

struct FilterSectionTitle: View {
  let title: LocalizedStringKey

  init(_ title: LocalizedStringKey) { self.title = title }

  var body: some View {
    Text(title)
      .font(.headline)
      .foregroundStyle(Color.primary)
      .fixedSize(horizontal: false, vertical: true)
      .textCase(nil)
  }
}

extension View {
  /// Presented navigation content may not inherit the root fixture's text size.
  @ViewBuilder func filterFixtureTextSize() -> some View {
    #if DEBUG
      if ViewerFixture.selected == .largest {
        dynamicTypeSize(.accessibility5)
      } else {
        self
      }
    #else
      self
    #endif
  }
}
