import AppKit
import PulseCore
import SwiftUI

enum SettingsDestination: Hashable {
    case connections, project(UUID), general, cloud
}

struct ConnectionsView: View {
    @ObservedObject var store: AppStore
    @State private var destination: SettingsDestination
    @StateObject private var preferences = AppPreferences()
    @State private var editor: EditorItem?
    @State private var removeCandidate: ProjectConnection?
    @State private var error: String?

    init(store: AppStore, initialDestination: SettingsDestination = .connections) {
        self.store = store
        _destination = State(initialValue: initialDestination)
    }

    private var selectedID: UUID? {
        if case .project(let id) = destination { return id }
        return nil
    }

    private func navigate(to requested: SettingsDestination) {
        destination = requested == .connections ? store.connections.first.map { .project($0.id) } ?? .connections : requested
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $destination) {
                Section("Connections") {
                    ForEach(store.connections) { project in
                        HStack(spacing: 8) {
                            iconButton(for: project, size: 22)
                            Text(project.name)
                        }.tag(SettingsDestination.project(project.id)).padding(.vertical, 3)
                    }
                }
                Section {
                    Label("General", systemImage: "gearshape").tag(SettingsDestination.general)
                        .accessibilityLabel("General settings")
                    Label("iCloud", systemImage: "icloud").tag(SettingsDestination.cloud)
                        .accessibilityLabel("iCloud sync settings")
                }
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button { AppWindows.showAddProject(store: store) } label: { Image(systemName: "plus") }.help("Add Project").accessibilityLabel("Add Project")
                    Button { removeCandidate = store.connections.first { $0.id == selectedID } } label: { Image(systemName: "minus") }.disabled(selectedID == nil).help("Remove connection").accessibilityLabel("Remove connection")
                    Spacer()
                }.buttonStyle(.borderless).padding(12).background(.bar)
            }
        } detail: {
            if destination == .general {
                GeneralSettings(preferences: preferences, appearance: Binding(
                    get: { store.appearance }, set: store.selectAppearance
                ))
            } else if destination == .cloud {
                PrivateCloudSyncSettings(store: store)
            } else if let project = store.connections.first(where: { $0.id == selectedID }) {
                Form {
                    Section {
                        LabeledContent("Connection", value: project.kind.title)
                        LabeledContent("Refresh", value: "Every \(project.intervalSeconds / 60) minutes")
                        let reading = MetricReading(project: project, raw: store.rawSnapshot(for: project.id),
                                                    selected: store.snapshot(for: project.id), failed: store.errors[project.id] != nil,
                                                    updating: store.refreshing.contains(project.id))
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            LabeledContent("Status", value: reading.state(at: context.date).title)
                        }
                        LabeledContent("Time range", value: store.selectedRange.title)
                        ForEach(reading.metrics) { metric in
                            LabeledContent(metric.label, value: MetricReading.value(metric.value) ?? "No data")
                        }
                        if let date = reading.measuredAt {
                            LabeledContent("Last measured") { Text(date, style: .relative).foregroundStyle(.secondary).help(date.formatted()) }
                        }
                        if store.alertDeliveryPending.contains(project.id) { Text("Alert delivery pending").font(.caption) }
                        if let message = store.errors[project.id] { Text(message).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
                    } header: {
                        HStack(spacing: 10) {
                            iconButton(for: project, size: 32)
                            Text(project.name).font(.title3.weight(.semibold))
                        }
                    }
                    Section {
                        ViewThatFits(in: .horizontal) {
                            HStack { connectionActions(project) }.fixedSize()
                            VStack(alignment: .leading, spacing: 8) { connectionActions(project) }
                        }
                    }
                    localDataSection
                }.formStyle(.grouped)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "point.3.connected.trianglepath.dotted").font(.system(size: 40, weight: .light)).foregroundStyle(.secondary)
                    Text("Bring your projects together.").font(.title3.weight(.semibold))
                    Text("Connect an API or database. Pick a few numbers.").font(.callout).foregroundStyle(.secondary)
                    Button("Add Project") { AppWindows.showAddProject(store: store) }.buttonStyle(.borderedProminent).controlSize(.regular)
                    Text("Credentials stay in Keychain.").font(.caption).foregroundStyle(.tertiary).padding(.top, 14)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(24)
            }
        }
        .frame(minWidth: 600, minHeight: 440)
        .sheet(item: $editor) { item in
            if item.credentialsOnly, let connection = item.connection { CredentialEditor(store: store, connection: connection) }
            else { ConnectionEditor(store: store, existing: item.connection) }
        }
        .confirmationDialog("Remove \(removeCandidate?.name ?? "connection")?", isPresented: Binding(get: { removeCandidate != nil }, set: { if !$0 { removeCandidate = nil } })) {
            Button("Remove connection", role: .destructive) {
                guard let project = removeCandidate else { return }
                Task { do { try await store.remove(project); navigate(to: .connections) } catch { self.error = error.localizedDescription }; removeCandidate = nil }
            }
            Button("Cancel", role: .cancel) { removeCandidate = nil }
        } message: { Text("This removes its settings, saved counts and credential from this Mac.") }
        .alert("Couldn’t update connection", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") { error = nil } } message: { Text(error ?? "") }
        .onChange(of: store.connections) { _, connections in
            if destination == .connections || selectedID.map({ id in !connections.contains { $0.id == id } }) == true {
                navigate(to: .connections)
            }
        }
        .onAppear { if destination == .connections { navigate(to: .connections) } }
        .onReceive(NotificationCenter.default.publisher(for: .pulseShowSettings)) {
            if let requested = $0.object as? SettingsDestination { navigate(to: requested) }
        }
    }

    @ViewBuilder private func connectionActions(_ project: ProjectConnection) -> some View {
        Button("Credentials…") { editor = EditorItem(connection: project, credentialsOnly: true) }
        Button("Advanced…") { editor = EditorItem(connection: project) }
        Button("Refresh") { Task { await store.refreshProject(project.id) } }
            .disabled(store.refreshing.contains(project.id) || !project.enabled)
            .help("Refresh \(project.name)")
        Button("Test alert") {
            Task { do { try await store.testNotification(for: project) } catch { self.error = error.localizedDescription } }
        }.disabled(!project.notificationsEnabled)
    }

    private var localDataSection: some View {
        Section {
            Text("Saved on this Mac. Refreshing pauses during sleep and resumes on wake.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func iconButton(for project: ProjectConnection, size: CGFloat) -> some View {
        ConnectionIconButton(symbol: project.symbol, imageData: project.iconImageData, size: size) { symbol, imageData in
            Task {
                do { try await store.updateIcon(projectID: project.id, symbol: symbol, imageData: imageData) }
                catch { self.error = error.localizedDescription }
            }
        }.accessibilityLabel("Change \(project.name) icon")
    }
    private struct EditorItem: Identifiable {
        var id = UUID()
        var connection: ProjectConnection?
        var credentialsOnly = false
    }
}

struct CredentialEditor: View {
    @ObservedObject var store: AppStore
    let connection: ProjectConnection
    @Environment(\.dismiss) private var dismiss
    @State private var secret = ""
    @State private var bearer = false
    @State private var loaded = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "key").foregroundStyle(.tint)
                Text("\(connection.name) Credentials").font(.headline)
                Spacer()
            }.padding(20)
            Form {
                SecureField(connection.kind == .postgres ? "Password" : connection.kind == .supabase ? "Access token / API key" : bearer ? "Token" : "Header value", text: $secret)
                Text("Saved securely in Keychain. Leave blank to remove the credential.").font(.caption).foregroundStyle(.secondary)
            }.formStyle(.grouped).disabled(saving || !loaded)
            if let error { Text(error).foregroundStyle(.red).font(.callout).padding(.horizontal, 20).padding(.bottom, 12) }
            Divider()
            HStack {
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(saving)
                Button("Save") {
                    saving = true
                    Task {
                        do {
                            let value = bearer && !secret.isEmpty && !secret.lowercased().hasPrefix("bearer ") ? "Bearer \(secret)" : secret
                            guard let current = store.connections.first(where: { $0.id == connection.id }) else {
                                throw PulseError.storage("This connection is no longer available.")
                            }
                            try await store.save(current, secret: value)
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                        saving = false
                    }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!loaded || saving)
            }.padding(16)
        }.frame(width: 440, height: 230)
        .onAppear {
            do {
                let value = try store.secret(for: connection.id)
                bearer = connection.kind == .http && connection.authHeader.lowercased() == "authorization" && (value.isEmpty || value.lowercased().hasPrefix("bearer "))
                secret = bearer && value.lowercased().hasPrefix("bearer ") ? String(value.dropFirst(7)) : value
                loaded = true
            } catch { self.error = "The saved credential couldn’t be read. Unlock Keychain and reopen this window." }
        }
    }
}

