import SwiftUI
import UniformTypeIdentifiers
import PDFKit

struct SettingsView: View {
    var body: some View {
        TabView {
            AISettingsTab().tabItem { Label("AI", systemImage: "brain") }
            ProfileSettingsTab().tabItem { Label("Profile", systemImage: "person.text.rectangle") }
            GeneralSettingsTab().tabItem { Label("General", systemImage: "gearshape") }
            AboutSettingsTab().tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 580, height: 540)
    }
}

struct AISettingsTab: View {
    @Bindable var s = AppSettings.shared
    @State private var anthropicKey = AppSettings.shared.anthropicKey
    @State private var openAIKey = AppSettings.shared.openAIKey
    @State private var testResult = ""
    @State private var testing = false

    var body: some View {
        Form {
            Section("Provider") {
                Picker("Use", selection: $s.provider) {
                    ForEach(ProviderKind.allCases) { Text($0.label).tag($0) }
                }
                Text(help).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(testing ? "Testing…" : "Test connection", action: test).disabled(testing)
                    Text(testResult).font(.caption).lineLimit(3)
                }
            }
            Section("Command-line apps") {
                TextField("Claude CLI path", text: $s.claudePath, prompt: Text(CLILocator.find("claude", override: "") ?? "not found — install Claude Code"))
                TextField("Claude model for notes (optional)", text: $s.claudeCLIModel, prompt: Text("default · e.g. opus, sonnet"))
                TextField("Claude model for live Copilot", text: $s.copilotCLIModel, prompt: Text("haiku (fastest)"))
                TextField("Codex CLI path", text: $s.codexPath, prompt: Text(CLILocator.find("codex", override: "") ?? "not found — install Codex CLI"))
            }
            Section("API keys (fallback)") {
                Toggle("Use an API key if the CLI fails", isOn: $s.useAPIFallback)
                SecureField("Anthropic API key", text: $anthropicKey)
                    .onChange(of: anthropicKey) { s.anthropicKey = anthropicKey }
                TextField("Anthropic model", text: $s.anthropicModel)
                TextField("Anthropic Copilot model", text: $s.copilotAPIModel)
                SecureField("OpenAI API key", text: $openAIKey)
                    .onChange(of: openAIKey) { s.openAIKey = openAIKey }
                TextField("OpenAI model", text: $s.openAIModel)
                Text("Keys are stored in your macOS Keychain.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var help: String {
        switch s.provider {
        case .claudeCLI: "Runs Claude Code on your Mac with your own account, under Anthropic's terms for it. Sign in once in Terminal: run `claude`, then /login."
        case .codexCLI: "Runs the Codex CLI on your Mac with your own account, under OpenAI's terms for it. Sign in once in Terminal: `codex login`."
        case .anthropicAPI: "Pay-as-you-go with your own Anthropic API key."
        case .openAIAPI: "Pay-as-you-go with your own OpenAI API key."
        }
    }

    private func test() {
        testing = true; testResult = ""
        Task {
            let start = Date()
            do {
                let reply = try await AIClient.shared.complete(system: "Reply with one short sentence.", prompt: "Say hello from Hams.", effort: .low)
                testResult = "✓ \(String(format: "%.1fs", Date().timeIntervalSince(start))): \(reply.prefix(80))"
                SetupStatus.shared.ai = .ok("Connected")
                UserDefaults.standard.set(true, forKey: "aiVerified")
            } catch {
                testResult = "✗ \(error.localizedDescription)"
            }
            testing = false
        }
    }
}

struct ProfileSettingsTab: View {
    @Bindable var s = AppSettings.shared

    var body: some View {
        Form {
            Section {
                Text("Copilot uses this to tailor answers. It stays on your Mac and is only sent to the AI with your questions.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                TextEditor(text: $s.resumeText).frame(minHeight: 90).font(.callout)
            } header: {
                HStack {
                    Text("Resume / CV")
                    Spacer()
                    Button("Import PDF or text…") { importFile(into: \.resumeText) }.controlSize(.small)
                }
            }
            Section("Job description") {
                TextEditor(text: $s.jobDescription).frame(minHeight: 70).font(.callout)
            }
            Section("Other notes (talking points, class materials…)") {
                TextEditor(text: $s.extraContext).frame(minHeight: 70).font(.callout)
            }
        }
        .formStyle(.grouped)
    }

    private func importFile(into keyPath: ReferenceWritableKeyPath<AppSettings, String>) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .plainText, .text]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if url.pathExtension.lowercased() == "pdf" {
            s[keyPath: keyPath] = PDFDocument(url: url)?.string ?? ""
        } else {
            s[keyPath: keyPath] = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        }
    }
}

struct GeneralSettingsTab: View {
    @Bindable var s = AppSettings.shared

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $s.appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Accent colour") {
                    HStack(spacing: 10) {
                        ForEach(AccentStyle.allCases) { style in
                            Button { withAnimation { s.accentStyle = style } } label: {
                                Circle()
                                    .fill(LinearGradient(colors: style.stops, startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 22, height: 22)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: s.accentStyle == style ? 2 : 0))
                                    .shadow(color: style.stops[0].opacity(s.accentStyle == style ? 0.6 : 0), radius: 5)
                            }
                            .buttonStyle(.plain)
                            .help(style.label)
                        }
                    }
                }
                Toggle("Colourful folders and note types", isOn: $s.colorfulFolders)
                Text("Right-click a folder in the sidebar to pick its colour.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Listening") {
                Picker("Language", selection: $s.language) {
                    ForEach(AppSettings.languages, id: \.id) { Text($0.label).tag($0.id) }
                }
                Toggle("Capture call audio (Zoom, Meet, Teams…)", isOn: $s.captureSystemAudio)
                Toggle("Capture microphone", isOn: $s.captureMic)
                Toggle("Ask to start when a call begins", isOn: $s.detectCalls)
                Toggle("Show Hams in the Dock", isOn: $s.showInDock)
                Toggle("Notify me when notes are ready", isOn: $s.notifyWhenReady)
                Text("Tip: use headphones on calls so your mic doesn't also pick up the other side.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Copilot overlay") {
                Toggle("Answer automatically when a question is detected", isOn: $s.autoAnswer)
                Toggle("Hide overlay from screen sharing", isOn: $s.hideFromScreenShare)
                    .onChange(of: s.hideFromScreenShare) { HamsController.shared.overlay.applySettings() }
                Slider(value: $s.overlayOpacity, in: 0.35...1) { Text("Opacity") }
                    .onChange(of: s.overlayOpacity) { HamsController.shared.overlay.applySettings() }
                LabeledContent("Answer now", value: "⌥⇧Space")
                LabeledContent("Show / hide overlay", value: "⌥⇧H")
            }
        }
        .formStyle(.grouped)
    }
}


struct AboutSettingsTab: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        VStack(spacing: 14) {
            HamsLogo(size: 96)
            HStack(spacing: 8) {
                Text("Hams").font(.system(size: 26, weight: .bold, design: .rounded))
                Text("همس").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.gradient)
            }
            Text("Version \(updater.version)").foregroundStyle(.secondary)
            Text("Notes for classes and calls, and a quiet interview copilot.\n\"Hams\" means whisper in Arabic.")
                .multilineTextAlignment(.center).font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Check for Updates…") { updater.checkForUpdates() }
                Button("Welcome Guide") { OnboardingWindowController.shared.show() }
            }
            Toggle("Check for updates automatically", isOn: $updater.automaticallyChecks)
                .toggleStyle(.checkbox)
            Spacer()
            HStack(spacing: 14) {
                Link("GitHub", destination: URL(string: "https://github.com/nadermasri/hams")!)
                Link("Report a problem", destination: URL(string: "https://github.com/nadermasri/hams/issues/new")!)
            }
            .font(.caption)
            Text("Made by Nader Al Masri · GPL-3.0").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}
