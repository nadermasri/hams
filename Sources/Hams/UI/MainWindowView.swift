import SwiftUI
import SwiftData
import UniformTypeIdentifiers

enum LibraryItem: Hashable {
    case all, ask, kind(SessionKind), folder(String)
}

struct MainWindowView: View {
    @Query(sort: \Session.date, order: .reverse) private var sessions: [Session]
    @Bindable private var controller = HamsController.shared
    @Environment(\.openWindow) private var openWindow
    @State private var library: LibraryItem? = .all
    @State private var search = ""
    @State private var newFolderName = ""
    @State private var showNewFolder = false
    @AppStorage("extraFolders") private var extraFoldersRaw = ""

    private var folders: [String] {
        let fromNotes = Set(sessions.map(\.folder).filter { !$0.isEmpty })
        let extra = Set(extraFoldersRaw.split(separator: "\n").map(String.init))
        return fromNotes.union(extra).sorted()
    }

    private var visible: [Session] {
        sessions.filter { s in
            let inLibrary: Bool = switch library {
            case .kind(let k): s.kind == k
            case .folder(let f): s.folder == f
            default: true
            }
            guard inLibrary else { return false }
            guard !search.isEmpty else { return true }
            return [s.title, s.userNotes, s.enhancedNotes, s.transcriptText]
                .contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } content: {
            if library == .ask {
                AskNotesView(sessions: sessions)
            } else {
                notesList
            }
        } detail: {
            if let id = controller.selectedSessionID, let s = sessions.first(where: { $0.id == id }) {
                NoteView(session: s, folders: folders).id(s.id)
            } else {
                HomeView(noteCount: sessions.count, newNote: { kind in
                    if library == .ask { library = .all }
                    controller.newNote(kind: kind, folder: { if case .folder(let f) = library { f } else { "" } }())
                })
            }
        }
        .onAppear { controller.openWindowAction = openWindow }
        .alert("New folder", isPresented: $showNewFolder) {
            TextField("e.g. BIO 201", text: $newFolderName)
            Button("Create") {
                let name = newFolderName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty {
                    extraFoldersRaw = (extraFoldersRaw.isEmpty ? "" : extraFoldersRaw + "\n") + name
                    library = .folder(name)
                }
                newFolderName = ""
            }
            Button("Cancel", role: .cancel) { newFolderName = "" }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $library) {
            Section {
                Label("All notes", systemImage: "tray.full").tag(LibraryItem.all)
                Label("Ask all notes", systemImage: "bubble.left.and.text.bubble.right").tag(LibraryItem.ask)
            }
            Section("Type") {
                Label("Classes", systemImage: "graduationcap").tag(LibraryItem.kind(.classroom))
                Label("Calls", systemImage: "phone").tag(LibraryItem.kind(.call))
                Label("Interviews", systemImage: "briefcase").tag(LibraryItem.kind(.interview))
            }
            Section {
                ForEach(folders, id: \.self) { f in
                    Label(f, systemImage: "folder").tag(LibraryItem.folder(f))
                }
            } header: {
                HStack {
                    Text("Folders")
                    Spacer()
                    Button { showNewFolder = true } label: { Image(systemName: "plus") }
                        .buttonStyle(.borderless)
                        .help("New folder (e.g. a course)")
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                SetupPill()
                recordingPill
            }
        }
    }

    @ViewBuilder private var recordingPill: some View {
            if controller.isRecording, let live = controller.liveSession {
                Button { controller.selectedSessionID = live.id } label: {
                    HStack {
                        Circle().fill(.red).frame(width: 8, height: 8)
                        Text(live.title.isEmpty ? "Recording…" : live.title).lineLimit(1)
                        Spacer()
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            Text(Session.timestamp(controller.elapsed)).monospacedDigit()
                        }
                    }
                    .font(.caption)
                    .padding(8)
                    .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .padding(8)
            }
    }

    // MARK: Notes list

    private var grouped: [(String, [Session])] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: visible) { s -> Date in cal.startOfDay(for: s.date) }
        return groups.keys.sorted(by: >).map { day in
            let label = cal.isDateInToday(day) ? "Today"
                : cal.isDateInYesterday(day) ? "Yesterday"
                : day.formatted(.dateTime.weekday(.wide).month().day())
            return (label, groups[day]!.sorted { $0.date > $1.date })
        }
    }

    private var notesList: some View {
        List(selection: $controller.selectedSessionID) {
            ForEach(grouped, id: \.0) { day, items in
                Section(day) {
                    ForEach(items) { s in
                        NoteRow(session: s, live: controller.isLive(s), enhancing: controller.enhancing.contains(s.id))
                            .tag(s.id)
                            .contextMenu {
                                Menu("Move to folder") {
                                    Button("None") { s.folder = "" }
                                    ForEach(folders, id: \.self) { f in Button(f) { s.folder = f } }
                                }
                                Button("Delete", role: .destructive) { controller.delete(s) }
                            }
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "Search notes")
        .navigationSplitViewColumnWidth(min: 240, ideal: 290)
        .overlay {
            if visible.isEmpty {
                if !search.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else if case .folder(let f) = library {
                    ContentUnavailableView("\(f) is empty", systemImage: "folder",
                                           description: Text("Press ⌘N to add a note for this course. Once it has a few classes, make a study guide from the toolbar."))
                } else {
                    ContentUnavailableView("No notes yet", systemImage: "note.text",
                                           description: Text("Press ⌘N for a new note, then Record."))
                }
            }
        }
        .toolbar {
            if case .folder(let f) = library {
                ToolbarItem {
                    Button { controller.studyGuide(folder: f, from: sessions) } label: {
                        Label("Course study guide", systemImage: "book")
                    }
                    .help("Combine every note in \(f) into one study guide with flashcards")
                    .disabled(!sessions.contains { $0.folder == f })
                }
            }
            ToolbarItem {
                Button { controller.selectedSessionID = nil } label: { Label("Home", systemImage: "house") }
                    .help("Home: quick start, setup and tips (⇧⌘H)")
            }
            ToolbarItem {
                Button { newNote() } label: { Label("New note", systemImage: "square.and.pencil") }
                    .help("New note (⌘N)")
            }
        }
    }

    private func newNote() {
        var kind: SessionKind = .classroom
        var folder = ""
        switch library {
        case .kind(let k): kind = k
        case .folder(let f): folder = f
        default: break
        }
        if library == .ask { library = .all }
        controller.newNote(kind: kind, folder: folder)
    }
}

struct NoteRow: View {
    let session: Session
    let live: Bool
    let enhancing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                if live { Circle().fill(.red).frame(width: 7, height: 7) }
                Text(session.title.isEmpty ? "Untitled note" : session.title)
                    .font(.headline).lineLimit(1)
            }
            Text(preview).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            HStack(spacing: 6) {
                Image(systemName: session.template.icon)
                Text(session.date.formatted(date: .omitted, time: .shortened))
                if session.duration > 0 { Text(Session.timestamp(session.duration)) }
                if !session.folder.isEmpty { Label(session.folder, systemImage: "folder").labelStyle(.titleAndIcon) }
                if enhancing { ProgressView().controlSize(.mini) }
            }
            .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 3)
    }

    private var preview: String {
        let source = !session.summary.isEmpty ? session.summary
            : !session.userNotes.isEmpty ? session.userNotes
            : session.segments.prefix(3).map(\.text).joined(separator: " ")
        return source.replacingOccurrences(of: "\n", with: " ")
    }
}

