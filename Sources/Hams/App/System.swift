import AppKit
import Carbon.HIToolbox
import CoreAudio
import SwiftUI

// MARK: - Global hotkeys (Carbon; no Accessibility permission needed)

@MainActor
final class HotKeys {
    static let shared = HotKeys()

    enum Action: UInt32 {
        case answerNow = 1, toggleOverlay = 2, bookmark = 3
        var key: (code: Int, mods: Int) {
            switch self {
            case .answerNow: (kVK_Space, optionKey | shiftKey)   // ⌥⇧Space
            case .toggleOverlay: (kVK_ANSI_H, optionKey | shiftKey) // ⌥⇧H
            case .bookmark: (kVK_ANSI_B, optionKey | shiftKey)      // ⌥⇧B
            }
        }
    }

    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var installed = false

    func register(_ action: Action, handler: @escaping () -> Void) {
        installHandlerIfNeeded()
        handlers[action.rawValue] = handler
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x48414D53 /* HAMS */), id: action.rawValue)
        RegisterEventHotKey(UInt32(action.key.code), UInt32(action.key.mods), id, GetApplicationEventTarget(), 0, &ref)
        if let ref { refs.append(ref) }
    }

    fileprivate func fire(_ id: UInt32) { handlers[id]?() }

    private func installHandlerIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            Task { @MainActor in HotKeys.shared.fire(id) }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

// MARK: - Call detection

/// Notices when a call probably started: the microphone is in use by another app while a
/// call app (Zoom, Teams, FaceTime, Webex, Slack, Discord, or a browser for Meet) is running.
@MainActor
final class CallDetector {
    var onCallStarted: ((String) -> Void)?
    private var timer: Timer?
    private var wasActive = false

    private let callApps: [String: String] = [
        "us.zoom.xos": "Zoom", "com.microsoft.teams2": "Teams", "com.microsoft.teams": "Teams",
        "com.apple.FaceTime": "FaceTime", "com.cisco.webexmeetingsapp": "Webex", "Cisco-Systems.Spark": "Webex",
        "com.tinyspeck.slackmacgap": "Slack", "com.hnc.Discord": "Discord", "net.whatsapp.WhatsApp": "WhatsApp",
        "com.google.Chrome": "Chrome", "com.apple.Safari": "Safari", "company.thebrowser.Browser": "Arc",
        "com.microsoft.edgemac": "Edge", "org.mozilla.firefox": "Firefox", "com.brave.Browser": "Brave"
    ]

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        // While Hams itself records, the mic is "in use" by us, so skip detection.
        guard !HamsController.shared.isRunning, !HamsController.shared.isStarting else { wasActive = true; return }
        let micBusy = Self.isDefaultInputInUse()
        let app = NSWorkspace.shared.runningApplications
            .compactMap { $0.bundleIdentifier.flatMap { callApps[$0] } }.first
        let active = micBusy && app != nil
        if active && !wasActive, let app { onCallStarted?(app) }
        wasActive = active
    }

    static func isDefaultInputInUse() -> Bool {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID) == noErr else { return false }
        var running: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }
}

// MARK: - "Call detected" and "Still recording?" prompts

@MainActor
final class StartPromptController {
    private var panel: FloatingPanel?
    private var dismissTask: Task<Void, Never>?

    func show(appName: String) {
        present(StartPromptView(appName: appName, onDismiss: { [weak self] in self?.hide() }))
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(25))
            if !Task.isCancelled { self?.hide() }
        }
    }

    /// Stays until it's answered, people talk again, or the recording stops.
    func showQuiet(minutes: Int) { present(QuietPromptView(minutes: minutes)) }

    private func present(_ view: some View) {
        hide()
        let size = NSSize(width: 330, height: 96)
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let p = FloatingPanel(contentRect: NSRect(x: screen.maxX - size.width - 16, y: screen.maxY - size.height - 12,
                                                  width: size.width, height: size.height))
        p.sharingType = .none
        p.contentView = NSHostingView(rootView: view)
        p.orderFrontRegardless()
        panel = p
    }

    func hide() {
        dismissTask?.cancel()
        panel?.orderOut(nil)
        panel = nil
    }
}

struct StartPromptView: View {
    let appName: String
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("همس").font(.headline)
                Text("Call detected in \(appName)").font(.subheadline)
                Spacer()
                Button(action: onDismiss) { Image(systemName: "xmark") }.buttonStyle(.borderless)
            }
            HStack {
                Button { HamsController.shared.start(mode: .notes, kind: .call) } label: {
                    Label("Take notes", systemImage: "note.text")
                }
                Button { HamsController.shared.start(mode: .copilot, kind: .interview) } label: {
                    Label("Copilot", systemImage: "sparkles")
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct QuietPromptView: View {
    let minutes: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Still recording?").font(.headline)
            Text("Almost nothing was said for \(minutes) min. Stopping in a minute.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Keep recording") { HamsController.shared.keepRecording() }
                Button("Stop now") { HamsController.shared.stop() }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
