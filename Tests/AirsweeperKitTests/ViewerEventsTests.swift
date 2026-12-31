import Foundation
import Testing

@testable import AirsweeperKit

@Test func viewerEventFraming() throws {
  var parser = ViewerEventParser()
  var received: [ViewerEvent] = []
  for chunk in [
    ": keep alive\n\nevent: rea",
    "dy\r\ndata: {\"unread\":2}\r\n\r",
    "\nevent: job\ndata: {}\n\nevent: arrival\ndata: {}\n\n",
    "event: alert\ndata: {\n",
    "data: \"unread\":3}\n\nevent: alert\ndata: {\"unread\":-1}\n\n",
  ] {
    try parser.feed(Data(chunk.utf8)) { received.append($0) }
  }
  #expect(received == [.ready(unread: 2), .arrival, .alert(unread: 3)])
}

@Test func viewerEventSizeLimit() {
  var parser = ViewerEventParser()
  let bytes = Data(repeating: 32, count: 65_537)
  #expect(throws: ViewerError.unexpectedReply) {
    try parser.feed(bytes) { _ in }
  }
}
