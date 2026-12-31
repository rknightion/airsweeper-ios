import SwiftUI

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
