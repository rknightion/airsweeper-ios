import AirsweeperKit
import SwiftUI

struct PlayButton: View {
  let id: ItemRef
  var copy = AudioCopy.original
  var channel: Int? = nil
  @Environment(Library.self) private var library
  @Environment(CallPlayer.self) private var player

  var body: some View {
    Button(copy == .original ? "Play call" : "Play cleaned audio", systemImage: "play.fill") {
      let frequency = channel
      player.start(
        Playback([id], copy: copy), using: library.viewer, history: library.listening,
        channel: { _ in frequency })
    }
  }
}
