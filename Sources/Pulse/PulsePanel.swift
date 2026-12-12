import AppKit
import PulseCore
import PulseWidgetData
import SwiftUI

struct PulsePanel: View {
    @ObservedObject var store: AppStore
    var windowed = false
    @State private var expanded: UUID?
    @State private var hovered: UUID?
    @State private var viewError: String?
    @State private var errorTitle = "Couldn’t save changes"
    @State private var infoProject: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if windowed { panelContent }
            else { IntegralPanelLayout { panelContent.fixedSize(horizontal: false, vertical: true) } }
        }
        .background(.regularMaterial)
        .background(RangeShortcuts(store: store))
        .onChange(of: store.selectedRange) { _, _ in infoProject = nil }
        .onChange(of: store.displayedConnections.map(\.id)) { _, ids in
            if let expanded, !ids.contains(expanded) { self.expanded = nil }
        }
        .onChange(of: store.widgetFocusProjectID) { _, id in
            guard let id else { return }
            if !store.isCloudReceiver, store.displayedConnections.contains(where: { $0.id == id }) { expanded = id }
            DispatchQueue.main.async { store.widgetFocusProjectID = nil }
        }
        .alert(errorTitle, isPresented: Binding(get: { viewError != nil }, set: { if !$0 { viewError = nil } })) {
            Button("OK") { viewError = nil }
        } message: { Text(viewError ?? "") }
    }

    private var panelContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg").accessibilityHidden(true).font(.system(size: 17, weight: .medium)).foregroundStyle(.tint)
                Text("Pulse").font(.system(size: 16, weight: .semibold))
                Spacer()
                if store.isDemo || store.examplesOnly { Text("DEMO").font(.system(size: 9, weight: .semibold, design: .rounded)).tracking(0.6).padding(.horizontal, 7).padding(.vertical, 4).background(.quaternary, in: Capsule()).foregroundStyle(.secondary).accessibilityLabel("Example data") }
                Menu {
                    ForEach(Array(MetricTimeRange.allCases.enumerated()), id: \.element) { index, range in
                        Button {
                            store.selectRange(range)
                        } label: {
                            if range == store.selectedRange { Label(range.title, systemImage: "checkmark") }
                            else { Text(range.title) }
                        }.keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                    }
                } label: { Text(store.selectedRange.shortTitle).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary) }
                .menuStyle(.borderlessButton).fixedSize().help("Time range (⌘1–⌘4)").accessibilityLabel("Time range: \(store.selectedRange.title)")
                Button { AppWindows.showAddProject(store: store) } label: { Image(systemName: "plus").frame(width: 14, height: 14) }
                    .buttonStyle(.borderless).help("Add Project").accessibilityLabel("Add Project").keyboardShortcut("n")
                if store.isRefreshing { ProgressView().controlSize(.mini).frame(width: 14, height: 14).accessibilityLabel("Updating") }
            }.padding(.horizontal, 20).padding(.top, 19).padding(.bottom, 17)
            Divider().padding(.horizontal, 20)

            if windowed || (store.isCloudReceiver ? store.cloudProjects.count : store.displayedConnections.count) > 3 {
                ScrollViewReader { proxy in
                    ScrollView { rows }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(height: windowed ? nil : 460)
                        .onChange(of: store.isCloudReceiver ? store.widgetFocusProjectID : expanded) { _, id in
                            if let id { proxy.scrollTo(id, anchor: .top) }
                        }
                }
            } else { rows }

            if let storageError = store.storageError {
                Label(storageError, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).padding(.horizontal, 20).padding(.bottom, 12)
            }
            Divider()
            HStack(spacing: 8) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let status = footer(now: context.date)
                    HStack(spacing: 8) {
                        Circle().fill(status.color).frame(width: 5, height: 5).accessibilityHidden(true)
                        Text(status.text).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 2)
                Menu {
                    Button("Add Project…") { AppWindows.showAddProject(store: store) }
                    Button("Refresh") { Task { await store.refreshAll() } }.keyboardShortcut("r").disabled(store.isDemo || store.isRefreshing || store.connections.isEmpty)
                    Button("Connections…") { AppWindows.showConnections(store: store) }
                    Button("Settings…") { AppWindows.showGeneralSettings(store: store) }.keyboardShortcut(",")
                    Button("iCloud…") { AppWindows.showCloudSync(store: store) }
                    if store.connections.isEmpty { Button(store.showExamples ? "Hide example projects" : "Show example projects") { store.showExamples.toggle() } }
                    if !store.isDemo { Button("Example Projects…") { AppWindows.showExamples() } }
                    Divider()
                    Button("Quit Pulse") { NSApp.terminate(nil) }.keyboardShortcut("q")
                } label: { Image(systemName: "gearshape").font(.system(size: 12)) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Pulse settings").accessibilityLabel("Pulse settings")
            }.padding(.horizontal, 20).padding(.vertical, 13)
        }.frame(width: windowed ? nil : 364)
    }

    @ViewBuilder private var rows: some View {
        if store.isCloudReceiver { cloudProjectRows }
        else if store.displayedConnections.isEmpty { emptyState }
        else { projectList }
    }

    private var cloudProjectRows: some View {
        let projects = store.cloudProjects
        return VStack(spacing: 0) {
            if projects.isEmpty {
                Text("No shared projects").font(.system(size: 12)).foregroundStyle(.secondary).padding(24)
            } else {
                ForEach(Array(projects.enumerated()), id: \.element.id) { index, project in
                    let reading = MetricReading(project: project, range: store.selectedRange)
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: project.symbol).accessibilityHidden(true).font(.system(size: 17)).foregroundStyle(.secondary)
                            .frame(width: 32, height: 32).background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(project.name).font(.system(size: 13, weight: .semibold))
                                Spacer()
                                ReadingStatus(reading: reading, error: nil)
                                Image(systemName: "icloud").font(.system(size: 10)).foregroundStyle(.secondary).help("Summary from your iCloud account")
                            }
                            HeadlineMetrics(reading: reading, range: store.selectedRange, select: store.selectRange)
                        }
                    }.padding(.horizontal, 20).padding(.vertical, 16)
                    .id(project.id)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(project.name)
                    if index < projects.count - 1 { Divider().padding(.leading, 65).padding(.trailing, 20) }
                }
            }
        }.padding(.vertical, 4)
    }

    private var projectList: some View {
        VStack(spacing: 0) {
            ForEach(Array(store.displayedConnections.enumerated()), id: \.element.id) { index, connection in
                projectRow(connection).id(connection.id)
                if index < store.displayedConnections.count - 1 { Divider().padding(.leading, 65).padding(.trailing, 20) }
            }
        }.padding(.vertical, 4)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.stack.3d.up").font(.system(size: 28, weight: .light)).foregroundStyle(.secondary)
            Button("Add Project") { AppWindows.showAddProject(store: store) }.buttonStyle(.borderedProminent).controlSize(.small)
        }.frame(maxWidth: .infinity).padding(.vertical, 32)
    }

    private func projectRow(_ project: ProjectConnection) -> some View {
        let raw = store.rawSnapshot(for: project.id)
        let source = raw?.forRange(store.selectedRange)
        let snapshot = source?.applyingVisibility(store.metricVisibilities[project.id] ?? MetricVisibility())
        let reading = MetricReading(project: project, raw: raw, selected: snapshot, failed: store.errors[project.id] != nil,
                                    updating: store.refreshing.contains(project.id), example: store.isDemo)
        let details = snapshot?.details ?? []
        let breakdowns = snapshot?.breakdowns ?? []
        let daily = source.flatMap { source in
            snapshot.flatMap { DailyComparison.make(range: store.selectedRange, source: source, visible: $0) }
        }
        let hasDrawer = !details.isEmpty || !breakdowns.isEmpty || daily != nil
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                ConnectionIconButton(symbol: project.symbol, imageData: project.iconImageData) { symbol, imageData in
                    Task {
                        do { try await store.updateIcon(projectID: project.id, symbol: symbol, imageData: imageData) }
                        catch { errorTitle = "Couldn’t change icon"; viewError = error.localizedDescription }
                    }
                }.accessibilityLabel("Change \(project.name) icon")
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        projectName(project).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 0)
                        ReadingStatus(reading: reading, error: store.errors[project.id])
                        if store.alertDeliveryPending.contains(project.id) {
                            Image(systemName: "bell.badge").foregroundStyle(.orange)
                                .help("Alert delivery pending").accessibilityLabel("Alert delivery pending")
                        }
                        if let source, !source.metrics.isEmpty || source.details?.isEmpty == false || source.coverage != nil {
                            metricMenu(project, source: source)
                        }
                        if hasDrawer { drawerButton(project) }
                    }
                    HeadlineMetrics(reading: reading, range: store.selectedRange, select: store.selectRange)
                }
            }.padding(.horizontal, 20).padding(.vertical, 16)

            if hasDrawer {
                DrawerReveal(isExpanded: expanded == project.id) {
                    MetricDrawer(details: details, breakdowns: breakdowns, daily: daily)
                        .id(store.selectedRange)
                }.padding(.leading, 65).padding(.trailing, 20)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(project.name)
    }

    private func drawerButton(_ project: ProjectConnection) -> some View {
        let open = expanded == project.id
        func setOpen(_ value: Bool) {
            withAnimation(reduceMotion ? nil : DrawerMotion.reveal) { expanded = value ? project.id : nil }
        }
        return Button { setOpen(!open) } label: {
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                .rotationEffect(.degrees(open ? 90 : 0)).frame(width: 18, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable()
        .onKeyPress(.rightArrow) { setOpen(true); return .handled }
        .onKeyPress(.leftArrow) { setOpen(false); return .handled }
        .onKeyPress(keys: [.return, .space]) { _ in setOpen(!open); return .handled }
        .help(open ? "Hide details" : "Show details")
        .accessibilityLabel("\(project.name) statistics")
        .accessibilityValue(open ? "Expanded" : "Collapsed")
        .accessibilityHint("Use the left and right arrows to collapse or expand")
    }

    private func metricMenu(_ project: ProjectConnection, source: ProjectSnapshot) -> some View {
        let candidates = source.metricCatalog
        let headlines = store.snapshot(for: project.id)?.metrics ?? []
        return Menu {
            Section("Headline") {
                ForEach(candidates) { metric in
                    if headlines.count == 3, !headlines.contains(where: { $0.id == metric.id }) {
                        Menu(metric.label) {
                            ForEach(headlines) { current in
                                Button("Replace \(current.label)") {
                                    Task {
                                        do { try await store.replaceHeadline(metric.id, replacing: current.id, projectID: project.id) }
                                        catch { errorTitle = "Couldn’t save KPIs"; viewError = error.localizedDescription }
                                    }
                                }
                            }
                        }
                    } else { metricToggle(metric, projectID: project.id, placement: .headline) }
                }
            }
            Menu("More") {
                ForEach(candidates) { metric in
                    metricToggle(metric, projectID: project.id, placement: .drawer)
                }
            }
            if let groups = source.breakdowns, !groups.isEmpty {
                Menu("Breakdowns") {
                    ForEach(groups) { group in
                        Toggle(group.title, isOn: Binding(
                            get: { store.breakdownIsVisible(group.id, projectID: project.id) },
                            set: { visible in
                                Task {
                                    do { try await store.setBreakdownVisible(visible, breakdownID: group.id, projectID: project.id) }
                                    catch { errorTitle = "Couldn’t save KPIs"; viewError = error.localizedDescription }
                                }
                            }
                        )).disabled(!store.breakdownIsVisible(group.id, projectID: project.id) && (store.snapshot(for: project.id)?.breakdowns?.count ?? 0) >= 2)
                    }
                }
            }
            if store.metricVisibilities[project.id].map({ $0 != MetricVisibility() }) ?? false {
                Divider()
                Button("Reset KPIs") {
                    Task {
                        do { try await store.resetKPIs(projectID: project.id) }
                        catch { errorTitle = "Couldn’t save KPIs"; viewError = error.localizedDescription }
                    }
                }
            }
            if source.coverage != nil {
                Divider()
                Button("About this data") {
                    DispatchQueue.main.async { infoProject = project.id }
                }
            }
        } label: {
            Image(systemName: "info.circle").font(.system(size: 11)).foregroundStyle(.secondary)
                .frame(width: 18, height: 18).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Choose KPIs").accessibilityLabel("\(project.name) KPIs")
        .popover(isPresented: Binding(get: { infoProject == project.id }, set: { if !$0, infoProject == project.id { infoProject = nil } }), arrowEdge: .trailing) {
            Text(source.coverage ?? "").font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled).frame(width: 250, alignment: .leading).padding(14)
        }
    }

    private func metricToggle(_ metric: MetricValue, projectID: UUID, placement: MetricPlacement) -> some View {
        Toggle(metric.label, isOn: Binding(
            get: { store.metricIsVisible(metric.id, projectID: projectID, placement: placement) },
            set: { visible in
                Task {
                    do { try await store.setMetricVisible(visible, metricID: metric.id, projectID: projectID, placement: placement) }
                    catch { errorTitle = "Couldn’t save KPIs"; viewError = error.localizedDescription }
                }
            }
        ))
        .disabled(!store.canSetMetric(metric.id, visible: !store.metricIsVisible(metric.id, projectID: projectID, placement: placement), projectID: projectID, placement: placement))
    }

    @ViewBuilder private func projectName(_ project: ProjectConnection) -> some View {
        if let url = SourceLink.url(for: project) {
            Link(destination: url) {
                Text(project.name).underline(hovered == project.id).foregroundStyle(hovered == project.id ? Color.accentColor : Color.primary)
            }.buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).help(url.absoluteString)
                .onHover { hovered = $0 ? project.id : nil }
                .accessibilityHint("Open the source in your default browser")
                .contextMenu { Button("Settings…") { AppWindows.showConnections(store: store, selecting: project.id) } }
        } else {
            Text(project.name).font(.system(size: 13, weight: .semibold))
                .contextMenu { Button("Settings…") { AppWindows.showConnections(store: store, selecting: project.id) } }
        }
    }

    private func footer(now: Date) -> (text: String, color: Color) {
        if store.isDemo { return ("Example data", .secondary) }
        let readings: [MetricReading]
        if store.isCloudReceiver {
            readings = store.cloudProjects.map { MetricReading(project: $0, range: store.selectedRange) }
            if readings.isEmpty { return ("From iCloud", .secondary) }
        } else {
            if store.connections.isEmpty { return ("Local to this Mac", .secondary) }
            if store.isRefreshing { return ("Updating…", .secondary) }
            readings = store.connections.filter(\.enabled).map { project in
                MetricReading(project: project, raw: store.rawSnapshot(for: project.id), selected: store.snapshot(for: project.id),
                              failed: store.errors[project.id] != nil, updating: false)
            }
            if readings.isEmpty { return ("Paused", .secondary) }
        }
        let states = readings.map { $0.state(at: now) }
        if readings.contains(where: \.failed) { return ("Couldn’t update all projects", .orange) }
        if states.contains(.stale) { return ("Data may be out of date", .orange) }
        if states.contains(.waiting) { return ("Waiting for data", .secondary) }
        if states.contains(.unavailable) || states.contains(.empty) {
            return (states.contains(.current) ? "Partial data for this range" : "No data for this range", .secondary)
        }
        if !store.alertDeliveryPending.isEmpty { return ("Alert delivery pending", .orange) }
        guard let oldest = readings.compactMap(\.measuredAt).min() else { return ("No data", .secondary) }
        let prefix = store.isCloudReceiver ? "iCloud · " : ""
        let time = now.timeIntervalSince(oldest) < 60 ? "just now" : oldest.formatted(.relative(presentation: .numeric))
        return (prefix + "Updated " + time, store.isCloudReceiver ? .secondary : .green)
    }
}

/// A SwiftUI menu advertises its shortcuts while open. Route the same keys
/// through this panel's responder chain while the menu is closed.
private struct RangeShortcuts: NSViewRepresentable {
    let store: AppStore

    final class KeyView: NSView {
        weak var store: AppStore?

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
                  let key = event.charactersIgnoringModifiers, let index = Int(key),
                  (1...MetricTimeRange.allCases.count).contains(index), let store else {
                return super.performKeyEquivalent(with: event)
            }
            store.selectRange(MetricTimeRange.allCases[index - 1])
            return true
        }
    }

    func makeNSView(context: Context) -> KeyView { KeyView() }
    func updateNSView(_ view: KeyView, context: Context) { view.store = store }
}
