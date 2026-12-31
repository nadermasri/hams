import SwiftUI
import AVFoundation
import CoreGraphics
import Speech
import ScreenCaptureKit

/// A colour palette the user can pick in Settings › General. Each has three stops for gradients.
enum AccentStyle: String, CaseIterable, Identifiable {
    case hams, lagoon, ocean, violet, sunset, rose, forest
    var id: String { rawValue }
    var label: String {
        switch self {
        case .hams: "Hams"
        case .lagoon: "Lagoon"
        case .ocean: "Ocean"
        case .violet: "Violet"
        case .sunset: "Sunset"
        case .rose: "Rose"
        case .forest: "Forest"
        }
    }
    var stops: [Color] {
        switch self {
        case .hams: [Theme.sage, Theme.sage, Theme.sageDeep]
        case .lagoon: [Color(red: 0.30, green: 0.86, blue: 0.80), Color(red: 0.38, green: 0.66, blue: 1.0), Color(red: 0.62, green: 0.50, blue: 1.0)]
        case .ocean: [Color(red: 0.35, green: 0.70, blue: 1.0), Color(red: 0.30, green: 0.50, blue: 1.0), Color(red: 0.45, green: 0.38, blue: 0.98)]
        case .violet: [Color(red: 0.70, green: 0.52, blue: 1.0), Color(red: 0.58, green: 0.42, blue: 1.0), Color(red: 0.92, green: 0.45, blue: 0.85)]
        case .sunset: [Color(red: 1.0, green: 0.62, blue: 0.32), Color(red: 1.0, green: 0.45, blue: 0.45), Color(red: 0.92, green: 0.38, blue: 0.70)]
        case .rose: [Color(red: 1.0, green: 0.48, blue: 0.62), Color(red: 0.95, green: 0.40, blue: 0.78), Color(red: 0.72, green: 0.45, blue: 1.0)]
        case .forest: [Color(red: 0.40, green: 0.85, blue: 0.50), Color(red: 0.25, green: 0.78, blue: 0.62), Color(red: 0.30, green: 0.70, blue: 0.85)]
        }
    }
}

private func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
    func c(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    return Color(nsColor: NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? c(dark) : c(light) })
}

/// Hams' look, taken from the logo: deep green ink on warm paper. Other accents can be picked in Settings.
enum Theme {
    /// The logo's dark green, and its cream.
    static let ink = dyn(0x263832, 0xF0EEE3)
    static let onInk = dyn(0xF0EEE3, 0x263832)
    /// Readable green for accents on the page (lighter in Dark mode).
    static let sage = dyn(0x2F6150, 0x9CC8B2)
    static let sageDeep = dyn(0x263832, 0x84B49C)
    /// A barely-there tint for cards like the summary.
    static let wash = dyn(0xF3F1E8, 0x26332E)

