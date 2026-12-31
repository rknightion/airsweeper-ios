import AirsweeperKit
import SwiftUI

struct AudioOptions: View {
  let id: ItemRef
  @Environment(Library.self) private var library
  @State private var audio = ReadState<AudioState>()
  @State private var request = UUID()

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      ReadStatus(state: audio) { request = UUID() }
      if let sound = audio.value {
        if sound.original.available {
          PlayButton(id: id)
        } else {
          Text(sound.original.message ?? "Audio unavailable")
          Button("Check again") { request = UUID() }
        }
        if sound.cleaned.available { PlayButton(id: id, copy: .cleaned) }
      }
    }
    .buttonStyle(.bordered)
    .task(id: request) { await audio.load { try await library.viewer.audioState(id) } }
  }
}
