import SwiftUI

/// Shown when no note is selected: quick actions, a setup checklist until everything works, and tips.
struct HomeView: View {
    let sessions: [Session]
    let newNote: (SessionKind) -> Void
    @Bindable private var status = SetupStatus.shared
    @Bindable private var controller = HamsController.shared
    @AppStorage("hideTips") private var hideTips = false

    private var noteCount: Int { sessions.count }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: .now)
        return h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 16) {
                    HamsLogo(size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(greeting).font(.system(size: 28, weight: .bold, design: .rounded))
                        Text(noteCount == 0 ? "Let's take your first note." : "What are we listening to today?")
                            .foregroundStyle(.secondary)
                    }
                }

                if !status.allReady { checklist }

                if !sessions.isEmpty { WeekStats(sessions: sessions) }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Start").font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) {
                        ActionCard(icon: "graduationcap.fill", color: Theme.accent, title: "Class notes",
                                   subtitle: "In-person lecture, using your mic") {
                            controller.settings.captureMic = true
                            controller.settings.captureSystemAudio = false
                            controller.start(mode: .notes, kind: .classroom)
                        }
                        ActionCard(icon: "video.fill", color: Theme.accent, title: "Online call or class",
                                   subtitle: "Zoom, Meet or Teams audio + your mic") {
                            controller.settings.captureMic = true
                            controller.settings.captureSystemAudio = true
                            controller.start(mode: .notes, kind: .call)
                        }
                        ActionCard(icon: "square.and.pencil", color: Theme.accent, title: "Blank note",
                                   subtitle: "Type now, record later · ⌘N") { newNote(.classroom) }
                        ActionCard(icon: "person.wave.2.fill", color: Theme.accent, title: "Interview copilot",
                                   subtitle: "Discreet answers during a live interview") {
                            controller.start(mode: .copilot, kind: .interview)
                        }
                        ActionCard(icon: "figure.mind.and.body", color: Theme.accent, title: "Practice interview",
                                   subtitle: "Rehearse out loud and get a score · ⇧⌘P") {
                            controller.showWindow("practice")
                        }
                    }
                    .disabled(controller.isRecording)
                    if controller.isRecording {
                        Text("A recording is in progress. Stop it to start another.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                if !recent.isEmpty { recentNotes }

                if !hideTips { tips }
            }
            .padding(32)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.desk)
        .onAppear { status.refresh() }
    }

    private var recent: [Session] { Array(sessions.filter { !$0.title.isEmpty || !$0.summary.isEmpty }.prefix(4)) }

    private var recentNotes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Jump back in").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                ForEach(recent) { s in
                    RecentCard(session: s) { controller.selectedSessionID = s.id }
                }
            }
        }
    }

    // MARK: Checklist

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Getting started", systemImage: "checklist").font(.headline)
                Spacer()
                Text("\(status.readyCount) of 4 done").font(.caption).foregroundStyle(.secondary)
                ProgressView(value: Double(status.readyCount), total: 4).frame(width: 80)
            }
            CheckRow(done: status.aiReady, title: "Connect Claude or ChatGPT",
                     detail: aiDetail) {
                Button(status.ai == .checking ? "Checking…" : "Test") { status.testAI() }
                    .disabled(status.ai == .checking)
                SettingsLink { Text("Settings") }
            }
            CheckRow(done: status.mic, title: "Allow the microphone", detail: "To hear you and in-person classes.") {
                Button(status.micDenied ? "Open Settings" : "Allow") { status.requestMic() }
            }
            CheckRow(done: status.screen, title: "Allow call audio (optional)",
                     detail: "To hear the other side of online calls. Listed as Screen & System Audio Recording.") {
                Button("Allow") { Permissions.requestScreen() }
            }
            CheckRow(done: status.speechModel, title: "Download the \(languageName) speech model",
                     detail: status.modelError ?? "One-time download. Transcription then works offline.") {
                if status.downloadingModel { ProgressView().controlSize(.small) }
                else { Button("Download") { status.downloadModel() } }
            }
            HStack {
                Button("Open the welcome guide") { OnboardingWindowController.shared.show() }
                    .buttonStyle(.link)
                Spacer()
                Button("Re-check") { status.refresh(probe: true) }.buttonStyle(.link)
            }
            .font(.caption)
        }
        .padding(16)
        .card(radius: 14)
        
    }

    private var aiDetail: String {
        switch status.ai {
        case .ok(let m): m
        case .failed(let m): m
        case .checking: "Asking the AI to say hello…"
        case .unknown: status.hasCLI ? "Claude Code or Codex is installed. Press Test to check you're signed in."
                                     : "Add an API key, or sign in to Claude Code or Codex with your own account."
        }
    }

    private var languageName: String {
        AppSettings.languages.first { $0.id == controller.settings.language }?.label ?? controller.settings.language
    }

    // MARK: Tips

    private var tips: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tips").font(.headline)
                Spacer()
                Button("Hide") { hideTips = true }.buttonStyle(.link).font(.caption)
            }
            VStack(alignment: .leading, spacing: 10) {
                HomeTip(icon: "text.cursor", text: "Type **just keywords** during class. Hams expands them into full notes when you stop.")
                HomeTip(icon: "star.fill", text: "Press **⌥⇧B** to bookmark something the teacher says is important.")
                HomeTip(icon: "folder.fill", text: "Make a **folder per course**, then select it and press **Course study guide** before exams.")
                HomeTip(icon: "eye.slash.fill", text: "The Copilot overlay is **hidden from screen sharing**. **⌥⇧H** hides it instantly.")
                HomeTip(icon: "headphones", text: "On calls, **wear headphones** so your mic doesn't pick up the other side.")
            }
            .padding(14)
            .card(radius: 12)
        }
    }
}

