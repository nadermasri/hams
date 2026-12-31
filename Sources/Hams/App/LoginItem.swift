import Foundation
import ServiceManagement

/// "Open at login". macOS refuses its normal way (SMAppService) on Macs where Hams 0.2.4 or older,
/// which had a different signature, was already set to open at login. A LaunchAgent works there.
enum LoginItem {
    private static let label = (Bundle.main.bundleIdentifier ?? "app.hams.mac") + ".login"
    private static var agent: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isOn: Bool {
        SMAppService.mainApp.status == .enabled || agentOpensThisApp
    }

    /// False when the file points to a copy of Hams that has since moved.
    private static var agentOpensThisApp: Bool {
        guard let args = NSDictionary(contentsOf: agent)?["ProgramArguments"] as? [String] else { return false }
        return args.last == Bundle.main.bundlePath
    }

    static func set(_ on: Bool) throws {
        try? FileManager.default.removeItem(at: agent)
        guard on else {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            return
        }
        try? SMAppService.mainApp.register()
        if SMAppService.mainApp.status != .notFound { return }   // registered, or waiting for approval in System Settings
        // By path, not bundle ID: macOS can fail to find the ID, or pick an old copy in the Trash.
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": ["/usr/bin/open", Bundle.main.bundlePath],
            "RunAtLoad": true,
            "AssociatedBundleIdentifiers": Bundle.main.bundleIdentifier ?? "app.hams.mac",   // System Settings shows it as Hams
        ]
        try FileManager.default.createDirectory(at: agent.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: agent, options: .atomic)
    }
}
