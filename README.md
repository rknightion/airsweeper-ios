# Airsweeper

Airsweeper is an iPhone client for your Airsweeper viewer. Search recordings, listen to calls and browse daily activity and alerts. It plays recorded audio, not live radio. Some controls need a newer viewer or permission to write to it.

## Connect the phone

1. For development, open `App/Airsweeper.xcodeproj` in Xcode with Swift 6.4. Select the Airsweeper scheme and an iPhone running iOS 17 or later. Xcode resolves the local AirsweeperKit package from the repository root. Set your development team and bundle identifier. Leave background audio enabled.
2. Set a device passcode and unlock the phone. Put the phone on a network that can reach the viewer. Allow local network access when prompted. If you refused it, open iOS **Settings → Privacy & Security → Local Network** and allow Airsweeper.
3. In **Server**, enter the viewer’s root address, including the scheme and any port, but no page path or login details. Use an address reachable from the phone: a loopback address points to the phone itself. If needed, enter the viewer’s access token in the separate field.
4. **Check health** checks that the viewer’s search database is ready without saving. **Check and save** checks and selects the server. To switch later, open **Server settings** (the gear in **Saved**), select a saved server and choose **Check and save**. Switching stops playback and closes the previous connection.

Prefer HTTPS. HTTP sends data and tokens in plain text, so use it only on a trusted network. If iOS blocks an HTTP address, use HTTPS rather than disabling transport security. Addresses and tokens stay in this phone’s passcode-protected Keychain, without sync or backup. Removing the device passcode removes those connections.

## Find recordings

Enter plain words or a viewer query in **Search**. Use **Filters** for exact frequencies or ranges in MHz, length in seconds, minimum signal-to-noise ratio in dB, and types, receivers, identities or tags. If the viewer cannot supply a list of choices, you can still enter a filter manually. Tap **Apply** to use the draft; remove individual filters with the chips above the results. **From** is included and **Before** is excluded. Date controls use the phone’s time zone; **Latest recorded day** uses the viewer’s recorded-day bounds.

In **Calls**, use **Show** to switch between calls and conversations. **With speech** finds calls with transcripts. **Include short and silent calls** is in the order menu. Search and Calls can sort by newest, oldest, longest or shortest. Individual results also offer strongest and frequency; conversations offer most calls. When shown, **Matching audio** is the duration used for conversation length ordering; **Elapsed** is the span of the conversation.

If an older viewer rejects or silently ignores a requested order or speech filter, the app shows update guidance rather than treating unverified results as ordered. Choose **Viewer order** and turn off **With speech** to return to basic browsing.

Scroll to continue a results list or tap **Load more**. Use **Stop** to stop a continuation. Counts can be incomplete while the viewer searches or indexes. **Show new matches** refreshes the list when arrivals are found. A failed refresh can keep loaded rows; use **Try again** or pull to refresh. If the viewer offers a narrower date range, **Use suggested dates** applies it and retries the search.

## Listen

- Open a call and choose **Play call**. If available, choose **Play cleaned audio** or ask the viewer to **Make cleaned copy**. If the request is not confirmed, check for the copy before trying again.
- Open a conversation for the selected call in context. Nearby calls show pauses, folded duplicate receptions and transcripts where available. Use **Load earlier calls** or **Load later calls** to see more. **Play conversation** starts from the beginning; **Play from here** starts at or after that row. Playback skips encrypted calls and uses one playable reception per folded line.
- **Play all** queues playable results in the chosen order, fetching more as needed. For conversation results it plays each matching conversation in full. **Not heard yet** filters to calls not marked heard on this phone. **Clear heard marks** clears those marks for the current viewer. They are not the viewer’s shared seen state.
- Open the mini player for speed, seeking, ten-second jumps and previous or next call. Tap a timed transcript segment to jump to it. Where offered, **Skip this channel for 15 minutes** skips that frequency in the queue. The player prepares the next call and can continue past missing audio.

## Browse Day, messages and alerts

**Day** opens the latest recording day. Choose another date or find words in that day’s calls. The viewer sets the London day boundaries, including clock changes.

Open **Day → Messages and data** and use **List** to choose **Messages**, **Pages without text** or **Protocol reports**. **Checked and clear** limits that list to unencrypted results with passed checks. A header check does not confirm a complete payload. The list shows text, payload and check status separately and does not preview withheld text or encrypted payloads. **Load more** can look past slices without new rows; use **Stop** and **Resume** to control that search. A failed read shows an error and **Try again**, not an empty-day result. If the viewer does not support the list, check its version; basic Day browsing remains separate.