    static var style: AccentStyle { AppSettings.shared.accentStyle }
    static var accent: Color { style.stops[0] }
    static var blue: Color { style.stops[1] }
    static var violet: Color { style.stops[2] }
    static var gradient: LinearGradient { LinearGradient(colors: style.stops, startPoint: .leading, endPoint: .trailing) }
    static var softGradient: LinearGradient {
        LinearGradient(colors: style.stops.map { $0.opacity(0.18) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Fixed colours per note type, so Classes / Calls / Interviews are easy to tell apart.
    static func color(for kind: SessionKind) -> Color {
        guard AppSettings.shared.colorfulFolders else { return .secondary }
        return switch kind {
        case .classroom: Color(red: 0.30, green: 0.80, blue: 0.70)
        case .call: Color(red: 0.38, green: 0.62, blue: 1.0)
        case .interview: Color(red: 0.98, green: 0.48, blue: 0.62)
        }
    }

    /// Folder colours: picked by the user, or a stable colour from the name.
    static let folderPalette: [Color] = [
        Color(red: 0.30, green: 0.80, blue: 0.70), Color(red: 0.38, green: 0.62, blue: 1.0), Color(red: 0.65, green: 0.50, blue: 1.0),
        Color(red: 0.98, green: 0.48, blue: 0.62), Color(red: 1.0, green: 0.62, blue: 0.32), Color(red: 0.95, green: 0.80, blue: 0.30),
        Color(red: 0.45, green: 0.82, blue: 0.45), Color(red: 0.60, green: 0.65, blue: 0.72),
    ]
    static let folderColorNames = ["Teal", "Blue", "Purple", "Pink", "Orange", "Yellow", "Green", "Gray"]

    /// A folder keeps the colour it was given. New folders get the least-used colour (never gray),
    /// so courses look different from each other.
    private static var folderKey: String { Demo.isOn ? "demoFolderColors" : "folderColors" }

    static func folderIndex(_ name: String) -> Int {
        var saved = UserDefaults.standard.dictionary(forKey: folderKey) as? [String: Int] ?? [:]
        if let i = saved[name] { return i }
        let pool = Array(0..<(folderPalette.count - 1))
        let used = Dictionary(grouping: saved.values, by: { $0 }).mapValues(\.count)
        let pick = pool.min { (used[$0] ?? 0, $0) < (used[$1] ?? 0, $1) } ?? 0
        saved[name] = pick
        UserDefaults.standard.set(saved, forKey: folderKey)
        return pick
    }
    static func folderColor(_ name: String) -> Color {
        guard AppSettings.shared.colorfulFolders, !name.isEmpty else { return .secondary }
        return folderPalette[folderIndex(name)]
    }
    static func setFolderColor(_ name: String, _ index: Int) {
        var d = UserDefaults.standard.dictionary(forKey: folderKey) ?? [:]
        d[name] = index
        UserDefaults.standard.set(d, forKey: folderKey)
        FolderColorBump.shared.version += 1
    }
    static let background = LinearGradient(colors: [Color(red: 0.07, green: 0.14, blue: 0.20), Color(red: 0.03, green: 0.04, blue: 0.08)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)

    static func color(for template: NoteTemplate) -> Color {
        guard AppSettings.shared.colorfulFolders else { return .secondary }
        return switch template {
        case .auto: violet
        case .lecture: accent
        case .meeting: blue
        case .oneOnOne: .orange
        case .interview: .pink
        case .studyGuide: .yellow
        }
    }

    /// Light grey "desk" behind the page, and the white page itself (dark equivalents in Dark mode).
    static let desk = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.10, green: 0.137, blue: 0.125, alpha: 1)
            : NSColor(srgbRed: 0.965, green: 0.961, blue: 0.941, alpha: 1)
    })
    static let page = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(srgbRed: 0.137, green: 0.176, blue: 0.161, alpha: 1) : .white
    })
    static let hairline = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.07)
    })

    static var appIconImage: NSImage? { NSApp.applicationIconImage }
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

    /// Hams 0.2.4 and older had a different signature. macOS keeps showing their permission as
    /// "on" but refuses it, and keeps asking. Clearing it once lets the user allow Hams again.
    static func clearOldScreenPermission() {
        let key = "clearedOldScreenPermission"
        guard !Demo.isOn, !UserDefaults.standard.bool(forKey: key), let id = Bundle.main.bundleIdentifier else { return }
        UserDefaults.standard.set(true, forKey: key)
        guard !screenGranted else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "ScreenCapture", id]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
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


/// Observed by views that show folder colours, so changing one redraws them.
@Observable
final class FolderColorBump {
    static let shared = FolderColorBump()
    var version = 0
}

/// Applies the current accent colour and redraws when it changes in Settings.
struct HamsTint: ViewModifier {
    @Bindable private var settings = AppSettings.shared
    func body(content: Content) -> some View {
        content.tint(settings.accentStyle.stops[0])
    }
}

extension View {
    func hamsTint() -> some View { modifier(HamsTint()) }
}
