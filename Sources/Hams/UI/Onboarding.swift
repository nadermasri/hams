import SwiftUI

/// The welcome guide shown the first time Hams opens (and from Help › Welcome Guide).
@MainActor
final class OnboardingWindowController {
    static let shared = OnboardingWindowController()
    private var window: NSWindow?
    static let doneKey = "onboardingDone"

    var isDone: Bool { UserDefaults.standard.bool(forKey: Self.doneKey) }

    func showIfNeeded() { if !isDone { show() } }

    func show() {
        if window == nil {
            let view = OnboardingView { [weak self] in self?.finish() }
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        window?.close()
        HamsController.shared.showMainWindow()
    }
}

/// Live status of everything Hams needs, shared by the welcome guide and the Getting Started card.
@MainActor
@Observable
final class SetupStatus {
    static let shared = SetupStatus()

    enum AIState: Equatable { case unknown, checking, ok(String), failed(String) }

    var claudePath: String?
    var codexPath: String?
    var ai: AIState = .unknown
    var mic = false
    var micDenied = false
    var screen = false
    private var probing = false
    @ObservationIgnored private var findingCLIs = false
    var speechModel = false
    var downloadingModel = false
    var modelError: String?

    var aiReady: Bool { if case .ok = ai { true } else { false } }
    var hasCLI: Bool { claudePath != nil || codexPath != nil }

    /// `probe` also tests call audio for real, which can make macOS ask for permission,
    /// so only pass it when the user asked for a check.
    func refresh(probe: Bool = false) {
        let s = AppSettings.shared
        let claude = s.claudePath, codex = s.codexPath
        if !findingCLIs { findingCLIs = true; Task {
            // Off the main thread: looking for a missing CLI starts a shell and waits for it.
            let found = await Task.detached {
                (claude: CLILocator.find("claude", override: claude), codex: CLILocator.find("codex", override: codex))
            }.value
            if claudePath != found.claude { claudePath = found.claude }
            if codexPath != found.codex { codexPath = found.codex }
            findingCLIs = false
        } }
        mic = Permissions.micGranted
        micDenied = Permissions.micDenied
        if !screen { screen = Permissions.screenGranted }
        if probe && !screen && !probing {
            probing = true
            Task { screen = await Permissions.probeScreen(); probing = false }
        }
        Task { speechModel = await Permissions.speechModelInstalled(AppSettings.shared.language) }
        if ai == .unknown && UserDefaults.standard.bool(forKey: "aiVerified") { ai = .ok("Connected") }
    }

    /// Settings › AI › Test connection.
    private(set) var testing = false
    private(set) var testResult = ""

    func testFromSettings() {
        guard !testing else { return }
        testing = true; testResult = ""
        Task {
            let start = Date()
            do {
                let reply = try await AIClient.shared.complete(system: "Reply with one short sentence.", prompt: "Say hello from Hams.", effort: .low)
                testResult = "✓ \(String(format: "%.1fs", Date().timeIntervalSince(start))): \(reply.prefix(80))"
                ai = .ok("Connected")
                UserDefaults.standard.set(true, forKey: "aiVerified")
            } catch {
                testResult = "✗ \(error.localizedDescription)"
            }
            testing = false
        }
    }

    func testAI() {
        ai = .checking
        Task {
            let start = Date()
            do {
                _ = try await AIClient.shared.complete(system: "Reply with the single word: ready", prompt: "Are you there?", effort: .low, fast: true)
                ai = .ok(String(format: "Connected · answered in %.1fs", Date().timeIntervalSince(start)))
                UserDefaults.standard.set(true, forKey: "aiVerified")
            } catch {
                ai = .failed(error.localizedDescription)
                UserDefaults.standard.set(false, forKey: "aiVerified")
            }
        }
    }

    func requestMic() {
        Task {
            _ = await Permissions.requestMic()
            refresh()
            if micDenied { Permissions.open("Privacy_Microphone") }
        }
    }

