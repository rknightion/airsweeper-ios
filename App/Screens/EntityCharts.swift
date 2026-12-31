import AirsweeperKit
import Charts
import SwiftUI

struct EntityHours: View {
  let hours: [Int]

  var body: some View {
    Chart(hours.indices, id: \.self) { hour in
      BarMark(x: .value("Hour UTC", hour), y: .value("Items", hours[hour]))
    }
    .chartXAxis { AxisMarks(values: [0, 6, 12, 18, 23]) }
    .frame(height: 160)
    .accessibilityHidden(true)
    DisclosureGroup("Hourly counts") {
      ForEach(hours.indices, id: \.self) { hour in
        LabeledContent("\(hour):00 UTC", value: hours[hour].formatted())
      }
    }
  }
}

struct DeviceSeriesChart: View {
  let series: Devices.Series
  let recent: [Devices.Reception]

  var body: some View {
    let segments = series.segments(recent: recent)
    if let buckets = series.buckets, !buckets.isEmpty {
      Chart(buckets.indices, id: \.self) { index in
        let bucket = buckets[index]
        if bucket.min == bucket.max {
          PointMark(x: .value("Time", bucket.t), y: .value("Reading", bucket.min))
        } else {
          RuleMark(
            x: .value("Time", bucket.t), yStart: .value("Lowest", bucket.min),
            yEnd: .value("Highest", bucket.max))
        }
      }
      .frame(height: 160)
      .accessibilityHidden(true)
      Text("Ranges show the lowest and highest readings in each interval, not continuous coverage.")
        .font(.footnote)
      DisclosureGroup("Reading ranges") {
        ForEach(buckets.indices, id: \.self) { index in
          let bucket = buckets[index]
          VStack(alignment: .leading) {
            Text("\(bucket.t.formatted()) to \(bucket.until.formatted())")
            Text(
              "\(bucket.min.formatted()) to \(bucket.max.formatted()) · \(bucket.samples) readings")
          }
          .accessibilityElement(children: .combine)
        }
      }
    } else if !segments.isEmpty {
      Chart {
        ForEach(segments.indices, id: \.self) { index in
          let segment = segments[index]
          ForEach(segment.indices, id: \.self) { row in
            let point = segment[row]
            if segment.count > 1 {
              LineMark(
                x: .value("Time", point.t), y: .value("Reading", point.value),
                series: .value("Continuous segment", index))
            }
            if segment.count == 1 || series.points.count <= 4 {
              PointMark(x: .value("Time", point.t), y: .value("Reading", point.value))
            }
          }
        }
      }
      .frame(height: 160)
      .accessibilityHidden(true)
      Text("Lines stop at gaps in recordings or readings.").font(.footnote)
      DisclosureGroup("Reading values") {
        ForEach(segments.indices, id: \.self) { index in
          if index > 0 { Text("Gap in readings").font(.headline) }
          let segment = segments[index]
          ForEach(segment.indices, id: \.self) { row in
            let point = segment[row]
            LabeledContent(point.t.formatted(), value: point.value.formatted())
          }
        }
      }
    } else {
      Text("No measured values to plot.")
    }
  }
}
