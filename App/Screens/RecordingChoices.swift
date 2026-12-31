import AirsweeperKit
import SwiftUI

struct RecordingChoices: View {
  let choices: [ItemRef]
  var body: some View {
    ForEach(choices, id: \.self) { choice in
      NavigationLink {
        ItemView(id: choice)
      } label: {
        Text("Recording \(choice.recording)")
      }
    }
  }
}
