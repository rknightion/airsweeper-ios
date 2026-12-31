# Airsweeper

Airsweeper is a small iPhone client for the viewer on your home network. Filter a search, listen to conversations and follow links from daily summaries and alerts. Saved keeps links on the phone, even when the viewer is read-only.

**CI tests the package and builds the iPhone app for the simulator.** Playback has not yet been checked on a phone.

## Open the app

1. Open `App/Airsweeper.xcodeproj` in Xcode with Swift 6.4. Select the Airsweeper scheme and an iPhone running iOS 17 or later. Xcode should resolve the local AirsweeperKit package one directory up.
2. Under Signing & Capabilities choose your development team and your own bundle identifier. Background Modes should include audio. Run the app and allow local network access when prompted.
3. On the same Wi-Fi as the viewer, enter its root address, including the scheme and any port. Choose **Check and save**. The address must work from the phone. A loopback address points back to the phone.
4. Submit a search or open Calls. Open a call with available sound and tap **Play call**. Leave the screen, lock the phone and check pause and resume. The Lock Screen should show a generic title. Stop or finish the call and check that other audio can resume.
5. Tap **Save** on an item. Relaunch with Wi-Fi off. Saved should still show the type and time saved. Reconnect to open the item. Swipe to remove a link even if the item is gone.

Use a trusted network. If the viewer requires an access token, enter it separately from the root address. Prefer HTTPS. HTTP sends data and tokens in plain text. For local HTTP try an unqualified name or a name ending in `.local`. The app declares local network access and leaves general transport security enabled. A numeric address may need a specific transport security exception. Keep deployment settings and received data out of Git.

## Find and listen

Search accepts viewer queries as well as plain words. Apply **Filters** to narrow a search. The date controls use the phone's time zone. The start is included and the end is excluded. A new matches button offers to refresh the visible list when the viewer loads more items.

In **Calls**, choose individual calls or conversations. Open a conversation to see the selected call in context. **Play conversation** loads the rest of the group and plays available calls in order. It skips encrypted calls and duplicate receptions. Open a call to choose cleaned audio where available. Use the player below the tabs to pause, continue, skip or stop. The Lock Screen title should be “Radio call”.

**Day** starts with the latest recording day. The viewer sets the London day boundaries, including clock changes. Choose another date or look for words in that day's calls. **Alerts** shows the shared inbox. Its badge counts unread summaries. Opening an example leaves it unread. Manage rules and mark alerts seen in the viewer.

**Saved** keeps local links separate from viewer favourites. Known moves update automatically. If there are several matches, open a recording and save that item to keep its own link. A missing item stays in Saved until you remove it. Use the gear in Saved to change the server. Changing servers stops playback.

## Code and tests

`Sources/AirsweeperKit` uses Foundation and Observation with no external package dependencies. `App` owns SwiftUI, preferences and the single background player. Saved server addresses and optional tokens stay in the passcode-protected keychain on this phone, outside backups. Removing the phone passcode removes these connections. Preferences store each link’s key, recording, type and save time under a separate identifier for each server. It does not archive messages, transcripts or audio.

From the repository root with Swift 6.4 and just installed, run the following.

```sh
just setup
just check
just test-viewer /path/to/airsweeper
```

The first check builds the library, runs Swift Testing against invented replies, checks formatting and parses the app sources. You can also run `swift test` for the package alone.

The separate integration check needs a viewer checkout with its test support, uv, Docker and FFmpeg. Run it on Linux. It starts the real viewer with a disposable ParadeDB, the viewer's invented evening and a generated tone. The fixture sets up an alert before a late import. The tests check that the shared inbox stays unread. They also write, replay, conflict, undo and redo edits in that database. A second local socket never sends a reply so the client has to time out. No running viewer, network address or credentials are needed.

## Using the client

```swift
import AirsweeperKit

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

Use `Search(filter: page.filter)` to count a message list with its implicit restrictions. Keep the first marker to count arrivals. Send each cursor back with exactly the same query, even after an empty page. Counts have their own cursor. Use `after` for every paged list, including devices. If a list expires or belongs to a different search, start a new list. Keep both parts of `ItemRef` and use the returned id if an item moves.

Check `audioState` before giving `audioURL` to a player. For a download, keep the chosen copy's quoted `etag` and verify the actual range reply. Pass it as `ifRange` with the next byte range. Append only at the expected offset. A nil response range replaces the file. On HTTP 416 check the size again.

For a note, read `edits` and check `writable`. Pass the displayed note as `was`. On HTTP 409 with `changed_meanwhile`, show both `current` and `yours`, including explicit nulls. If undo or redo returns a job, check its state and then read the change for held items.

Reads have a 12 second inactivity timeout and a 45 second resource budget. The app keeps loaded rows during a failed refresh. Try a read again after a delay when the server permits it. The client never deliberately replays a write. For safe retries, create a fresh UUID and keep it with the request before calling `save`, `undo` or `redo`. Pass it as `idempotencyKey`. Within 24 hours, resend only the same request with that key. Using a different operation or body returns a conflict. Without a saved key, or after the window expires, check history first.

## What to do next

- Check VoiceOver, the largest Dynamic Type sizes and both appearances. Test a denied network permission, interrupted playback, headphones disconnecting and a change of server.
- Decide whether Saved should sync with viewer favourites. Add a note editor with a conflict screen before enabling writes. The package covers individual edits and history. Bulk editing, jobs beyond status checks, live radio and general offline downloads are outside this starter.
- Review the privacy declarations and backup settings before a public release.