    func downloadModel() {
        downloadingModel = true
        modelError = nil
        Task {
            do { try await Permissions.downloadSpeechModel(AppSettings.shared.language); speechModel = true }
            catch { modelError = error.localizedDescription }
            downloadingModel = false
        }
    }
}

struct OnboardingView: View {
    let onFinish: () -> Void
    @Bindable private var status = SetupStatus.shared
    @Bindable private var settings = AppSettings.shared
    @State private var step = 0
    @State private var forward = true
    @State private var launchAtLogin = LoginItem.isOn
    @State private var loginError = ""
    private let steps = 5
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch step {
                case 0: welcome.transition(slide)
                case 1: connectAI.transition(slide)
                case 2: permissions.transition(slide)
                case 3: language.transition(slide)
                default: howTo.transition(slide)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<steps, id: \.self) { i in
                        Capsule()
                            .fill(i == step ? Theme.accent : .white.opacity(0.2))
                            .frame(width: i == step ? 18 : 6, height: 6)
                    }
                }
                Spacer()
                if step > 0 {
                    Button("Back") { go(step - 1) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.trailing, 12)
                }
                Button {
                    step < steps - 1 ? go(step + 1) : onFinish()
                } label: {
                    Text(step < steps - 1 ? (step == 0 ? "Get started" : "Continue") : "Start my first note")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Theme.gradient))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
            .padding(24)
        }
        .frame(width: 600, height: 520)
        .background(Theme.background)
        .environment(\.colorScheme, .dark)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: step)
        .onAppear { status.refresh() }
        .onReceive(timer) { _ in if step == 1 || step == 2 { status.refresh() } }
    }

    private var slide: AnyTransition {
        .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                    removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    private func go(_ s: Int) { forward = s > step; step = s }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: 16) {
            HamsLogo(size: 120).shadow(color: Theme.accent.opacity(0.4), radius: 30)
            HStack(spacing: 10) {
                Text("Welcome to Hams").font(.system(size: 30, weight: .bold, design: .rounded))
                Text("همس").font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.gradient)
            }
            Text("Your quiet note-taker. Hams listens to classes and calls, turns your rough notes into full notes, makes flashcards, and whispers answers during interviews.")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            Text("Setup takes about a minute.")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.4))
        }
        .padding(.horizontal, 40)
    }

    private var connectAI: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Connect your AI", "Hams works with Claude or ChatGPT using your own account: an API key, or Claude Code / Codex signed in on this Mac.")

            SetupRow(icon: "sparkle", title: "Claude Code",
                     detail: status.claudePath == nil ? "Not installed. Install it, then sign in once." : "Installed. Signed in with your Claude Pro or Max plan?",
                     state: status.claudePath == nil ? .todo : (status.aiReady && settings.provider == .claudeCLI ? .done : .info)) {
                if status.claudePath == nil {
                    CopyCommand(command: "curl -fsSL https://claude.ai/install.sh | bash")
                } else {
                    CopyCommand(command: "claude", hint: "then type /login")
                }
            }
            SetupRow(icon: "bubble.left.and.bubble.right", title: "ChatGPT (Codex), optional",
                     detail: status.codexPath == nil ? "Prefer ChatGPT Plus? Install Codex and run codex login." : "Installed.",
                     state: status.codexPath == nil ? .optional : .info) { EmptyView() }

            Picker("Use", selection: $settings.provider) {
                ForEach(ProviderKind.allCases) { Text($0.label).tag($0) }
            }
            .frame(maxWidth: 420)

            HStack(spacing: 10) {
                Button { status.testAI() } label: {
                    Label(status.ai == .checking ? "Checking…" : "Test connection", systemImage: "bolt.fill")
                }
                .disabled(status.ai == .checking)
                switch status.ai {
                case .ok(let msg): Label(msg, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed(let msg): Text(msg).foregroundStyle(.orange).lineLimit(3)
                default: EmptyView()
                }
            }
            .font(.system(size: 12))
        }
        .padding(.horizontal, 40)
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Let Hams listen", "macOS asks you once. Hams processes audio on your Mac, and only text goes to the AI.")

            SetupRow(icon: "mic.fill", title: "Microphone",
                     detail: "Your voice, and classes in the room.",
                     state: status.mic ? .done : .todo) {
                if !status.mic {
                    Button(status.micDenied ? "Open Settings" : "Allow") { status.requestMic() }
                }
            }
            SetupRow(icon: "speaker.wave.2.fill", title: "Screen & System Audio Recording",
                     detail: "Hears the other side of Zoom, Meet and Teams calls. Hams never records your screen.",
                     state: status.screen ? .done : .optional) {
                if !status.screen { Button("Allow") { Permissions.requestScreen() } }
            }
            if !status.screen {
                Text("After turning Hams on, quit and reopen it. macOS may offer to do that for you.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45)).padding(.leading, 50)
            }
            HStack(spacing: 14) {
                RowIcon(icon: "power")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open at login").font(.system(size: 13, weight: .semibold))
                    Text(loginError.isEmpty ? "So Hams can offer to take notes when a call starts." : loginError)
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                Toggle("", isOn: $launchAtLogin)
                    .toggleStyle(.switch).labelsHidden()
                    .onChange(of: launchAtLogin) { _, on in
                        guard on != LoginItem.isOn else { return }
                        do { try LoginItem.set(on); loginError = "" } catch { loginError = error.localizedDescription }
                        launchAtLogin = LoginItem.isOn
                        if on && !launchAtLogin && loginError.isEmpty {
                            loginError = "Turn on Hams in System Settings › General › Login Items."
                        }
                    }
            }
        }
        .padding(.horizontal, 40)
    }

    private var language: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Your language", "Transcription runs on your Mac. Pick the language you usually speak in class or on calls; you can switch any time from the menu bar.")
            Picker("Language", selection: $settings.language) {
                ForEach(AppSettings.languages, id: \.id) { Text($0.label).tag($0.id) }
            }
            .pickerStyle(.radioGroup)
            .onChange(of: settings.language) { status.refresh() }

            SetupRow(icon: "arrow.down.circle.fill", title: "Speech model",
                     detail: status.speechModel ? "Downloaded. Works offline."
                        : (status.modelError ?? "A one-time download from Apple (a few hundred MB)."),
                     state: status.speechModel ? .done : .todo) {
                if status.downloadingModel { ProgressView().controlSize(.small) }
                else if !status.speechModel { Button("Download") { status.downloadModel() } }
            }
            Text("For Copilot, add your resume and the job description in Settings › Profile later.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 40)
    }

    private var howTo: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("How Hams works", nil)
            Tip(icon: "square.and.pencil", text: "**⌘N** a new note, pick a folder for the course, then press **Record**.")
            Tip(icon: "text.cursor", text: "Type a few **rough notes** while it listens. Keywords are enough.")
            Tip(icon: "star.fill", text: "Something important? Press **★** or **⌥⇧B** to bookmark the moment.")
            Tip(icon: "sparkles", text: "Press **Stop**. Hams writes the full notes, a summary and flashcards.")
            Tip(icon: "graduationcap.fill", text: "**Quiz me** on flashcards, or make a **study guide** for a whole course.")
            Tip(icon: "person.wave.2.fill", text: "Interviews: **Copilot** shows answers in a small overlay hidden from screen sharing (**⌥⇧Space** answer, **⌥⇧H** hide). Rehearse with **Practice** (⇧⌘P).")
        }
        .padding(.horizontal, 40)
    }

    private func title(_ t: String, _ subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t).font(.system(size: 24, weight: .bold, design: .rounded))
            if let subtitle {
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, 4)
    }
}

// MARK: - Pieces

struct RowIcon: View {
    let icon: String
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.accent)
            .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.08)))
    }
}

enum SetupState { case done, todo, optional, info }

struct SetupRow<Accessory: View>: View {
    let icon: String
    let title: String
    let detail: String
    let state: SetupState
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 14) {
            RowIcon(icon: icon)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    if state == .done { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    if state == .optional { Text("optional").font(.system(size: 10)).foregroundStyle(.white.opacity(0.4)) }
                }
                Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            accessory()
        }
    }
}

struct CopyCommand: View {
    let command: String
    var hint: String? = nil
    @State private var copied = false
    var body: some View {
        HStack(spacing: 6) {
            Text(command).font(.system(size: 11, design: .monospaced)).lineLimit(1)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.08)))
            Button(copied ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                copied = true
            }
            .controlSize(.small)
            if let hint { Text(hint).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)) }
        }
    }
}

struct Tip: View {
    let icon: String
    let text: LocalizedStringKey
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.gradient).frame(width: 22)
            Text(text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
