import PulseCore
import SwiftUI

struct MetricCell: View {
    let metric: MetricValue
    let large: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let value = MetricReading.value(metric.value)
        VStack(alignment: .leading, spacing: 2) {
            if let value {
                Text(value).font(.system(size: large ? 22 : 17, weight: .medium, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65).help(value)
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(reduceMotion ? nil : DrawerMotion.numbers, value: value)
            } else {
                Text("No data").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Text(metric.label).font(.system(size: 11)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8).help(metric.label)
        }
        .metricAccessibility(label: metric.label, value: value ?? "No data")
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HeadlineMetrics: View {
    let reading: MetricReading
    let range: MetricTimeRange
    let select: (MetricTimeRange) -> Void

    var body: some View {
        if reading.metrics.isEmpty {
            HStack(spacing: 8) {
                if let alternative = reading.alternative, reading.enabled {
                    Text(range == .lifetime ? "No lifetime data" : "No \(range.shortTitle) data")
                    Button("Show \(alternative == .lifetime ? "all time" : alternative.shortTitle)") { select(alternative) }
                        .controlSize(.small).help("Switch all projects to \(alternative.title)")
                        .accessibilityHint("Changes the range for all projects")
                } else {
                    Text(reading.hasValue ? "No headline data" : reading.state(at: .now).title)
                }
            }.font(.system(size: 12)).foregroundStyle(.secondary)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 15) {
                ForEach(reading.metrics.prefix(3)) { metric in MetricCell(metric: metric, large: true) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(range.title)
        }
    }
}

struct ReadingStatus: View {
    let reading: MetricReading
    let error: String?

    var body: some View {
        if reading.failed, reading.alternative != nil, reading.enabled {
            Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                .help(error ?? "Couldn’t update").accessibilityLabel("Couldn’t update")
        } else if !reading.metrics.isEmpty || reading.hasValue {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let state = reading.state(at: context.date)
                if state == .cached || state == .stale, let date = reading.measuredAt {
                    HStack(spacing: 3) {
                        Image(systemName: state == .cached ? "exclamationmark.circle" : "clock").foregroundStyle(.orange)
                        Text(state.title + " ·")
                        Text(date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
                    }
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .help(error ?? "Last measured \(date.formatted())")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(state.title). Measured \(date.formatted())")
                } else if reading.staleAfter == nil, let date = reading.measuredAt, state == .current {
                    Text(date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
                        .font(.system(size: 11)).foregroundStyle(.secondary).help(date.formatted())
                        .accessibilityLabel("Measured \(date.formatted())")
                } else if state == .paused || state == .failed {
                    Text(state.title).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct MetricDrawer: View {
    let details: [MetricValue]
    let breakdowns: [MetricBreakdown]
    let daily: DailyComparison?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let daily {
                let peak = max(1, daily.today, daily.yesterday)
                VStack(alignment: .leading, spacing: 7) {
                    heading("\(daily.label.prefix(1).uppercased() + daily.label.dropFirst()) · Daily counts")
                    countRow("\(daily.dateLabel(daily.day)) so far", value: daily.today.formatted(),
                             fraction: Double(daily.today) / Double(peak))
                    countRow(daily.dateLabel(daily.previousDay), value: daily.yesterday.formatted(),
                             fraction: Double(daily.yesterday) / Double(peak))
                }
                .accessibilityElement(children: .contain)
            }
            if !details.isEmpty {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                    ForEach(Array(stride(from: 0, to: details.count, by: 2)), id: \.self) { index in
                        GridRow(alignment: .top) {
                            MetricCell(metric: details[index], large: false)
                            if index + 1 < details.count { MetricCell(metric: details[index + 1], large: false) }
                            else { Color.clear.frame(height: 0).accessibilityHidden(true) }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
            }
            ForEach(breakdowns) { breakdown in
                let scale = breakdown.countScale
                VStack(alignment: .leading, spacing: 7) {
                    heading(breakdown.title + (breakdown.truncated ? " · \(breakdown.rows.count) shown" : ""))
                    if breakdown.rows.isEmpty { Text("No data").font(.caption).foregroundStyle(.secondary) }
                    ForEach(Array(breakdown.rows.enumerated()), id: \.element.id) { index, row in
                        countRow(row.label, value: MetricReading.value(row.value) ?? "No data", fraction: scale?[index])
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            .lineLimit(1).help(title).accessibilityAddTraits(.isHeader)
    }

    private func countRow(_ label: String, value: String, fraction: Double?) -> some View {
        HStack(spacing: 10) {
            Text(label).lineLimit(1).help(label).frame(maxWidth: .infinity, alignment: .leading)
            if let fraction {
                GeometryReader { proxy in
                    Capsule().fill(.quaternary)
                        .overlay(alignment: .leading) {
                            Capsule().fill(.tint).frame(width: proxy.size.width * fraction)
                        }
                }.frame(width: 72, height: 4).accessibilityHidden(true)
            }
            Text(value).monospacedDigit().lineLimit(1).help(value)
                .frame(minWidth: 30, alignment: .trailing).layoutPriority(1)
        }
        .font(.system(size: 11))
        .metricAccessibility(label: label, value: value)
    }
}

/// macOS coalesces adjacent static text inside a scroll view. One group
/// per reading keeps each label paired with its value in navigation order.
private extension View {
    func metricAccessibility(label: String, value: String) -> some View {
        VStack(spacing: 0) {
            self.accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel(label)
                .accessibilityValue(value)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("metric-" + label)
    }
}
