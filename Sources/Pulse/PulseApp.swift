import AppKit
import Combine
import PulseCore
import SwiftUI
import UserNotifications

@main
enum PulseApp {
    @MainActor static func main() {
        let application = NSApplication.shared
        let delegate = PulseAppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class PulseAppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var appearanceObserver: AnyCancellable?
    private var panelObserver: NSObjectProtocol?
    private var didStartStore = false
    private var pendingWidgetLink: WidgetDeepLink?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureMenus()
        UNUserNotificationCenter.current().delegate = self
        appearanceObserver = AppStore.shared.appearanceChanges.sink { [weak self] choice in
            let appearance = choice.native
            NSApp.appearance = appearance
            self?.popover.appearance = appearance
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "Pulse")
            button.image?.isTemplate = true
            button.target = self
            button.action = #selector(togglePanel)
            button.toolTip = "Pulse — your projects at a glance"
        }
        statusItem = item
        popover.behavior = .transient
        // SwiftUI supplies each intermediate content height. AppKit must not
        // start a second resize animation for every one of those frames.
        popover.animates = false
        let controller = NSHostingController(rootView: PulsePanel(store: .shared))
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        panelObserver = NotificationCenter.default.addObserver(forName: .pulseShowPanel, object: nil, queue: .main) { [weak self] _ in
            // Let the setup window finish closing and its mouse event finish
            // before showing a transient popover, which would otherwise dismiss.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self?.showPanel() }
        }
        Task {
            await AppStore.shared.start()
            didStartStore = true
            if let link = pendingWidgetLink {
                pendingWidgetLink = nil
                openWidgetLink(link)
            }
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--show-panel") || (AppStore.shared.connections.isEmpty && !arguments.contains("--preview") && !arguments.contains("--connections") && !arguments.contains("--add-project")) {
                showPanel()
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--preview") { AppWindows.showPreview(store: .shared) }
        if ProcessInfo.processInfo.arguments.contains("--connections") { AppWindows.showConnections(store: .shared) }
        if ProcessInfo.processInfo.arguments.contains("--add-project") { AppWindows.showAddProject(store: .shared) }
    }

    @objc private func togglePanel() {
        if popover.isShown { popover.performClose(nil) } else { showPanel() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let link = urls.compactMap({ WidgetDeepLink(url: $0) }).first else { return }
        if didStartStore { openWidgetLink(link) }
        else { pendingWidgetLink = link }
    }

    private func openWidgetLink(_ link: WidgetDeepLink) {
        if let range = link.range { AppStore.shared.selectRange(range) }
        showPanel()
        if let id = link.projectID {
            DispatchQueue.main.async { AppStore.shared.widgetFocusProjectID = id }
        }
    }

    private func showPanel() {
        guard let button = statusItem?.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !popover.isShown { showPanel() }
        return false
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                           withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                           withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor [weak self] in self?.showPanel() }
        completionHandler()
    }

    @objc private func showConnections() { AppWindows.showGeneralSettings(store: .shared) }
    @objc private func addProject() { AppWindows.showAddProject(store: .shared) }
    @objc private func showExamples() { AppWindows.showExamples() }
    @objc private func showSupport() {
        NSWorkspace.shared.open(URL(string: "https://github.com/josephoakes12-afk/pulse/blob/main/AppStore/support.md")!)
    }
    @objc private func showPrivacyPolicy() {
        NSWorkspace.shared.open(URL(string: "https://github.com/josephoakes12-afk/pulse/blob/main/AppStore/privacy.md")!)
    }

    private func configureMenus() {
        let menu = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu(title: "Pulse")
        applicationMenu.addItem(withTitle: "About Pulse", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        applicationMenu.addItem(.separator())
        let add = applicationMenu.addItem(withTitle: "Add Project…", action: #selector(addProject), keyEquivalent: "n")
        add.target = self
        let settings = applicationMenu.addItem(withTitle: "Settings…", action: #selector(showConnections), keyEquivalent: ",")
        settings.target = self
        let examples = applicationMenu.addItem(withTitle: "Example Projects…", action: #selector(showExamples), keyEquivalent: "")
        examples.target = self
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: "Hide Pulse", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        applicationMenu.addItem(withTitle: "Quit Pulse", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationItem.submenu = applicationMenu
        menu.addItem(applicationItem)
        let edit = NSMenu(title: "Edit")
        for (title, selector, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        menu.addItem(editItem)
        let help = NSMenu(title: "Help")
        let support = help.addItem(withTitle: "Pulse Support", action: #selector(showSupport), keyEquivalent: "")
        support.target = self
        let privacy = help.addItem(withTitle: "Privacy Policy", action: #selector(showPrivacyPolicy), keyEquivalent: "")
        privacy.target = self
        let helpItem = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        helpItem.submenu = help
        menu.addItem(helpItem)
        NSApp.helpMenu = help
        NSApp.mainMenu = menu
    }
}

@MainActor
enum AppWindows {
    private static var connections: NSWindow?
    private static var preview: NSWindow?
    private static var addProject: NSWindow?
    private static var examples: NSWindow?

    static func showAddProject(store: AppStore) {
        let store = store.examplesOnly ? AppStore.shared : store
        if addProject?.isVisible != true {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 510, height: 470), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Add Project"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: AddProjectView(store: store) { [weak window] in window?.close() })
            window.center()
            addProject = window
        }
        addProject?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func showConnections(store: AppStore, selecting projectID: UUID? = nil) {
        showSettings(store: store, destination: projectID.map { .project($0) } ?? .connections)
    }

    private static func showSettings(store: AppStore, destination: SettingsDestination) {
        let store = store.examplesOnly ? AppStore.shared : store
        if connections == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 470), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "Pulse Settings"
            window.contentView = NSHostingView(rootView: ConnectionsView(store: store, initialDestination: destination))
            window.minSize = NSSize(width: 600, height: 440)
            window.isReleasedWhenClosed = false
            window.center()
            connections = window
        } else { NotificationCenter.default.post(name: .pulseShowSettings, object: destination) }
        connections?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func showCloudSync(store: AppStore) {
        showSettings(store: store, destination: .cloud)
    }

    static func showGeneralSettings(store: AppStore) {
        showSettings(store: store, destination: .general)
    }

    private static func panelWindow(store: AppStore, title: String) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 364, height: 680),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = title
        let host = NSHostingView(rootView: PulsePanel(store: store, windowed: true))
        host.sizingOptions = []
        window.contentView = host
        window.contentMinSize = NSSize(width: 364, height: 300)
        window.contentMaxSize = NSSize(width: 560, height: 1000)
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    static func showPreview(store: AppStore) {
        preview = panelWindow(store: store, title: "Pulse")
        preview?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func showExamples() {
        if examples == nil {
            examples = panelWindow(store: AppStore(examplesOnly: true), title: "Pulse — Example Projects")
        }
        examples?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
