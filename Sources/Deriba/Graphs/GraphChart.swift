import Accessibility
import SwiftUI

/// The accessible description of a time graph. VoiceOver can play its series as an audio graph.
struct TimeChart: AXChartDescriptorRepresentable {
    struct Series: Sendable {
        let name: String
        let points: [Point]
    }

    struct Point: Sendable {
        let moment: Date
        let value: Double
    }

    /// The name of the graph, such as "Cloudflare, Smoke graph".
    let title: String
    let summary: String
    /// The quantity of the values, such as "Median round-trip time".
    let valueTitle: String
    let span: ClosedRange<Date>
    let series: [Series]
    /// Formats a value with its unit.
    let valueText: @Sendable (Double) -> String
    var timeText: @Sendable (Date) -> String = Format.dayAndTime

    func makeChartDescriptor() -> AXChartDescriptor {
        let start = span.lowerBound
        let values = series.flatMap { series in series.points.map(\.value) }
        let lowest = min(values.min() ?? 0, 0)
        let highest = max(values.max() ?? 1, lowest + 1)
        let timeAxis = AXNumericDataAxisDescriptor(
            title: "Time",
            range: 0...max(span.upperBound.timeIntervalSince(start), 1),
            gridlinePositions: []
        ) { seconds in
            timeText(start.addingTimeInterval(seconds))
        }
        let valueAxis = AXNumericDataAxisDescriptor(
            title: valueTitle,
            range: lowest...highest,
            gridlinePositions: [],
            valueDescriptionProvider: valueText
        )
        return AXChartDescriptor(
            title: title,
            summary: summary,
            xAxis: timeAxis,
            yAxis: valueAxis,
            additionalAxes: [],
            series: series.map { series in
                AXDataSeriesDescriptor(
                    name: series.name,
                    isContinuous: true,
                    dataPoints: series.points.map { point in
                        AXDataPoint(x: point.moment.timeIntervalSince(start), y: point.value)
                    }
                )
            }
        )
    }
}

extension View {
    /// Adds the description of the chart for VoiceOver, if there is one.
    @ViewBuilder
    func timeChart(_ chart: TimeChart?) -> some View {
        if let chart {
            accessibilityChartDescriptor(chart)
        } else {
            self
        }
    }
}
