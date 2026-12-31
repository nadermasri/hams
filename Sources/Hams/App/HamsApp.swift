import SwiftUI
import SwiftData

@main
struct HamsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var controller = HamsController.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(controller: controller)
        } label: {
            MenuBarIcon(controller: controller)
        }
        .menuBarExtraStyle(.window)

        Window("Hams", id: "main") {
            MainWindowView()
                .frame(minWidth: 980, minHeight: 600)
                .hamsTint()
        }
        .modelContainer(controller.container)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updater.shared.checkForUpdates() }
            }
            CommandGroup(replacing: .help) {
                Button("Welcome Guide") { OnboardingWindowController.shared.show() }
                Button("Hams on GitHub") { NSWorkspace.shared.open(URL(string: "https://github.com/nadermasri/hams")!) }
                Button("Report a Problem…") { NSWorkspace.shared.open(URL(string: "https://github.com/nadermasri/hams/issues/new")!) }
            }
            CommandGroup(before: .sidebar) {
                Button("Home") { controller.selectedSessionID = nil; controller.showMainWindow() }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Divider()
            }
            CommandGroup(replacing: .newItem) {
                Button("New Note") { controller.newNote(); controller.showMainWindow() }
                    .keyboardShortcut("n")
            }
            CommandMenu("Note") {
                Button(controller.isRecording ? "Stop Recording" : "Record") {
                    if controller.isRecording { controller.stop() }
                    else if let s = controller.selectedSession { controller.start(mode: .notes, session: s) }
                    else { controller.start(mode: .notes, kind: .classroom) }
                }
                .keyboardShortcut("r")
                Button("Enhance Notes") {
                    if let s = controller.selectedSession { controller.enhance(s) }
                }
                .keyboardShortcut("e")
                .disabled(controller.selectedSession == nil)
                Divider()
                Button("Start Copilot") { controller.start(mode: .copilot, kind: .interview) }
                    .disabled(controller.isRecording)
                Button("Practice Interview…") { controller.showWindow("practice") }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
            }
        }
        .defaultSize(width: 1240, height: 780)

        Window("Practice interview", id: "practice") {
            PracticeView().hamsTint()
        }
        .defaultSize(width: 680, height: 600)

        Settings {
            SettingsView().hamsTint()
        }
    }
}

/// The menu bar icon is always on screen, so it's where we grab `openWindow` for the rest of the app
/// and open the notes window at launch.
struct MenuBarIcon: View {
    let controller: HamsController
    @Environment(\.openWindow) private var openWindow
    @State private var didLaunch = false

    var body: some View {
        Image(systemName: controller.isRunning
              ? (controller.mode == .copilot ? "sparkles" : "waveform.circle.fill")
              : "waveform")
            .onAppear {
                controller.openWindowAction = openWindow
                guard !didLaunch else { return }
                didLaunch = true
                if controller.settings.showInDock { controller.showMainWindow() }
                // First launch: the welcome guide walks through AI, permissions and language.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    OnboardingWindowController.shared.showIfNeeded()
                }
            }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            Permissions.clearOldScreenPermission()
            HamsController.shared.boot()
            SetupStatus.shared.refresh()
            Notifier.shared.setUp()
            AppSettings.shared.appearance.apply()
            HamsController.shared.purgeOldTrash()
            _ = Updater.shared   // starts Sparkle's background update checks
        }
    }

    /// Clicking the Dock icon with no window open brings the notes window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { MainActor.assumeIsolated { HamsController.shared.showMainWindow() } }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { HamsController.shared.saveBeforeQuit() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