**Alerts** shows the shared inbox; its badge counts unread summaries. Opening an example leaves the alert unread. Set up and manage alerts in the web viewer.

When offered, **Open in web viewer** opens the destination on the configured viewer without passing the app’s token. The browser may need its own access. The app warns if the browser cannot keep the order or reproduce the filters. Search words and filters may remain in browser history.

## Save and edit

**Save** keeps an item link on the phone even with a read-only viewer. It is separate from starring an item on the viewer. Known moves update the link. If several recordings match, choose one and save that item to keep its own link. Missing links stay in **Saved** until you remove them. The link is available offline, not the item itself.

Open **Viewer notes and tags** on an item. A writable viewer lets you star items, edit notes and manual tags, and correct eligible transcripts or radio and talkgroup names. These are shared changes. If another edit wins, compare both versions before choosing whether to replace the viewer’s version. **Recent changes** lets you review and undo eligible changes without replacing later edits. If a write is not confirmed, check the viewer before making a new request.

## Downloads and privacy

Open **Download call**, **Download conversation** or **Download first … calls** for up to ten playable calls in the loaded list. Choose **Download now** and stay on that screen. You can pause and resume partial downloads, but only completed originals can play offline. **Saved → Downloads** lets you play those files and remove this server’s downloads and Day summary. The audio limit is 250 MB per server profile. **Day** can show an old summary when the viewer is unavailable. This is not offline search or a copy of the viewer.

Downloads can contain private audio. They keep limited call details, not transcripts, notes or identities. Do not assume later changes on the viewer remove files already downloaded. Downloads, the saved Day summary and heard marks are kept in protected local storage excluded from backup. Saved item links use app preferences and do not have those same storage guarantees. Forgetting a server removes its profile, saved links, downloads and Day summary from the app.

The app has no analytics and does not add received content to the system search index. Now Playing uses the generic title **Radio call**, not call details. Keep server settings, received content and local identifiers out of Git, logs and screenshots.

## Build and verify

Use Swift 6.4, Python 3 and just. From this repository’s root:

```sh
just setup
just check
```

`just check` checks formatting, builds and tests the Swift package, parses the app sources and runs the credential-free TestFlight rehearsal (`just distribution-dry-run`). Parsing does not prove the iPhone app builds. [CI](.github/workflows/ci.yml) runs `just build-app` to build for the simulator without signing and `just test-app` to run the simulator tests, audit accessibility and capture screenshots. The separate viewer contract job uses the viewer pinned in that workflow.

To reproduce the pinned HTTP contract, use a Linux checkout of the viewer at the revision in the workflow, with Swift 6.4, Docker, uv and FFmpeg available:

```sh
AIRSWEEPER_ORDER_CONTRACT=1 just test-viewer /path/to/airsweeper
```

The flag seeds the ordering fixture and checks sorting and speech across pages. The harness starts a loopback viewer and disposable ParadeDB using invented recordings and generated audio. All database writes go to that disposable instance. Do not point it at a running viewer or supply credentials. The older-viewer sort recovery is also covered by the simulator fixture; the pinned HTTP job is not a test of every older viewer release.

See the [TestFlight build notes](Distribution/README.md) for the rehearsal, coordinator-only recipes and checks that still require an iPhone.

## Using AirsweeperKit

`Sources/AirsweeperKit` uses Foundation and Observation with no external package dependencies. The SwiftUI app owns preferences, Keychain profiles and the background player. This example finds a candidate on a viewer that does not require a token:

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

Send each cursor back with the same query, even after an empty page. Counts have their own cursor. Use `Search(filter: page.filter)` to count a message list with its implicit restrictions, and keep the first marker for counting arrivals. Restart a list if it expires or the query changes. Keep both parts of `ItemRef` and use the returned ID if the item moves.

Check `audioState` before using `audioURL`. When resuming a download, pass the chosen copy’s quoted `etag` as `ifRange` with the next byte range. Verify the response range before appending. A full response replaces the file; on HTTP 416 check the size again.

Before changing a note, check `edits.writable` and pass the displayed note as `was`. On HTTP 409 with `changed_meanwhile`, show `current` and `yours`, including explicit nulls. If undo or redo returns a job, check its state and then read the change for held items. For journalled edits, create and retain an `idempotencyKey` before calling `save`, `undo` or `redo`. Within 24 hours, retry only the same operation and body with that key. After that, or without the original key, check history first. For writes without a receipt, read back the viewer state instead of replaying an unconfirmed request.
