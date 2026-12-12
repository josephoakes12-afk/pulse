import Foundation
import Testing
@testable import Pulse
import PulseCore

@Suite struct RefreshScopeTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func manualRefreshOnlyCollectsRequestedIdleProjects() {
        let first = ProjectConnection(name: "Paper Kite")
        let selected = ProjectConnection(name: "Fern")
        let paused = ProjectConnection(name: "Lantern", enabled: false)
        let busy = ProjectConnection(name: "Harbour")
        func targets(_ scope: RefreshScope) -> [UUID] {
            scope.targets(in: [first, selected, paused, busy], refreshing: [busy.id],
                          lastAttempts: [selected.id: now], now: now).map(\.id)
        }

        #expect(targets(.project(selected.id)) == [selected.id])
        #expect(targets(.project(paused.id)).isEmpty)
        #expect(targets(.project(busy.id)).isEmpty)
        #expect(targets(.project(UUID())).isEmpty)
        #expect(targets(.all) == [first.id, selected.id])
    }

    @Test func timerAndWakeRespectPollIntervalAndMinimumDelay() {
        let new = ProjectConnection(name: "Paper Kite")
        let regular = ProjectConnection(name: "Fern", intervalSeconds: 300)
        let fast = ProjectConnection(name: "Lantern", intervalSeconds: 5)
        let paused = ProjectConnection(name: "Harbour", enabled: false)
        func due(after seconds: TimeInterval) -> [UUID] {
            RefreshScope.due.targets(in: [new, regular, fast, paused], refreshing: [],
                lastAttempts: [regular.id: now, fast.id: now], now: now.addingTimeInterval(seconds)).map(\.id)
        }

        #expect(due(after: 59) == [new.id])
        #expect(due(after: 60) == [new.id, fast.id])
        #expect(due(after: 299) == [new.id, fast.id])
        #expect(due(after: 300) == [new.id, regular.id, fast.id])
    }

    @Test func onlySuccessfulInspectionsAreReusedAndManualRefreshCanRediscover() {
        let manual = RefreshScope.project(UUID())
        #expect(RefreshScope.due.shouldInspect(lastSuccess: nil, now: now))
        #expect(!RefreshScope.due.shouldInspect(lastSuccess: now, now: now.addingTimeInterval(3_600)))
        #expect(!manual.shouldInspect(lastSuccess: now, now: now.addingTimeInterval(59)))
        #expect(manual.shouldInspect(lastSuccess: now, now: now.addingTimeInterval(60)))
        #expect(RefreshScope.all.shouldInspect(lastSuccess: now, now: now.addingTimeInterval(60)))
    }

    @MainActor @Test func cloudRangeChangesKeepEnabledProjectsWithoutMetricsVisible() async {
        let project = ProjectConnection(name: "Paper Kite")
        let paused = ProjectConnection(name: "Harbour", enabled: false)
        let store = AppStore(examplesOnly: true)
        let summary = WidgetSnapshotBuilder.make(connections: [project, paused], snapshots: [:],
                                                 visibility: [:], defaultRange: .lifetime)
        store.setCloudSummary(summary)
        for range in MetricTimeRange.allCases {
            store.selectRange(range)
            #expect(store.cloudProjects.map(\.id) == [project.id])
            #expect(store.cloudProjects.first?.range(rawValue: range.rawValue) == nil)
        }
        await store.refreshProject(project.id)
        #expect(store.snapshots.isEmpty)
        #expect(store.errors.isEmpty)
        #expect(store.alertDeliveryPending.isEmpty)
    }
}
