#if DEBUG
  import Foundation

  /// Opt-in data for the conversation UI tests. The shared fixture dispatches to this before its canned replies.
  enum ConversationFixture {
    private static let recording = String(repeating: "a", count: 32)
    private static func key(_ digit: String) -> String { String(repeating: digit, count: 64) }
    private static let pause = FirstEarlierReply()

    private actor FirstEarlierReply {
      private var used = false

      func hold() async {
        guard !used else { return }
        used = true
        // Simulate a transport which has not yet acknowledged cancellation.
        await withCheckedContinuation { continuation in
          DispatchQueue.global().asyncAfter(deadline: .now() + 25) { continuation.resume() }
        }
      }
    }

    static func response(for url: URL) async -> String? {
      let arguments = ProcessInfo.processInfo.arguments
      guard arguments.contains("-fixture-conversation") else { return nil }
      let side = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
        .first { $0.name == "side" }?.value
      let path = url.pathComponents
      if url.path == "/api/v1/search" {
        return """
          {"items":[{"key":"\(key("2"))","recording":"\(recording)","title":"Conversation example",
           "type":"example","t":"2025-01-02T12:00:00Z","kind":"call","freq_hz":1000000,
           "checked":"none","encrypted":false,"identities":[],"tags":[]}],"filter":{},
           "marker":"start","complete":true,"loading":false,"indexing":false,"notes":[]}
          """
      }
      guard path.count >= 5, path[3] == "items" else { return nil }
      if path.count == 5 {
        return """
          {"several":false,"key":"\(path[4])","recording":"\(recording)","type":"Example call",
           "kind":"call","moved":false,"encrypted":false,"texts":[],"identities":[],
           "heard":[],"call":[],"readings":[],"signal":[],"fields":[],"source":[],"corrections":[],
           "position":[],"setup":[],"runs":[],"copies":[],
           "checks":{"payload":[],"corrected":[],"certainty":[],"other":[]},"transcripts":[
           {"state":"done","text":"Paper boats at dawn","model":"Example model"},
           {"state":"done","text":"Paper kites at dawn","model":"Other model"}]}
          """
      }
      if url.path.hasSuffix("/audio/state") {
        return #"{"original":{"state":"missing"},"cleaned":{"state":"not_made"}}"#
      }
      guard url.path.hasSuffix("/conversation") else { return nil }
      let stalled = arguments.contains("-fixture-conversation-stalled")
      if side == "before" && stalled { await pause.hold() }
      let earlier = stalled && side != "before" ? 1 : 0
      let later = side == "after" || stalled ? 0 : 1
      let calls: [String]
      switch side {
      case "before": calls = [call("1", second: "50", minute: "59", hour: "11")]
      case "after": calls = [call("5", second: "14")]
      default:
        calls = [
          call("2", second: "00"), call("3", second: "01", copy: true), call("4", second: "08"),
        ]
      }
      return """
        {"several":false,"key":"\(path[4])","recording":"\(recording)","kind":"call",
         "earlier":\(earlier),"later":\(later),"total":4,"calls":[\(calls.joined(separator: ","))]}
        """
    }

    private static func call(
      _ digit: String, second: String, minute: String = "00", hour: String = "12",
      copy: Bool = false
    ) -> String {
      let speaker = digit == "2" ? "Sample speaker" : "Other speaker"
      let original = copy ? "\"\(key("2"))\"" : "null"
      return """
        {"key":"\(key(digit))","recording":"\(recording)","title":"Example call",
         "status":"ok","audio":"stored","t":"2025-01-02T\(hour):\(minute):\(second)Z",
         "seconds":3,"freq_hz":1000000,"encrypted":false,"copy_of":\(original),
         "speaker":{"value":"\(speaker)"},"joined":{"gap":5,"uncertain":false},
         "turns":[{"label":"Voice A"}],"transcript":{"state":"done","model":"Example model",
         "text":"Paper boats at dawn","alternative":{"text":"Paper kites at dawn","agreeing":2,"tunings":3}}}
        """
    }
  }
#endif