extension Notification.Name {
    static let pulseShowSettings = Notification.Name("local.pulse.show-settings")
}

private struct GeneralSettings: View {
    @ObservedObject var preferences: AppPreferences
    @Binding var appearance: PulseAppearance

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(PulseAppearance.allCases, id: \.self) { choice in
                        Text(choice.title).tag(choice)
                    }
                }.pickerStyle(.segmented)
                Toggle("Open at Login", isOn: Binding(get: { preferences.openAtLogin }, set: { enabled in
                    Task { await preferences.setOpenAtLogin(enabled) }
                })).disabled(preferences.loginBusy || !preferences.canConfigureLoginItem)
                if preferences.loginRequiresApproval || (preferences.canConfigureLoginItem && preferences.loginMessage != nil) {
                    Button("Open Login Items…") { preferences.openLoginItemsSettings() }
                }
                if let message = preferences.loginMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            } header: { Text("General").font(.title3.weight(.semibold)) }
            Section {
                LabeledContent("Version", value: preferences.versionLabel)
                if preferences.canCheckForUpdates {
                    HStack {
                        Button("Check for Updates") { Task { await preferences.checkForUpdates() } }
                            .disabled(preferences.checkingForUpdates)
                        if preferences.checkingForUpdates { ProgressView().controlSize(.small) }
                        if preferences.availableReleaseURL != nil {
                            Button("Download…") { preferences.openAvailableRelease() }
                        }
                    }
                    if let message = preferences.updateMessage {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.formStyle(.grouped)
        .onAppear { preferences.refreshLoginStatus() }
    }
}

private struct PrivateCloudSyncSettings: View {
    @ObservedObject var store: AppStore
    @State private var removalContext: PrivateCloudRemovalContext?
    @State private var removalError: String?
    var body: some View {
        Form {
            Section {
                Toggle("Private iCloud sync", isOn: Binding(get: { store.cloudSyncStatus.enabled }, set: { enabled in
                    Task { await store.setCloudSyncEnabled(enabled) }
                })).disabled(!store.cloudSyncStatus.configured || (store.cloudSyncStatus.working && !store.cloudSyncStatus.enabled))
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        if store.cloudSyncStatus.working { ProgressView().controlSize(.mini) }
                        Text(store.cloudSyncStatus.title).foregroundStyle(.secondary)
                    }
                }
                if let verified = store.cloudSyncStatus.verifiedAt {
                    LabeledContent("Last sync") { Text(verified, style: .relative).foregroundStyle(.secondary) }
                }
                if store.cloudSyncStatus.needsAccountApproval {
                    Button("Use this Apple Account") { Task { await store.setCloudSyncEnabled(true) } }
                } else if store.cloudSyncStatus.enabled || (store.cloudSyncStatus.copyRemoved && !store.connections.isEmpty) {
                    HStack {
                        if store.cloudSyncStatus.enabled {
                            Button("Sync now") { store.syncCloudNow() }.disabled(store.cloudSyncStatus.working)
                        }
                        if store.cloudSyncStatus.otherPublisherID != nil || store.cloudSyncStatus.copyRemoved, !store.connections.isEmpty {
                            Button("Use this Mac") { store.useThisMacForCloud() }.disabled(store.cloudSyncStatus.working)
                        }
                    }
                }
                if store.cloudSyncStatus.canRemoveCopy {
                    Button("Remove iCloud copy…", role: .destructive) {
                        removalContext = store.cloudSyncStatus.removalContext
                    }.disabled(store.cloudSyncStatus.working)
                }
            } header: { Text("iCloud").font(.title3.weight(.semibold)) }
            footer: { Text("Summary numbers and selected KPIs. Credentials stay on this Mac.") }
        }.formStyle(.grouped)
        .confirmationDialog("Remove iCloud copy?", isPresented: Binding(get: { removalContext != nil }, set: { if !$0 { removalContext = nil } })) {
            if let context = removalContext {
                Button("Remove iCloud copy", role: .destructive) {
                    removalContext = nil
                    Task {
                        do { try await store.removeCloudCopy(context: context) }
                        catch { removalError = error.localizedDescription }
                    }
                }
            }
            Button("Cancel", role: .cancel) { removalContext = nil }
        } message: {
            Text("Removes synced numbers and pauses uploads from your Macs. Local connections stay saved.")
        }
        .alert("Couldn’t remove iCloud copy", isPresented: Binding(get: { removalError != nil }, set: { if !$0 { removalError = nil } })) {
            Button("OK") { removalError = nil }
        } message: { Text(removalError ?? "") }
    }
}

