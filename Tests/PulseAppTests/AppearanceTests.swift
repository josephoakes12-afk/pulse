import AppKit
import Foundation
import PulseCore
import Testing
@testable import Pulse

@Suite @MainActor struct AppearanceTests {
    @Test func systemInheritsAndFixedModesUseNativeColours() {
        #expect(PulseAppearance.system.native == nil)
        #expect(PulseAppearance.light.native?.name == .aqua)
        #expect(PulseAppearance.dark.native?.name == .darkAqua)
    }

    @Test func legacyAndUnknownChoicesKeepTheSavedRange() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("view-state.json")
        let args = ["--data-directory", directory.path]
        for state in [["range": "30d"], ["range": "30d", "appearance": "unknown"]] {
            try JSONEncoder().encode(state).write(to: file)
            let store = AppStore(arguments: args)
            #expect(store.storageError == nil)
            #expect(store.appearance == .system)
            #expect(store.selectedRange == .last30Days)
        }
    }

    @Test func choicePersistsAcrossRangeChangesAndPreviewOverrides() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let args = ["--data-directory", directory.path]
        let store = AppStore(arguments: args)
        store.selectRange(.last24Hours)
        store.selectAppearance(.dark)
        #expect(store.storageError == nil)
        let relaunched = AppStore(arguments: args)
        #expect(relaunched.appearance == .dark)
        #expect(relaunched.selectedRange == .last24Hours)

        let preview = AppStore(arguments: args + ["--light"])
        #expect(preview.appearance == .light)
        preview.selectRange(.lifetime)
        let reopened = AppStore(arguments: args)
        #expect(reopened.appearance == .dark)
        #expect(reopened.selectedRange == .lifetime)
        reopened.selectAppearance(.light)
        #expect(AppStore(arguments: args).appearance == .light)
        #expect(AppStore(arguments: args + ["--dark"]).appearance == .dark)
        reopened.selectAppearance(.system)
        #expect(AppStore(arguments: args).appearance == .system)
    }

    @Test func repeatedChoiceDoesNotRepublishOrChangeMetrics() {
        let store = AppStore(examplesOnly: true)
        let original = store.snapshot(for: DemoData.projects[0].id)
        var choices = [PulseAppearance]()
        let observer = store.$appearance.sink { choices.append($0) }
        defer { observer.cancel() }
        store.selectAppearance(.system)
        store.selectAppearance(.dark)
        store.selectAppearance(.dark)
        store.selectAppearance(.light)
        store.selectAppearance(.system)
        #expect(choices == [.system, .dark, .light, .system])
        #expect(store.snapshot(for: DemoData.projects[0].id) == original)
        #expect(store.selectedRange == .last7Days)
        #expect(store.refreshing.isEmpty)
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
