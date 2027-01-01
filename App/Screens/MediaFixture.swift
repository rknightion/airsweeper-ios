#if DEBUG
  import AirsweeperKit
  import Foundation
  import SwiftUI
  import os

  enum MediaFixture {
    private static let recording = String(repeating: "a", count: 32)
    private static let picture = String(repeating: "b", count: 64)
    private static let missing = String(repeating: "c", count: 64)
    private static let position = String(repeating: "d", count: 64)
    private static let other = String(repeating: "e", count: 64)
    private static let earlier = String(repeating: "f", count: 64)
    private static let servedIncompletePositions = OSAllocatedUnfairLock(initialState: false)
    private static let failedPositionPage = OSAllocatedUnfairLock(initialState: false)
    private static let date = "2025-01-02T12:00:00Z"
    private static let png = Data(
      base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAIAAAABQCAIAAABeYuqzAAABlklEQVR42u3Ru02DQRBF4ZsjMmLaoAOQLNGBG6EGKiGjBjqgGHIHTiyQ8b/jndf6SCffnfvp7vGJEhMTAAAAAQAAAQAAAQAAAQAAAQAAAQAAAQAAAQAAAQBA534+XrcEQNr0iQxi+lwGsX6ugZg+l0Gsn2sg1s812ARw/7w3tBKA39WauHiih+v6owZDJ8t79wCJgPXNBhevVszorhItAM5dnQkwBSNs/YkGpydXATBL9AU4Vg5gCCN4fQ+D0gAXAwAAAAAAAAAAAAAAAAAAACC47/1LfAkAD2/vhlYFmHu1Ji4e71EQYPRkee/uLVF2/Y1XK2Z0P4kuAOeuzgSYhdFo/b8nVwG4RqIpwLFyADaMputXBxiq4/oAANDBwPXPSwF4GHh/eDWAiQwxX10T4HqDsH8uC2BmCP7h4gBDDCl/uwmAym0C2H19Gmq9i+1kw9Wa+3xrj5ST5b17cYmYk/+5WmE/KCVR5+pMgHiMIseenqxSf/KQqHbgr1T5c6uO3gbgFgIAAAAIAAAIAAAIAAAIAAAosAM5Il/EnwYERAAAAABJRU5ErkJggg=="
    )!

    static func response(to url: URL) -> (Data, HTTPURLResponse)? {
      guard ProcessInfo.processInfo.arguments.contains("-media-fixture") else { return nil }
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      let filtered = query.contains(URLQueryItem(name: "q", value: "type:example"))
      switch url.path {
      case "/api/v1/search":
        let hits =
          filtered
          ? hit(position, "Example position")
          : "\(hit(picture, "Example raster")),\(hit(missing, "Example missing picture"))"
        return json(
          url,
          """
          {"items":[\(hits)],"filter":{},"marker":"example","complete":true,
           "loading":false,"indexing":false,"notes":[]}
          """)
      case "/api/v1/positions":
        if ProcessInfo.processInfo.arguments.contains("-legacy-positions-fixture") {
          return json(url, "{}", status: 404)
        }
        if ProcessInfo.processInfo.arguments.contains("-incomplete-positions-fixture"), filtered,
          !query.contains(where: { $0.name == "after" })
        {
          let first = servedIncompletePositions.withLock { served in
            let first = !served
            served = true
            return first
          }
          if first {
            return json(url, #"{"points":[],"after":null,"loading":false,"indexing":true}"#)
          }
          let result = point(position, "Refreshed sample position", 0.25, -0.5)
          return json(
            url, #"{"points":[\#(result)],"after":null,"loading":false,"indexing":false}"#)
        }
        let more = query.contains(URLQueryItem(name: "after", value: "example-cursor"))
        if more, ProcessInfo.processInfo.arguments.contains("-retry-positions-fixture") {
          let fail = failedPositionPage.withLock { failed in
            let fail = !failed
            failed = true
            return fail
          }
          if fail {
            return json(
              url,
              #"{"error":{"code":"busy","message":"Sample positions interrupted","retry":true}}"#,
              status: 503)
          }
        }
        let points =
          filtered
          ? (more
            ? point(earlier, "Earlier sample position", 0.15, -0.25)
            : point(position, "Filtered sample position", 0.25, -0.5))
          : "\(point(other, "Unfiltered sample position", -0.3, 0.2)),\(point(position, "Filtered sample position", 0.25, -0.5))"
        let after = filtered && !more ? #""example-cursor""# : "null"
        return json(
          url, #"{"points":[\#(points)],"after":\#(after),"loading":false,"indexing":false}"#)
      case "/api/v1/items/\(picture)", "/api/v1/items/\(missing)":
        let key = url.lastPathComponent
        return json(url, item(key, type: "Example picture", protocolID: "hrpt", position: ""))
      case "/api/v1/items/\(position)":
        return json(
          url,
          item(
            position, type: "Example position", protocolID: "example",
            position:
              #"{"name":"latitude","label":"Latitude","value":0.25},{"name":"longitude","label":"Longitude","value":-0.5}"#
          ))
      case "/api/v1/pictures/\(recording)/\(picture)/image":
        return (png, headers(url, status: 200, type: "image/png"))
      case "/api/v1/pictures/\(recording)/\(missing)/image":
        return json(url, "{}", status: 404)
      default:
        return nil
      }
    }

    private static func point(_ key: String, _ report: String, _ lat: Double, _ lon: Double)
      -> String
    {
      #"{"key":"\#(key)","recording":"\#(recording)","t":"\#(date)","report":"\#(report)","latitude":\#(lat),"longitude":\#(lon)}"#
    }

    private static func hit(_ key: String, _ title: String) -> String {
      """
      {"key":"\(key)","recording":"\(recording)","t":"\(date)","type":"example",
       "title":"\(title)","kind":"frame","freq_hz":1000000,"encrypted":false,"checked":"passed",
       "tags":[],"identities":[]}
      """
    }

    private static func item(_ key: String, type: String, protocolID: String, position: String)
      -> String
    {
      """
      {"key":"\(key)","recording":"\(recording)","type":"\(type)","kind":"frame",
       "several":false,"moved":false,"encrypted":false,"texts":[{"part":"text","text":"Example only"}],
       "transcripts":[],"heard":[],"call":[],"signal":[],"fields":[],"corrections":[],"identities":[],
       "source":[{"name":"type","label":"Type","value":"\(protocolID)"}],"position":[\(position)],
       "readings":[],"setup":[],"runs":[],"copies":[],
       "checks":{"payload":[],"corrected":[],"certainty":[],"other":[]}}
      """
    }

    private static func json(_ url: URL, _ text: String, status: Int = 200) -> (
      Data, HTTPURLResponse
    ) {
      (Data(text.utf8), headers(url, status: status, type: "application/json"))
    }

    private static func headers(_ url: URL, status: Int, type: String) -> HTTPURLResponse {
      HTTPURLResponse(
        url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": type])!
    }
  }

  /// Draw invented pins on a grid, without creating any MapKit view or service.
  struct SyntheticPositionMap: View {
    let points: [ReportCoordinate]

    var body: some View {
      GeometryReader { geometry in
        let minLat = points.map(\.latitude).min() ?? 0
        let minLon = points.map(\.longitude).min() ?? 0
        let latSpan = (points.map(\.latitude).max() ?? minLat) - minLat
        let lonSpan = (points.map(\.longitude).max() ?? minLon) - minLon
        Canvas { context, size in
          var grid = Path()
          for line in 1..<8 {
            let x = CGFloat(line) * size.width / 8
            let y = CGFloat(line) * size.height / 8
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: size.height))
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
          }
          context.stroke(grid, with: .color(.secondary.opacity(0.35)))
        }
        ForEach(points.indices, id: \.self) { index in
          let point = points[index]
          let x = lonSpan == 0 ? 0.5 : 0.2 + 0.6 * (point.longitude - minLon) / lonSpan
          let y = latSpan == 0 ? 0.5 : 0.8 - 0.6 * (point.latitude - minLat) / latSpan
          Image(systemName: "mappin.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, .red)
            .font(.title)
            .position(x: geometry.size.width * CGFloat(x), y: geometry.size.height * CGFloat(y))
        }
      }
      .background(.teal.opacity(0.2))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Sample map")
      .accessibilityValue(points.count == 1 ? "1 pin" : "\(points.count) pins")
      .accessibilityIdentifier("sample-position-map")
    }
  }
#endif
