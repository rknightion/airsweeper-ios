import AirsweeperKit
import SwiftUI

struct TimeEdge: View {
  let title: String
  @Binding var date: Date?

  var body: some View {
    Toggle(
      title,
      isOn: Binding(
        get: { date != nil },
        set: { date = $0 ? Calendar.current.dateInterval(of: .minute, for: Date())?.start : nil }))
    if date != nil {
      DatePicker(
        "\(title) date and time", selection: Binding(get: { date ?? Date() }, set: { date = $0 })
      ).labelsHidden()
    }
  }
}