// MARK: - Note editor

enum NoteTab: String, CaseIterable {
    case myNotes = "My notes", enhanced = "Enhanced", transcript = "Transcript", flashcards = "Flashcards", copilot = "Copilot"
}

struct NoteView: View {
    @Bindable var session: Session
    let folders: [String]
    @Bindable private var controller = HamsController.shared
    @State private var tab: NoteTab = .myNotes
    @State private var editingEnhanced = false
    @State private var revealed: Set<UUID> = []
    @State private var quizzing = false

    private var live: Bool { controller.isLive(session) }
    private var enhancing: Bool { controller.enhancing.contains(session.id) }

    private var tabs: [NoteTab] {
        var t: [NoteTab] = [.myNotes, .enhanced, .transcript]
        if !session.flashcards.isEmpty { t.append(.flashcards) }
        if !session.exchanges.isEmpty { t.append(.copilot) }
        return t
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Group {
                switch tab {
                case .myNotes: myNotes
                case .enhanced: enhanced
                case .transcript: transcript
                case .flashcards: flashcards
                case .copilot: copilot
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            NoteChatBar(session: session)
        }
        .onAppear {
            tab = (!session.enhancedNotes.isEmpty && !live) ? .enhanced : .myNotes
        }
        .onChange(of: session.enhancedNotes.isEmpty) { _, empty in
            if !empty && tab == .myNotes && !live { tab = .enhanced }
        }
        .toolbar { toolbar }
        .sheet(isPresented: $quizzing) {
            QuizView(title: session.title, allCards: session.flashcards)
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Untitled note", text: $session.title, axis: .vertical)
                .font(.system(size: 26, weight: .bold))
                .textFieldStyle(.plain)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(session.date.formatted(.dateTime.weekday(.abbreviated).month().day().hour().minute()))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    HStack(spacing: 6) {
                        Menu {
                            ForEach(SessionKind.allCases) { k in
                                Button(k.label) { session.kind = k; session.template = NoteTemplate.defaultFor(k) }
                            }
                        } label: { chip(session.kind.label, "tag") }
                        Menu {
                            ForEach(NoteTemplate.allCases) { t in
                                Button { session.template = t } label: { Label(t.label, systemImage: t.icon) }
                            }
                        } label: { chip(session.template.label, session.template.icon) }
                        Menu {
                            Button("None") { session.folder = "" }
                            ForEach(folders, id: \.self) { f in Button(f) { session.folder = f } }
                        } label: { chip(session.folder.isEmpty ? "No folder" : session.folder, "folder") }
                    }
                    .menuStyle(.button)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize()
                }
                Spacer(minLength: 8)
                recorder
            }
            if let err = (live ? controller.errorMessage : nil) ?? (session.processingError.isEmpty ? nil : session.processingError) {
                Label(err, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
            Picker("", selection: $tab) {
                ForEach(tabs, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 460)
        }
        .padding([.horizontal, .top], 20)
        .padding(.bottom, 12)
    }

    private func chip(_ text: String, _ icon: String) -> some View {
        Label(text, systemImage: icon).lineLimit(1)
    }

    @ViewBuilder private var recorder: some View {
        if live {
            HStack(spacing: 8) {
                Circle().fill(.red).frame(width: 8, height: 8)
                    .symbolEffect(.pulse)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(controller.isStarting ? "Starting…" : Session.timestamp(controller.elapsed)).monospacedDigit()
                }
                LevelMeter(level: max(controller.micLevel, controller.systemLevel))
                    .help("Input level. If this stays flat, Hams isn't hearing anything.")
                Button { controller.bookmark(); tab = .myNotes } label: { Image(systemName: "star") }
                    .help("Bookmark this moment (⌥⇧B)")
                Button { controller.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                    .buttonStyle(.borderedProminent).tint(.red)
            }
            .fixedSize()
        } else if controller.isRecording {
            Text("Recording another note").font(.caption).foregroundStyle(.secondary)
        } else {
            Menu {
                Button("Microphone only (in-person class)") { record(mic: true, system: false) }
                Button("Call audio + microphone (online)") { record(mic: true, system: true) }
                Button("Call audio only") { record(mic: false, system: true) }
            } label: {
                Label(session.segments.isEmpty ? "Record" : "Resume", systemImage: "record.circle")
            } primaryAction: {
                controller.start(mode: .notes, kind: session.kind, session: session)
            }
            .menuStyle(.button)
            .buttonStyle(.borderedProminent)
            .fixedSize()
        }
    }

    private func record(mic: Bool, system: Bool) {
        controller.settings.captureMic = mic
        controller.settings.captureSystemAudio = system
        controller.start(mode: .notes, kind: session.kind, session: session)
    }

    // MARK: Tabs

    private var myNotes: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $session.userNotes)
                .font(.system(size: 15))
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
            if session.userNotes.isEmpty {
                Text(live ? "Write rough notes while Hams listens. Keywords are enough; Hams fills in the rest. ★ or ⌥⇧B bookmarks a moment."
                          : "Write your notes here. Press Record to have Hams listen and expand them.")
                    .font(.system(size: 15))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var enhanced: some View {
        if enhancing && session.enhancedNotes.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text("Writing your notes…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if session.enhancedNotes.isEmpty {
            ContentUnavailableView {
                Label("No enhanced notes yet", systemImage: "sparkles")
            } description: {
                Text(live ? "They're written automatically when you stop recording."
                          : "Hams combines your notes with the transcript using the \(session.template.label) template.")
            } actions: {
                if !live {
                    Button { controller.enhance(session) } label: { Label("Enhance notes", systemImage: "sparkles") }
                        .buttonStyle(.borderedProminent)
                        .disabled(session.userNotes.isEmpty && session.segments.isEmpty)
                }
            }
        } else if editingEnhanced && !enhancing {
            TextEditor(text: $session.enhancedNotes)
                .font(.system(size: 14, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(12)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !session.summary.isEmpty {
                        Text(session.summary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                    }
                    MarkdownView(markdown: session.enhancedNotes)
                    if enhancing {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Writing…").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var transcript: some View {
        if live {
            ScrollViewReader { proxy in
                ScrollView {
                    LiveTranscriptView(controller: controller).font(.body).padding(20).id("end")
                }
                .onChange(of: controller.segments.count) { proxy.scrollTo("end", anchor: .bottom) }
            }
        } else if session.segments.isEmpty {
            ContentUnavailableView("No transcript", systemImage: "waveform",
                                   description: Text("Press Record to transcribe a class or call."))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(session.segments) { seg in
                        HStack(alignment: .firstTextBaseline) {
                            Text(Session.timestamp(seg.time)).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                            SegmentRow(segment: seg).font(.body)
                        }
                    }
                }
                .padding(20)
                .textSelection(.enabled)
            }
        }
    }

    private var flashcards: some View {
        ScrollView {
            HStack {
                Text("\(session.flashcards.count) cards · click a card to flip").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Export for Anki…") {
                    Exporter.save(Exporter.ankiText(session.flashcards), suggestedName: (session.title.isEmpty ? "Flashcards" : session.title), ext: "txt")
                }
                Button { quizzing = true } label: { Label("Quiz me", systemImage: "play.fill") }
                    .buttonStyle(.borderedProminent)
            }
            .padding([.horizontal, .top], 20)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                ForEach(session.flashcards) { card in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(card.question).font(.headline)
                        if revealed.contains(card.id) {
                            Text(card.answer).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if revealed.contains(card.id) { revealed.remove(card.id) } else { revealed.insert(card.id) }
                    }
                }
            }
            .padding(20)
        }
    }

    private var copilot: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(session.exchanges) { ex in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ex.question).font(.headline)
                        MarkdownView(markdown: ex.answer)
                    }
                }
            }
            .padding(20)
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            if tab == .enhanced && !session.enhancedNotes.isEmpty {
                Toggle(isOn: $editingEnhanced) { Label("Edit", systemImage: "pencil") }
            }
            Menu {
                ForEach(NoteTemplate.allCases) { t in
                    Button { session.template = t; controller.enhance(session) } label: { Label(t.label, systemImage: t.icon) }
                }
            } label: {
                Label("Enhance", systemImage: "sparkles")
            } primaryAction: {
                controller.enhance(session)
            }
            .disabled(live || enhancing || (session.userNotes.isEmpty && session.segments.isEmpty))
            .help("Write enhanced notes (choose a template from the menu)")
            ShareLink(item: session.markdown, preview: SharePreview(session.title.isEmpty ? "Note" : session.title))
            Menu {
                Button("Copy as Markdown") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(session.markdown, forType: .string)
                }
                Button("Export Markdown…") { export() }
                Button("Export PDF…") { Exporter.savePDF(session) }
                if !session.flashcards.isEmpty {
                    Button("Export flashcards for Anki…") {
                        Exporter.save(Exporter.ankiText(session.flashcards), suggestedName: session.title.isEmpty ? "Flashcards" : session.title, ext: "txt")
                    }
                    Button("Quiz me") { quizzing = true }
                }
                Divider()
                Button("Delete note", role: .destructive) { controller.delete(session) }
            } label: { Label("More", systemImage: "ellipsis.circle") }
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = (session.title.isEmpty ? "Note" : session.title).replacingOccurrences(of: "/", with: "-") + ".md"
        if panel.runModal() == .OK, let url = panel.url {
            try? session.markdown.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

// MARK: - Chat about this note

struct NoteChatBar: View {
    @Bindable var session: Session
    private var controller: HamsController { .shared }
    @State private var text = ""
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 0) {
            if expanded && !session.chat.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(session.chat) { m in
                                HStack {
                                    if m.fromUser { Spacer(minLength: 60) }
                                    Group {
                                        if m.text.isEmpty { ProgressView().controlSize(.small) }
                                        else if m.fromUser { Text(m.text) }
                                        else { MarkdownView(markdown: m.text) }
                                    }
                                    .padding(10)
                                    .background(m.fromUser ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.1),
                                                in: RoundedRectangle(cornerRadius: 10))
                                    .textSelection(.enabled)
                                    if !m.fromUser { Spacer(minLength: 60) }
                                }
                                .id(m.id)
                            }
                        }
                        .padding(12)
                    }
                    .frame(height: 240)
                    .onChange(of: session.chat.last?.text) { proxy.scrollTo(session.chat.last?.id, anchor: .bottom) }
                }
                Divider()
            }
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.text.bubble.right").foregroundStyle(.secondary)
                TextField("Ask about this note…  e.g. “Explain the second topic simply”", text: $text)
                    .textFieldStyle(.plain)
                    .onSubmit(send)
                if controller.chatting.contains(session.id) { ProgressView().controlSize(.small) }
                if !session.chat.isEmpty {
                    Button { expanded.toggle() } label: { Image(systemName: expanded ? "chevron.down" : "chevron.up") }
                        .buttonStyle(.borderless)
                    Button { session.chat = [] } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).help("Clear chat")
                }
            }
            .padding(12)
        }
    }

    private func send() {
        controller.chat(about: session, text)
        text = ""
        expanded = true
    }
}

