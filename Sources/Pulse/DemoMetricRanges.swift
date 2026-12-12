import Foundation
import PulseCore

/// Explicitly fictional periods for the labelled first-launch preview.
enum DemoMetricRanges {
    static func snapshots(now: Date = .now) -> [ProjectSnapshot] {
        // Headline and drawer values share stable metric IDs across periods.
        let values: [[[String]]] = [
            [["2", "8", "2", "4"], ["12", "38", "5", "3.2"], ["18", "164", "14", "9.1"], ["42", "902", "36", "21.5"]],
            [["18", "3", "18", "4"], ["46", "15", "18", "12"], ["128", "67", "18", "42"], ["320", "214", "18", "147"]],
            [["32", "8", "101", "126"], ["210", "64", "890", "126"], ["904", "126", "3020", "126"], ["3,420", "280", "12144", "126"]]
        ]
        return DemoData.snapshots(now: now).enumerated().map { index, base in
            var snapshot = base
            if index == 0 {
                snapshot.alertObservations = AlertObservations(daily: [
                    DailyAlertObservation(id: "demo-bookings", label: "bookings", today: 6, yesterday: 4,
                                          day: now.formatted(.iso8601.year().month().day()))
                ])
            }
            snapshot.ranges = Dictionary(uniqueKeysWithValues: MetricTimeRange.allCases.enumerated().map { offset, range in
                let metrics = zip(base.metricCatalog, values[index][offset]).map { metric, value in
                    MetricValue(id: metric.id, label: metric.label.replacingOccurrences(of: " · 7d", with: ""), value: value)
                }
                return (range.rawValue, MetricRangeSnapshot(metrics: Array(metrics.prefix(2)), coverage: "Example data",
                    details: Array(metrics.dropFirst(2)), breakdowns: range == .last7Days ? base.breakdowns : nil))
            })
            return snapshot
        }
    }
}
