import AirsweeperKit
import ImageIO
import SwiftUI

struct ItemPictureLink: View {
  let item: Item

  var body: some View {
    if !item.encrypted, item.id.key.count == 64,
      ["type:hrpt", "type:lrpt", "type:sstv", "type:wefax"].contains(item.guideID ?? "")
    {
      NavigationLink {
        PictureView(id: item.id)
      } label: {
        Label("View picture", systemImage: "photo")
      }
      .accessibilityIdentifier("item-picture")
    }
  }
}

private struct PictureView: View {
  let id: ItemRef
  @Environment(Library.self) private var library
  @State private var picture = ReadState<Picture>()
  @State private var attempt = UUID()

  private enum Picture: Sendable {
    case unavailable
    case image(CGImage)
  }

  var body: some View {
    Group {
      switch picture.value {
      case .image(let image): ZoomablePicture(image: image)
      case .unavailable:
        ContentUnavailableView(
          "Picture unavailable", systemImage: "photo",
          description: Text("This viewer has no picture for this item or cannot serve pictures."))
      case nil:
        VStack(spacing: 12) {
          ReadStatus(state: picture) { attempt = UUID() }
        }
        .padding()
      }
    }
    .navigationTitle("Picture")
    .navigationBarTitleDisplayMode(.inline)
    .task(id: attempt) {
      await picture.load {
        guard let png = try await library.viewer.picture(id) else { return .unavailable }
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
          CGImageSourceGetCount(source) == 1,
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw ViewerError.unexpectedReply }
        return .image(image)
      }
    }
  }
}

private struct ZoomablePicture: View {
  let image: CGImage
  @State private var zoom: CGFloat = 1
  @GestureState private var magnification: CGFloat = 1

  var body: some View {
    VStack(spacing: 12) {
      GeometryReader { space in
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let fit = min(space.size.width / width, space.size.height / height)
        let display = fit * bounded(zoom * magnification)
        ScrollView([.horizontal, .vertical]) {
          Image(image, scale: 1, label: Text("Decoded picture"))
            .resizable()
            .frame(width: width * display, height: height * display)
            .accessibilityIdentifier("decoded-picture")
            .frame(minWidth: space.size.width, minHeight: space.size.height)
        }
        .scrollBounceBehavior(.basedOnSize)
        .simultaneousGesture(
          MagnifyGesture()
            .updating($magnification) { value, state, _ in state = value.magnification }
            .onEnded { zoom = bounded(zoom * $0.magnification) }
        )
      }
      HStack {
        Button {
          zoom = bounded(zoom / 2)
        } label: {
          Label("Zoom out", systemImage: "minus.magnifyingglass").frame(minWidth: 44, minHeight: 44)
        }
        .disabled(zoom <= 1)
        Text(Double(zoom).formatted(.percent))
          .accessibilityLabel("Zoom")
          .accessibilityValue(Double(zoom).formatted(.percent))
          .accessibilityIdentifier("picture-zoom")
        Button {
          zoom = bounded(zoom * 2)
        } label: {
          Label("Zoom in", systemImage: "plus.magnifyingglass").frame(minWidth: 44, minHeight: 44)
        }
        .disabled(zoom >= 8)
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.bordered)
    }
    .padding()
  }

  private func bounded(_ scale: CGFloat) -> CGFloat { min(8, max(1, scale)) }
}
