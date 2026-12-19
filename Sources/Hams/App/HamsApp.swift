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
        }
        .modelContainer(controller.container)
        .commands {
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
            }
        }
        .defaultSize(width: 1240, height: 780)

        Settings {
            SettingsView()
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
            }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { HamsController.shared.boot() }
    }

    /// Clicking the Dock icon with no window open brings the notes window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { MainActor.assumeIsolated { HamsController.shared.showMainWindow() } }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