extension SetupStatus {
    var readyCount: Int { [aiReady, mic, screen, speechModel].filter { $0 }.count }
    /// Call audio is optional, so "ready" means AI + mic + speech model.
    var allReady: Bool { aiReady && mic && speechModel && (screen || UserDefaults.standard.bool(forKey: "skipCallAudio")) }
    var essentialsReady: Bool { aiReady && mic && speechModel }
}

private struct ActionCard: View {
    let icon: String
    let color: Color
    let title: String
    let subtitle: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 36, height: 36)
                    .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.page, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(hover ? Theme.accent.opacity(0.5) : Theme.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(hover ? 0.08 : 0.04), radius: hover ? 8 : 4, y: 2)
                        .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
    }
}

private struct CheckRow<Actions: View>: View {
    let done: Bool
    let title: String
    let detail: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(done ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).strikethrough(done, color: .secondary)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if !done { HStack(spacing: 6) { actions() }.controlSize(.small) }
        }
    }
}

private struct HomeTip: View {
    let icon: String
    let text: LocalizedStringKey
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Theme.gradient).frame(width: 18)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Bottom of the sidebar: a small reminder while setup is incomplete.
struct SetupPill: View {
    @Bindable private var status = SetupStatus.shared
    @Bindable private var controller = HamsController.shared

    var body: some View {
        if !status.essentialsReady && !controller.isRecording {
            Button { controller.selectedSessionID = nil } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").foregroundStyle(Theme.gradient)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Finish setup").font(.caption.weight(.semibold))
                        Text("\(status.readyCount) of 4 done").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                }
                .padding(8)
                .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8).padding(.top, 8)
        }
    }
}


/// "This week" numbers, to make progress visible.
private struct WeekStats: View {
    let sessions: [Session]

    private var week: [Session] {
        let start = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
        return sessions.filter { $0.date >= start }
    }

    var body: some View {
        let w = week
        let hours = w.reduce(0) { $0 + $1.duration } / 3600
        let cards = w.reduce(0) { $0 + $1.flashcards.count }
        let classes = w.filter { $0.kind == .classroom }.count
        HStack(spacing: 12) {
            tile("\(w.count)", "notes this week", "note.text", Theme.accent)
            tile(hours < 1 ? "\(Int(hours * 60))m" : String(format: "%.1fh", hours), "listened", "waveform", Theme.accent)
            tile("\(classes)", classes == 1 ? "class" : "classes", "graduationcap.fill", Theme.accent)
            tile("\(cards)", "flashcards", "rectangle.on.rectangle.angled", Theme.accent)
        }
    }

    private func tile(_ value: String, _ label: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(color.gradient))
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .card(radius: 12)
    }
}

private struct RecentCard: View {
    let session: Session
    let open: () -> Void
    @State private var hover = false

    private var color: Color {
        session.folder.isEmpty ? Theme.color(for: session.kind) : Theme.folderColor(session.folder)
    }

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 12) {
                if AppSettings.shared.colorfulFolders { RoundedRectangle(cornerRadius: 2).fill(color.gradient).frame(width: 4) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title.isEmpty ? "Untitled note" : session.title)
                        .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(session.summary.isEmpty ? session.userNotes : session.summary)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
                    HStack(spacing: 6) {
                        Text(session.date.formatted(.relative(presentation: .named)))
                        if !session.folder.isEmpty {
                            Text(session.folder).foregroundStyle(color)
                        }
                    }
                    .font(.caption2).foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Theme.page, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(hover ? Theme.accent.opacity(0.5) : Theme.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(hover ? 0.08 : 0.04), radius: hover ? 8 : 4, y: 2)
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
