import SwiftUI
import AVFoundation
import CoreGraphics
import Speech
import ScreenCaptureKit

/// Hams' look: deep navy with a teal → blue → violet accent, matching the app icon.
enum Theme {
    static let accent = Color(red: 0.30, green: 0.86, blue: 0.80)
    static let blue = Color(red: 0.38, green: 0.66, blue: 1.0)
    static let violet = Color(red: 0.62, green: 0.50, blue: 1.0)
    static let gradient = LinearGradient(colors: [accent, blue, violet], startPoint: .leading, endPoint: .trailing)
    static let background = LinearGradient(colors: [Color(red: 0.07, green: 0.14, blue: 0.20), Color(red: 0.03, green: 0.04, blue: 0.08)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)

    static func color(for template: NoteTemplate) -> Color {
        switch template {
        case .auto: violet
        case .lecture: accent
        case .meeting: blue
        case .oneOnOne: .orange
        case .interview: .pink
        case .studyGuide: .yellow
        }
    }

    static var appIcon: NSImage { NSApp.applicationIconImage ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)! }
}

/// The app icon as a SwiftUI view.
struct HamsLogo: View {
    var size: CGFloat = 64
    var body: some View {
        Image(nsImage: Theme.appIcon).resizable().interpolation(.high).frame(width: size, height: size)
    }
}

/// A capsule badge, e.g. for templates.
struct Badge: View {
    let text: String
    let icon: String
    var color: Color = Theme.accent
    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }
}

/// Live input level bars shown while recording.
struct LevelMeter: View {
    let level: Double   // 0…1
    var bars = 5
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<bars, id: \.self) { i in
                let threshold = Double(i) / Double(bars)
                Capsule()
                    .fill(level > threshold ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.secondary.opacity(0.25)))
                    .frame(width: 3, height: 6 + CGFloat(i % 3 == 1 ? 8 : (i % 3 == 2 ? 4 : 0)) + CGFloat(i == bars / 2 ? 6 : 0))
            }
        }
        .animation(.easeOut(duration: 0.12), value: level)
    }
}

/// Computes a smoothed RMS level from audio buffers and publishes it ~15 times a second.
final class LevelTracker: @unchecked Sendable {
    private var last = Date.distantPast
    private let onLevel: @Sendable (Double) -> Void
    init(onLevel: @escaping @Sendable (Double) -> Void) { self.onLevel = onLevel }

    func process(_ buffer: AVAudioPCMBuffer) {
        guard Date().timeIntervalSince(last) > 0.066, let data = buffer.floatChannelData?[0] else { return }
        last = Date()
        let n = Int(buffer.frameLength)
        guard n > 0 else { return }
        var sum: Float = 0
        for i in 0..<n { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(n))
        let db = 20 * log10(max(rms, 0.000_01))           // about -100…0
        let level = Double(max(0, min(1, (db + 55) / 45))) // -55 dB → 0, -10 dB → 1
        onLevel(level)
    }
}

// MARK: - Permissions

enum Permissions {
    static var micGranted: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    static var micDenied: Bool {
        let s = AVCaptureDevice.authorizationStatus(for: .audio)
        return s == .denied || s == .restricted
    }
    static var screenGranted: Bool { CGPreflightScreenCaptureAccess() }

    /// CGPreflightScreenCaptureAccess often says "no" for apps that only capture audio, or right after
    /// the toggle is switched on. Asking ScreenCaptureKit for shareable content is the real test.
    static func probeScreen() async -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            return true
        } catch {
            return false
        }
    }

    static func requestMic() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

    /// Shows the macOS prompt the first time; afterwards opens System Settings.
    static func requestScreen() {
        if !CGRequestScreenCaptureAccess() { open("Privacy_ScreenCapture") }
    }

    static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    static func speechModelInstalled(_ localeID: String) async -> Bool {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else { return false }
        let t = SpeechTranscriber(locale: locale, preset: .transcription)
        return await AssetInventory.status(forModules: [t]) == .installed
    }

    static func downloadSpeechModel(_ localeID: String) async throws {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else {
            throw TranscriberError.unsupportedLocale(localeID)
        }
        let t = SpeechTranscriber(locale: locale, preset: .transcription)
        if let req = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await req.downloadAndInstall() }
    }
}
