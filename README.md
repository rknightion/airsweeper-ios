# Airwaves

Airwaves is a small iPhone client for the viewer on your home network. Search for a word, open a result or choose a stored call to play. Saved keeps links on the phone, even when the viewer is read-only.

**The package has been compiled and tested on Linux. The iPhone app has never been compiled or run.** Its Swift syntax and property lists have been checked. The first thing to do is build it in Xcode and check playback on a phone.

## Open the app

1. Open `App/Airwaves.xcodeproj` in Xcode with Swift 6.4. Select the Airwaves scheme and an iPhone running iOS 17 or later. Xcode should resolve the local AirwavesKit package one directory up.
2. Under Signing & Capabilities choose your development team and a unique bundle identifier. Background Modes should include audio. Run the app and allow local network access when prompted.
3. On the same Wi-Fi as the viewer, enter its root address, including the scheme and any port. Choose **Check and save**. The address must work from the phone. A loopback address points back to the phone.
4. Submit a search or open Calls. Open a call with available sound and tap **Play call**. Leave the screen, lock the phone and check pause and resume. The Lock Screen should show a generic title. Stop or finish the call and check that other audio can resume.
5. Tap **Save** on an item. Relaunch with Wi-Fi off. Saved should still show the type and time saved. Reconnect to open the item. Swipe to remove a link even if the item is gone.

Use a trusted network. There is no login. Prefer HTTPS. For local HTTP try an unqualified name or a name ending in `.local`. The app declares local network access and leaves general transport security enabled. A numeric address may need a specific transport security exception. Keep deployment settings and received data out of Git.

## Code and tests

`Sources/AirwavesKit` is a Foundation client with no external package dependencies. `App` owns SwiftUI, Observation, local links and the single background player. The app uses the read paths only. Links are scoped to the server. The app saves the address, key, recording, type and save time in preferences. It does not archive messages, transcripts or audio.

From the repository root with Swift 6.4 and just installed, run the following.

```sh
just setup
just check
just test-viewer /path/to/airsweeper
```

The first check builds the library, runs Swift Testing against invented replies, checks formatting and parses the app sources. You can also run `swift test` for the package alone.

The separate integration check needs a viewer checkout with its test support, uv, Docker and FFmpeg. Run it on Linux. It starts the real viewer with a disposable ParadeDB, the viewer's invented evening and a generated tone. It writes, conflicts, undoes and redoes edits in that database. A second local socket never sends a reply so the client has to time out. No running viewer, network address or credentials are needed.

## Using the client

```swift
import AirwavesKit

func firstPlayableCandidate(at address: String) async throws -> ItemRef? {
    let viewer = Viewer(server: try Server(address))
    var filter = Filter()
    filter.has = [.audio]
    filter.encrypted = false
    let search = Search(filter: filter, limit: 20)
    var cursor: String?
    repeat {
        let page = try await viewer.calls(search, after: cursor)
        if let call = page.items.first { return call.id }
        cursor = page.after
    } while cursor != nil
    return nil
}
```

Use `Search(filter: page.filter)` to count a message list with its implicit restrictions. Keep the first marker to count arrivals. Send each cursor back with exactly the same query, even after an empty page. Counts have their own cursor. Devices return `next` to pass as `after`. If a list expires or belongs to a different search, start a new list. Keep both parts of `ItemRef` and use the returned id if an item moves.

Check `audioState` before giving `audioURL` to a player. For a download, keep the quoted ETag. Pass it as `ifRange` with the next byte range. Append only at the expected offset. A nil response range replaces the file. On HTTP 416 check the size again.

For a note, read `edits` and check `writable`. Pass the displayed note as `was`. On HTTP 409 with `changed_meanwhile`, show both `current` and `yours`, including explicit nulls. If undo or redo returns a job, check its state and then read the change for held items.

Reads have a 12 second inactivity timeout and a 45 second resource budget. The app keeps loaded rows during a failed refresh. Try a read again after a delay when the server permits it. The client never deliberately replays a write. After a lost reply or cancellation, check history before repeating a change.

## What to do next

- Build and sign the app. Check VoiceOver, the largest Dynamic Type sizes and both appearances. Test a denied network permission, interrupted playback, headphones disconnecting and a change of server.
- Add a conversation screen using `conversations` and `conversation`. The current Calls tab shows individual calls. The detail screen shows a selection of the viewer's fields.
- Decide whether Saved should sync with viewer favourites. Add a note editor with a conflict screen before enabling writes. The package covers individual edits and history. Bulk editing, jobs beyond status checks, live radio and general offline downloads are outside this starter.
- Add an app icon and review privacy declarations and backup settings before distribution.
