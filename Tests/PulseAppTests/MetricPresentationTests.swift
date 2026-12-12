import Foundation
import Testing
@testable import Pulse
import PulseCore
import PulseWidgetData

@Suite struct MetricPresentationTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let project = ProjectConnection(name: "Paper Kite", intervalSeconds: 300)

    private func reading(_ value: String? = nil, age: TimeInterval = 0, failed: Bool = false,
                         updating: Bool = false, paused: Bool = false) -> MetricReading {
        var connection = project
        connection.enabled = !paused
        let sample = value.map {
            ProjectSnapshot(projectID: project.id, metrics: [MetricValue(id: UUID(), label: "Plays", value: $0)],
                            measuredAt: now.addingTimeInterval(-age), fetchedAt: now)
        }
        return MetricReading(project: connection, raw: sample, selected: sample, failed: failed, updating: updating)
    }

    @Test func zeroIsAReadingAndFailureDoesNotDiscardIt() {
        #expect(reading("0").state(at: now) == .current)
        #expect(reading("0", failed: true).state(at: now) == .cached)
        #expect(reading("0", failed: true).metrics.first?.value == "0")
        #expect(reading("0", paused: true).state(at: now) == .paused)
        #expect(reading("0", age: 900).state(at: now) == .current)
        #expect(reading("0", age: 901).state(at: now) == .stale)
        #expect(reading("0", age: 901, updating: true).state(at: now) == .stale)
    }

    @Test func missingEmptyAndFailedAreDistinct() {
        #expect(reading().state(at: now) == .waiting)
        #expect(reading(updating: true).state(at: now) == .updating)
        #expect(reading(failed: true).state(at: now) == .failed)
        for value in ["", "  \n", "—"] { #expect(reading(value).state(at: now) == .empty) }
        #expect(MetricReading.value("0.0%") == "0.0%")
    }

    @MainActor @Test func unavailableRangeNeverBorrowsLifetimeOrHidesProject() throws {
        let id = try #require(DemoData.projects.first?.id)
        let raw = ProjectSnapshot(projectID: id, metrics: [MetricValue(id: UUID(), label: "Readers", value: "51")],
                                  measuredAt: now, fetchedAt: now)
        let store = AppStore(examplesOnly: true, exampleSnapshots: [raw])
        let ids = store.displayedConnections.map(\.id)
        var publications = 0
        let subscription = store.$selectedRange.dropFirst().sink { _ in publications += 1 }
        defer { subscription.cancel() }
        store.selectRange(.last7Days)
        #expect(publications == 0)
        for period in [MetricTimeRange.last24Hours, .last7Days, .last30Days] {
            store.selectRange(period)
            #expect(store.displayedConnections.map(\.id) == ids)
            #expect(store.snapshot(for: id) == nil)
            #expect(store.sourceSnapshot(for: id) == nil)
            let reading = MetricReading(project: DemoData.projects[0], raw: store.rawSnapshot(for: id),
                                        selected: store.snapshot(for: id), failed: false, updating: false)
            #expect(reading.state(at: now) == .unavailable)
            #expect(reading.metrics.isEmpty)
            #expect(reading.alternative == .lifetime)
        }
        store.selectRange(.lifetime)
        #expect(store.snapshot(for: id)?.metrics.first?.value == "51")
        #expect(store.rawSnapshot(for: id) == raw)
        #expect(publications == 4)
    }

    @Test func missingHeadlineDoesNotHideStaleDrawerValues() {
        let sample = ProjectSnapshot(projectID: project.id, metrics: [MetricValue(id: UUID(), label: "Ratio", value: "—")],
                                     measuredAt: now.addingTimeInterval(-901), fetchedAt: now,
                                     details: [MetricValue(id: UUID(), label: "Visits", value: "0")])
        let reading = MetricReading(project: project, raw: sample, selected: sample, failed: false, updating: false)
        #expect(reading.state(at: now) == .stale)
        #expect(reading.hasValue)
    }

    @Test func sharedSummaryKeepsOriginalTimeAndNoData() {
        let metric = WidgetMetric(id: UUID(), label: "Books", value: "0")
        let period = WidgetRange(rawValue: "7d", title: "Last 7 days", measuredAt: now, metrics: [metric])
        var shared = WidgetProject(id: UUID(), name: "Elm", symbol: "book", ranges: [period])
        let missing = MetricReading(project: shared, range: .last30Days)
        #expect(missing.state(at: now) == .unavailable)
        #expect(missing.alternative == .last7Days)
        #expect(MetricReading(project: shared, range: .last7Days).state(at: now.addingTimeInterval(901)) == .current)
        shared.hasError = true
        #expect(MetricReading(project: shared, range: .last7Days).state(at: now) == .cached)
        shared.ranges = []
        #expect(MetricReading(project: shared, range: .last7Days).state(at: now) == .failed)
    }

    @Test func comparisonUsesDatedVisibleCountsOnly() throws {
        var source = try #require(DemoMetricRanges.snapshots(now: now).first?.forRange(.last24Hours))
        source.alertObservations = AlertObservations(daily: [
            DailyAlertObservation(id: "a", label: " Bookings ", today: 0, yesterday: 7, day: "2026-01-01")
        ])
        let comparison = try #require(DailyComparison.make(range: .last24Hours, source: source, visible: source))
        #expect(comparison.previousDay.formatted(.iso8601.year().month().day()) == "2025-12-31")
        #expect(comparison.today == 0)
        #expect(comparison.yesterday == 7)
        #expect(DailyComparison.make(range: .last7Days, source: source, visible: source) == nil)
        let hidden = source.applyingVisibility(MetricVisibility(hiddenMetricIDs: [source.metrics[1].id]))
        #expect(DailyComparison.make(range: .last24Hours, source: source, visible: hidden) == nil)
        source.alertObservations?.daily[0].day = "2026-02-30"
        #expect(DailyComparison.make(range: .last24Hours, source: source, visible: source) == nil)
        source.alertObservations?.daily[0].day = "2026-01-01"
        source.metrics.append(MetricValue(id: UUID(), label: "Bookings", value: "22"))
        #expect(DailyComparison.make(range: .last24Hours, source: source, visible: source) == nil)
    }

    @Test func countBarsNeverInventUnitsOrDivideByZero() {
        func scale(_ values: [String]) -> [Double]? {
            MetricBreakdown(id: "a", title: "Plays", rows: values.enumerated().map {
                MetricBreakdownRow(id: String($0.offset), label: "Demo", value: $0.element)
            }).countScale
        }
        #expect(scale(["12", "6", "0"]) == [1, 0.5, 0])
        #expect(scale(["0", "0"]) == nil)
        for other in ["", "-2", "£3", "1,000", "10%", "3.0", "—"] { #expect(scale(["12", other]) == nil) }
    }

    @MainActor @Test func changingExamplePeriodsKeepsDrawerMetricsAndMeasurement() throws {
        let store = AppStore(examplesOnly: true)
        let original = try #require(store.snapshot(for: DemoData.projects[0].id))
        for range in MetricTimeRange.allCases {
            store.selectRange(range)
            for project in store.displayedConnections {
                let sample = try #require(store.snapshot(for: project.id))
                #expect(sample.measuredAt == original.measuredAt)
                #expect(sample.details?.count == 2)
                if range != .last7Days { #expect(sample.breakdowns == nil) }
            }
        }
    }
}
