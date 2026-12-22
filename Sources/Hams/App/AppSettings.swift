import Foundation
import AppKit
import Observation
import Security

enum ProviderKind: String, CaseIterable, Identifiable, Codable {
    case claudeCLI, codexCLI, anthropicAPI, openAIAPI
    var id: String { rawValue }
    var label: String {
        switch self {
        case .claudeCLI: "Claude (Claude Code CLI)"
        case .codexCLI: "ChatGPT (Codex CLI)"
        case .anthropicAPI: "Anthropic API key"
        case .openAIAPI: "OpenAI API key"
        }
    }
}

/// User preferences, persisted in UserDefaults (secrets go to the Keychain).
@Observable
final class AppSettings {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    var provider: ProviderKind { didSet { d.set(provider.rawValue, forKey: "provider") } }
    var useAPIFallback: Bool { didSet { d.set(useAPIFallback, forKey: "useAPIFallback") } }
    var claudePath: String { didSet { d.set(claudePath, forKey: "claudePath") } }
    var codexPath: String { didSet { d.set(codexPath, forKey: "codexPath") } }
    /// Optional model override for the Claude CLI (e.g. "sonnet", "haiku"). Empty = CLI default.
    var claudeCLIModel: String { didSet { d.set(claudeCLIModel, forKey: "claudeCLIModel") } }
    var anthropicModel: String { didSet { d.set(anthropicModel, forKey: "anthropicModel") } }
    /// Faster models used for live Copilot answers and practice questions.
    var copilotCLIModel: String { didSet { d.set(copilotCLIModel, forKey: "copilotCLIModel") } }
    var copilotAPIModel: String { didSet { d.set(copilotAPIModel, forKey: "copilotAPIModel") } }
    var openAIModel: String { didSet { d.set(openAIModel, forKey: "openAIModel") } }

    var language: String { didSet { d.set(language, forKey: "language") } }
    var captureSystemAudio: Bool { didSet { d.set(captureSystemAudio, forKey: "captureSystemAudio") } }
    var captureMic: Bool { didSet { d.set(captureMic, forKey: "captureMic") } }
    var detectCalls: Bool { didSet { d.set(detectCalls, forKey: "detectCalls") } }
    /// Stop a forgotten recording after this many minutes with hardly any talking. 0 = never.
    var autoStopMinutes: Int { didSet { d.set(autoStopMinutes, forKey: "autoStopMinutes") } }
    var showInDock: Bool {
        didSet {
            d.set(showInDock, forKey: "showInDock")
            NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
        }
    }

    var appearance: AppearanceMode {
        didSet { d.set(appearance.rawValue, forKey: "appearance"); appearance.apply() }
    }
    var accentStyle: AccentStyle { didSet { d.set(accentStyle.rawValue, forKey: "theme") } }
    var colorfulFolders: Bool { didSet { d.set(colorfulFolders, forKey: "colorfulLabels") } }
    var notifyWhenReady: Bool { didSet { d.set(notifyWhenReady, forKey: "notifyWhenReady") } }

    var overlayOpacity: Double { didSet { d.set(overlayOpacity, forKey: "overlayOpacity") } }
    var hideFromScreenShare: Bool { didSet { d.set(hideFromScreenShare, forKey: "hideFromScreenShare") } }
    var autoAnswer: Bool { didSet { d.set(autoAnswer, forKey: "autoAnswer") } }

    var resumeText: String { didSet { d.set(resumeText, forKey: "resumeText") } }
    var jobDescription: String { didSet { d.set(jobDescription, forKey: "jobDescription") } }
    var extraContext: String { didSet { d.set(extraContext, forKey: "extraContext") } }

    var anthropicKey: String {
        get { Keychain.get("anthropicKey") ?? "" }
        set { Keychain.set(newValue, for: "anthropicKey") }
    }
    var openAIKey: String {
        get { Keychain.get("openAIKey") ?? "" }
        set { Keychain.set(newValue, for: "openAIKey") }
    }

    private init() {
        provider = ProviderKind(rawValue: d.string(forKey: "provider") ?? "") ?? .claudeCLI
        useAPIFallback = d.object(forKey: "useAPIFallback") as? Bool ?? true
        claudePath = d.string(forKey: "claudePath") ?? ""
        codexPath = d.string(forKey: "codexPath") ?? ""
        claudeCLIModel = d.string(forKey: "claudeCLIModel") ?? ""
        anthropicModel = d.string(forKey: "anthropicModel") ?? "claude-opus-5-5"
        copilotCLIModel = d.string(forKey: "copilotCLIModel") ?? "haiku"
        copilotAPIModel = d.string(forKey: "copilotAPIModel") ?? "claude-haiku-5-5"
        openAIModel = d.string(forKey: "openAIModel") ?? "gpt-5"
        language = d.string(forKey: "language") ?? "en-US"
        captureSystemAudio = d.object(forKey: "captureSystemAudio") as? Bool ?? true
        captureMic = d.object(forKey: "captureMic") as? Bool ?? true
        detectCalls = d.object(forKey: "detectCalls") as? Bool ?? true
        autoStopMinutes = d.object(forKey: "autoStopMinutes") as? Int ?? 15
        showInDock = d.object(forKey: "showInDock") as? Bool ?? true
        appearance = AppearanceMode(rawValue: d.string(forKey: "appearance") ?? "") ?? .light
        accentStyle = AccentStyle(rawValue: d.string(forKey: "theme") ?? "") ?? .hams
        colorfulFolders = d.object(forKey: "colorfulLabels") as? Bool ?? false
        notifyWhenReady = d.object(forKey: "notifyWhenReady") as? Bool ?? true
        overlayOpacity = d.object(forKey: "overlayOpacity") as? Double ?? 0.9
        hideFromScreenShare = d.object(forKey: "hideFromScreenShare") as? Bool ?? true
        autoAnswer = d.object(forKey: "autoAnswer") as? Bool ?? true
        resumeText = d.string(forKey: "resumeText") ?? ""
        jobDescription = d.string(forKey: "jobDescription") ?? ""
        extraContext = d.string(forKey: "extraContext") ?? ""
    }

    static let languages: [(id: String, label: String)] = [
        ("en-US", "English (US)"), ("en-GB", "English (UK)"),
        ("fr-FR", "Français (France)"), ("fr-CA", "Français (Canada)")
    ]
}

enum Keychain {
    private static let service = "app.hams.mac"

    static func get(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, for account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}


enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { switch self { case .system: "Match macOS"; case .light: "Light"; case .dark: "Dark" } }
    func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