// MARK: - Ask all notes

struct AskNotesView: View {
    let sessions: [Session]
    @State private var question = ""
    @State private var answer = ""
    @State private var asking = false
    @State private var error: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ask all notes").font(.title2.bold())
            Text("Search across every class, call and interview.").foregroundStyle(.secondary)
            TextField("e.g. What did the professor say about the midterm?", text: $question, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .onSubmit(ask)
            Button("Ask", action: ask).disabled(question.isEmpty || asking)
            if asking { ProgressView().controlSize(.small) }
            if let error { Text(error).foregroundStyle(.red) }
            ScrollView {
                MarkdownView(markdown: answer).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .navigationSplitViewColumnWidth(min: 280, ideal: 340)
    }

    private func ask() {
        guard !question.isEmpty else { return }
        task?.cancel()
        answer = ""; error = nil; asking = true
        var picked: [Session] = []
        var budget = 400_000
        for s in sessions {
            let size = s.transcriptText.count + s.userNotes.count + s.enhancedNotes.count
            if size > budget { break }
            budget -= size
            picked.append(s)
        }
        let prompt = Prompts.askPrompt(question: question, sessions: picked)
        task = Task {
            do {
                for try await chunk in AIClient.shared.stream(system: Prompts.askSystem, prompt: prompt, effort: .medium) {
                    answer += chunk
                }
            } catch {
                self.error = error.localizedDescription
            }
            asking = false
        }
    }
}
