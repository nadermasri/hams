import SwiftUI
import UniformTypeIdentifiers
import PDFKit

struct SettingsView: View {
    var body: some View {
        TabView {
            AISettingsTab().tabItem { Label("AI", systemImage: "brain") }
            ProfileSettingsTab().tabItem { Label("Profile", systemImage: "person.text.rectangle") }
            GeneralSettingsTab().tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 560, height: 480)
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
            Section("Subscription CLIs") {
                TextField("Claude CLI path", text: $s.claudePath, prompt: Text(CLILocator.find("claude", override: "") ?? "not found — install Claude Code"))
                TextField("Claude model (optional)", text: $s.claudeCLIModel, prompt: Text("default · e.g. sonnet, haiku"))
                TextField("Codex CLI path", text: $s.codexPath, prompt: Text(CLILocator.find("codex", override: "") ?? "not found — install Codex CLI"))
            }
            Section("API keys (fallback)") {
                Toggle("Use an API key if the CLI fails", isOn: $s.useAPIFallback)
                SecureField("Anthropic API key", text: $anthropicKey)
                    .onChange(of: anthropicKey) { s.anthropicKey = anthropicKey }
                TextField("Anthropic model", text: $s.anthropicModel)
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
        case .claudeCLI: "Uses your Claude Pro/Max subscription via Claude Code. Sign in once in Terminal: run `claude`, then /login."
        case .codexCLI: "Uses your ChatGPT Plus/Pro subscription via the Codex CLI. Sign in once in Terminal: `codex login`."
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
            Section("Listening") {
                Picker("Language", selection: $s.language) {
                    ForEach(AppSettings.languages, id: \.id) { Text($0.label).tag($0.id) }
                }
                Toggle("Capture call audio (Zoom, Meet, Teams…)", isOn: $s.captureSystemAudio)
                Toggle("Capture microphone", isOn: $s.captureMic)
                Toggle("Ask to start when a call begins", isOn: $s.detectCalls)
                Toggle("Show Hams in the Dock", isOn: $s.showInDock)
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