struct ConnectionEditor: View {
    @ObservedObject var store: AppStore
    let existing: ProjectConnection?
    var initialSymbol = "square.stack.3d.up"
    var initialIconImageData: Data?
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ProjectConnection(name: "", metrics: [MetricDefinition(label: "Users", path: "metrics.users"), MetricDefinition(label: "Bookings · 7d", path: "metrics.bookings")])
    @State private var secret = ""
    @State private var error: String?
    @State private var testResult: ProjectSnapshot?
    @State private var working = false
    @State private var saving = false
    @State private var credentialLoaded = true

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(existing == nil ? "New Connection" : "Edit Connection").font(.headline)
                Spacer()
                Image(systemName: "lock.shield").foregroundStyle(.secondary).help("Credentials are saved in your Mac’s Keychain")
            }.padding(20)
            Divider()
            Form {
                Section {
                    LabeledContent("Name") {
                        HStack(spacing: 10) {
                            ConnectionIconButton(symbol: draft.symbol, imageData: draft.iconImageData) { symbol, imageData in
                                draft.symbol = symbol; draft.iconImageData = imageData
                            }.accessibilityLabel("Choose project icon")
                            TextField("Name", text: $draft.name, prompt: Text("My project")).labelsHidden()
                        }
                    }
                    Picker("Source", selection: $draft.kind) { ForEach(ConnectorKind.allCases, id: \.self) { Text($0.title).tag($0) } }
                }
                Section {
                    if draft.kind == .http {
                        TextField("URL", text: $draft.endpoint, prompt: Text("https://example.com/api/summary"))
                        TextField("Auth header", text: $draft.authHeader, prompt: Text("Authorization"))
                        SecureField("Header value", text: $secret, prompt: Text("Optional · e.g. Bearer token"))
                    } else if draft.kind == .postgres {
                        TextField("Database URL", text: $draft.endpoint, prompt: Text("postgresql://reader@host/database"))
                        SecureField("Password", text: $secret)
                        LabeledContent("Query") {
                            TextEditor(text: $draft.query).font(.system(.caption, design: .monospaced)).frame(minHeight: 74).padding(4).background(.background, in: RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                        }
                        Text("Use a read-only database account and one SELECT returning a single summary row. Passwords belong in the field above.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        TextField("URL", text: $draft.endpoint, prompt: Text("https://project.supabase.co/rest/v1"))
                        SecureField("Access token / API key", text: $secret)
                        LabeledContent("Query / count plan") {
                            TextEditor(text: $draft.query).font(.system(.caption, design: .monospaced)).frame(minHeight: 74).padding(4).background(.background, in: RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                        }
                        Text("Use the query or count plan from your project setup.").font(.caption).foregroundStyle(.secondary)
                    }
                } header: { Text("Connection") } footer: {
                    if draft.kind == .http { Text("Read-only GET. Use HTTPS, or HTTP for a local source. The header value is stored in Keychain.") }
                }
                Section {
                    ForEach($draft.metrics) { $metric in
                        HStack(spacing: 8) {
                            TextField("Label", text: $metric.label).labelsHidden().accessibilityLabel("Metric label").frame(maxWidth: .infinity)
                            TextField(draft.kind == .postgres ? "Column" : "JSON path", text: $metric.path).labelsHidden().font(.system(.body, design: .monospaced)).frame(maxWidth: .infinity)
                            Button { draft.metrics.removeAll { $0.id == metric.id } } label: { Image(systemName: "minus.circle").foregroundStyle(.secondary) }.buttonStyle(.borderless).disabled(draft.metrics.count <= 1).accessibilityLabel("Remove \(metric.label) metric")
                        }
                    }
                    if draft.metrics.count < 3 { Button("Add a number") { draft.metrics.append(MetricDefinition(label: "", path: "")) }.buttonStyle(.link) }
                } header: { Text("Numbers to show") } footer: {
                    Text(draft.kind == .postgres ? "Choose up to three columns from the returned row." : "Choose up to three values. For example, metrics.users reads users inside the metrics object.")
                }
                Section {
                    Picker("Refresh", selection: $draft.intervalSeconds) {
                        Text("Every minute").tag(60)
                        Text("Every 5 minutes").tag(300)
                        Text("Every 15 minutes").tag(900)
                        Text("Every 30 minutes").tag(1800)
                        Text("Every hour").tag(3600)
                    }
                    TextField("Project link", text: $draft.link, prompt: Text("Optional · opens your project"))
                    Toggle("Show desktop alerts for new events", isOn: $draft.notificationsEnabled)
                    Toggle("Keep this connection active", isOn: $draft.enabled)
                } footer: { Text("The first update sets a baseline. Alerts start with new events after that.") }
                if let result = testResult {
                    Section {
                        Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        ForEach(result.metrics) { LabeledContent($0.label, value: $0.value) }
                        if let coverage = result.coverage { Text(coverage).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                if let error { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
            }.formStyle(.grouped).scrollBounceBehavior(.basedOnSize).disabled(working || saving)
            Divider()
            HStack {
                Button(working ? "Testing…" : "Test connection") { Task { await test() } }.disabled(working || saving || !credentialLoaded || draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if working || saving { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(saving)
                Button("Save") { Task { await save() } }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(working || saving || !credentialLoaded)
            }.padding(16)
        }
        .frame(width: 550, height: 650)
        .onAppear {
            if let existing {
                draft = existing
                do { secret = try store.secret(for: existing.id) } catch { credentialLoaded = false; self.error = "The saved credential couldn’t be read. Unlock Keychain and reopen this connection." }
            } else { draft.symbol = initialSymbol; draft.iconImageData = initialIconImageData }
        }
        .onChange(of: draft.kind) { _, kind in
            testResult = nil
            if existing == nil && kind == .postgres {
                draft.endpoint = ""
                draft.query = "SELECT count(*) AS users FROM your_table"
                draft.metrics = [MetricDefinition(label: "Users", path: "users")]
            }
        }
        .onChange(of: draft) { _, _ in testResult = nil }
        .onChange(of: secret) { _, _ in testResult = nil }
    }

    private func cleanDraft() -> ProjectConnection {
        var connection = draft
        connection.name = connection.name.trimmingCharacters(in: .whitespacesAndNewlines)
        connection.endpoint = connection.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        connection.link = connection.link.trimmingCharacters(in: .whitespacesAndNewlines)
        connection.metrics = connection.metrics.map { var metric = $0; metric.label = metric.label.trimmingCharacters(in: .whitespacesAndNewlines); metric.path = metric.path.trimmingCharacters(in: .whitespacesAndNewlines); return metric }
        return connection
    }
    private func test() async {
        working = true; error = nil; testResult = nil
        defer { working = false }
        do {
            let connection = cleanDraft()
            try ConnectorValidation.validate(connection)
            testResult = try await store.collect(connection, secret: secret.isEmpty ? nil : secret)
        } catch { self.error = error.localizedDescription }
    }
    private func save() async {
        saving = true; error = nil
        defer { saving = false }
        do {
            var connection = cleanDraft()
            // A card icon can change while this editor is open. Preserve that
            // newer choice unless the icon was explicitly edited here too.
            if let existing, draft.symbol == existing.symbol, draft.iconImageData == existing.iconImageData,
               let current = store.connections.first(where: { $0.id == existing.id }) {
                connection.symbol = current.symbol; connection.iconImageData = current.iconImageData
            }
            try await store.save(connection, secret: secret); dismiss()
        }
        catch { self.error = error.localizedDescription }
    }
}
