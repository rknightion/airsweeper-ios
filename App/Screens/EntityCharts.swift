import AirsweeperKit
import Charts
import SwiftUI

struct EntityHours: View {
  let hours: [Int]

  var body: some View {
    let peak = max(1, hours.max() ?? 0)
    ReportPlot(start: "00:00 UTC", end: "23:00 UTC", scale: "Items per hour: 0 to \(peak)") {
      Chart(hours.indices, id: \.self) { hour in
        BarMark(x: .value("Hour UTC", hour), y: .value("Items", hours[hour]))
          .foregroundStyle(Color.primary)
          .accessibilityLabel(Text("\(hour):00 UTC"))
          .accessibilityValue(Text("\(hours[hour]) items"))
      }
      .chartYScale(domain: 0...peak)
      .reportChartGrid()
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Hourly activity chart")
    }
    DisclosureGroup {
      ForEach(hours.indices, id: \.self) { hour in
        ReportFact(label: "\(hour):00 UTC", value: hours[hour].formatted())
      }
    } label: {
      Text("Hourly counts").font(.body).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct DeviceSeriesChart: View {
  let series: Devices.Series
  let recent: [Devices.Reception]

  var body: some View {
    let segments = series.segments(recent: recent)
    if let buckets = series.buckets, let first = buckets.first, let last = buckets.last,
      let low = buckets.map(\.min).min(), let high = buckets.map(\.max).max()
    {
      let bounds = bounds(low, high)
      ReportPlot(start: time(first.t), end: time(last.until), scale: scale(bounds)) {
        Chart(buckets.indices, id: \.self) { index in
          let bucket = buckets[index]
          if bucket.min == bucket.max {
            PointMark(x: .value("Time", bucket.t), y: .value("Reading", bucket.min))
              .foregroundStyle(Color.primary)
              .accessibilityLabel(Text(bucket.t.formatted()))
              .accessibilityValue(Text(measured(bucket.min)))
          } else {
            RuleMark(
              x: .value("Time", bucket.t), yStart: .value("Lowest", bucket.min),
              yEnd: .value("Highest", bucket.max)
            )
            .foregroundStyle(Color.primary)
            .lineStyle(StrokeStyle(lineWidth: 3))
            .accessibilityLabel(Text(bucket.t.formatted()))
            .accessibilityValue(Text("\(measured(bucket.min)) to \(measured(bucket.max))"))
          }
        }
        .chartXScale(domain: span(first.t, last.until))
        .chartYScale(domain: bounds)
        .reportChartGrid()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(series.name) reading ranges chart")
      }
      Text("Ranges show the lowest and highest readings in each interval, not continuous coverage.")
        .font(.body).fixedSize(horizontal: false, vertical: true)
      DisclosureGroup {
        ForEach(buckets.indices, id: \.self) { index in
          let bucket = buckets[index]
          ReportFact(
            label: "\(bucket.t.formatted()) to \(bucket.until.formatted())",
            value: "\(measured(bucket.min)) to \(measured(bucket.max)) · \(bucket.samples) readings"
          )
        }
      } label: {
        Text("Reading ranges").font(.body).fixedSize(horizontal: false, vertical: true)
      }
    } else if let first = segments.first?.first, let last = segments.last?.last,
      let low = series.points.map(\.value).min(), let high = series.points.map(\.value).max()
    {
      let bounds = bounds(low, high)
      ReportPlot(start: time(first.t), end: time(last.t), scale: scale(bounds)) {
        Chart {
          ForEach(segments.indices, id: \.self) { index in
            let segment = segments[index]
            ForEach(segment.indices, id: \.self) { row in
              let point = segment[row]
              if segment.count > 1 {
                LineMark(
                  x: .value("Time", point.t), y: .value("Reading", point.value),
                  series: .value("Continuous segment", index)
                )
                .foregroundStyle(Color.primary)
                .accessibilityLabel(Text(point.t.formatted()))
                .accessibilityValue(Text(measured(point.value)))
              }
              if segment.count == 1 {
                PointMark(x: .value("Time", point.t), y: .value("Reading", point.value))
                  .foregroundStyle(Color.primary)
                  .accessibilityLabel(Text(point.t.formatted()))
                  .accessibilityValue(Text(measured(point.value)))
              }
            }
          }
        }
        .chartXScale(domain: span(first.t, last.t))
        .chartYScale(domain: bounds)
        .reportChartGrid()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(series.name) readings chart")
      }
      Text("Lines stop at gaps in recordings or readings.")
        .font(.body).fixedSize(horizontal: false, vertical: true)
      DisclosureGroup {
        ForEach(segments.indices, id: \.self) { index in
          if index > 0 { ReportHeading(title: "Gap in readings") }
          let segment = segments[index]
          ForEach(segment.indices, id: \.self) { row in
            let point = segment[row]
            ReportFact(label: point.t.formatted(), value: measured(point.value))
          }
        }
      } label: {
        Text("Reading values").font(.body).fixedSize(horizontal: false, vertical: true)
      }
    } else {
      Text("No measured values to plot.")
    }
  }

  private func measured(_ value: Double) -> String {
    value.formatted() + (series.unit.map { " " + $0 } ?? "")
  }

  private func bounds(_ low: Double, _ high: Double) -> ClosedRange<Double> {
    low < high ? low...high : (low - 1)...(high + 1)
  }

  private func span(_ start: Date, _ end: Date) -> ClosedRange<Date> {
    start...max(end, start.addingTimeInterval(1))
  }

  private func time(_ date: Date) -> String {
    date.formatted(.dateTime.day().month().hour().minute())
  }

  private func scale(_ bounds: ClosedRange<Double>) -> String {
    "Scale: \(measured(bounds.lowerBound)) to \(measured(bounds.upperBound))"
  }
}

/// Native text outside the plot can wrap and scale. Swift Charts still exposes its marks.
private struct ReportPlot<Plot: View>: View {
  let start: String
  let end: String
  let scale: String
  @ViewBuilder let plot: Plot
  @ScaledMetric(relativeTo: .caption) private var height = 140.0

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(scale).fixedSize(horizontal: false, vertical: true)
      plot.frame(height: min(height, 230))
        .padding(.horizontal, 5)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) {
          Text(start).fixedSize()
          Spacer(minLength: 0)
          Text(end).fixedSize()
        }
        VStack(alignment: .leading) {
          Text("From \(start)")
          Text("To \(end)")
        }.fixedSize(horizontal: false, vertical: true)
      }
    }
    .font(.caption)
    .foregroundStyle(.primary)
  }
}

extension View {
  fileprivate func reportChartGrid() -> some View {
    self
      .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine() } }
      .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { _ in AxisGridLine() } }
  }
}
