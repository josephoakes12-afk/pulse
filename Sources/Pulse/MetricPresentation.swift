import Foundation
import PulseCore
import PulseWidgetData

/// Only the requested period supplies values. Other periods are navigation
/// options, never substitutes for an unavailable or empty reading.
struct MetricReading {
    let metrics: [MetricValue]
    let measuredAt: Date?
    let available: [MetricTimeRange]?
    let staleAfter: TimeInterval?
    private let sampleTime: Date?
    let hasValue: Bool
    let enabled: Bool
    let failed: Bool
    let updating: Bool

    init(project: ProjectConnection, raw: ProjectSnapshot?, selected: ProjectSnapshot?,
         failed: Bool, updating: Bool, example: Bool = false) {
        metrics = selected?.metrics ?? []
        hasValue = metrics.contains { Self.value($0.value) != nil } ||
            selected?.details?.contains { Self.value($0.value) != nil } == true ||
            selected?.breakdowns?.contains { group in group.rows.contains { Self.value($0.value) != nil } } == true
        measuredAt = selected?.measuredAt
        available = raw?.availableRanges
        staleAfter = Double(max(60, project.intervalSeconds)) * 3
        sampleTime = example ? selected?.fetchedAt : nil
        enabled = project.enabled
        self.failed = failed
        self.updating = updating
    }

    init(project: WidgetProject, range: MetricTimeRange) {
        let selected = project.range(rawValue: range.rawValue)
        metrics = selected?.metrics.map { MetricValue(id: $0.id, label: $0.label, value: $0.value) } ?? []
        measuredAt = selected?.measuredAt
        available = project.ranges.compactMap { MetricTimeRange(rawValue: $0.rawValue) }
        // Shared summaries carry a measurement date but no polling interval.
        staleAfter = nil
        sampleTime = nil
        hasValue = metrics.contains { Self.value($0.value) != nil }
        enabled = project.enabled
        failed = project.hasError
        updating = false
    }

    var alternative: MetricTimeRange? {
        guard let available, measuredAt == nil else { return nil }
        return available.contains(.lifetime) ? .lifetime : available.first
    }

    enum State: Equatable {
        case current, waiting, updating, paused, failed, cached, stale, unavailable, empty

        var title: String {
            switch self {
            case .current: "Connected"
            case .waiting: "Waiting for data"
            case .updating: "Updating…"
            case .paused: "Paused"
            case .failed: "Couldn’t update"
            case .cached: "Cached"
            case .stale: "Stale"
            case .unavailable: "Range unavailable"
            case .empty: "No data"
            }
        }
    }

    func state(at now: Date) -> State {
        guard enabled else { return .paused }
        if alternative != nil { return .unavailable }
        guard let measuredAt, hasValue else {
            if updating { return .updating }
            if failed { return .failed }
            return measuredAt == nil && available == nil ? .waiting : .empty
        }
        if failed { return .cached }
        if let staleAfter, (sampleTime ?? now).timeIntervalSince(measuredAt) > staleAfter { return .stale }
        return updating ? .updating : .current
    }

    static func value(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "—" ? nil : raw
    }
}

/// A source may already provide two daily counts for alerts. Keep the
/// source's calendar dates independent of local time and the rolling total.
struct DailyComparison: Equatable {
    let label: String
    let day: Date
    let previousDay: Date
    let today: Int64
    let yesterday: Int64

    static func make(range: MetricTimeRange, source: ProjectSnapshot, visible: ProjectSnapshot) -> Self? {
        guard range == .last24Hours, let observations = source.alertObservations?.daily,
              !observations.isEmpty else { return nil }
        func key(_ label: String) -> String { label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let catalog = source.metricCatalog
        for metric in visible.metricCatalog where MetricReading.value(metric.value) != nil {
            let name = key(metric.label)
            guard !name.isEmpty, catalog.filter({ key($0.label) == name }).count == 1 else { continue }
            let matches = observations.filter { key($0.label) == name }
            guard matches.count == 1, let item = matches.first, item.today >= 0, item.yesterday >= 0,
                  item.day.count == 10, let day = try? Date.ISO8601FormatStyle().year().month().day().parse(item.day),
                  day.formatted(.iso8601.year().month().day()) == item.day else { continue }
            return Self(label: metric.label, day: day, previousDay: day.addingTimeInterval(-86400),
                        today: item.today, yesterday: item.yesterday)
        }
        return nil
    }

    func dateLabel(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: .gmt).day().month(.abbreviated).year())
    }
}

extension MetricBreakdown {
    /// Scale only comparable, unformatted counts. Currency, rates, missing
    /// values and mixed units retain their original text without a graph.
    var countScale: [Double]? {
        let counts = rows.compactMap { row -> UInt64? in
            guard row.value.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return UInt64(row.value)
        }
        guard counts.count == rows.count, counts.count > 1, let peak = counts.max(), peak > 0 else { return nil }
        return counts.map { Double($0) / Double(peak) }
    }
}
