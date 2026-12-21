import SwiftUI
import SwiftData
import UniformTypeIdentifiers

enum LibraryItem: Hashable {
    case all, ask, kind(SessionKind), folder(String), trash
}

struct MainWindowView: View {
    @Query(sort: \Session.date, order: .reverse) private var stored: [Session]
    @State private var confirmEmptyTrash = false

    /// Every note, except ones being deleted right now (isGone must be checked first).
    private var allSessions: [Session] { stored.filter { !$0.isGone && !controller.removing.contains($0.id) } }
    /// Notes that aren't in the Trash.
    private var sessions: [Session] { allSessions.filter { $0.deletedAt == nil } }
    private var trashed: [Session] { allSessions.filter { $0.deletedAt != nil } }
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
        (library == .trash ? trashed : sessions).filter { s in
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
            if let id = controller.selectedSessionID, let s = allSessions.first(where: { $0.id == id }) {
                NoteView(session: s, folders: folders).id(s.id)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if s.deletedAt != nil { TrashBanner(session: s) }
                    }
            } else {
                HomeView(sessions: sessions, newNote: { kind in
                    if library == .ask { library = .all }
                    controller.newNote(kind: kind, folder: { if case .folder(let f) = library { f } else { "" } }())
                })
            }
        }
        .onAppear { controller.openWindowAction = openWindow }
        .confirmationDialog("Empty the Trash?", isPresented: $confirmEmptyTrash) {
            Button("Empty Trash", role: .destructive) { controller.emptyTrash() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(trashed.count) \(trashed.count == 1 ? "note" : "notes") will be deleted for good, with their transcripts and flashcards. This can't be undone.")
        }
        .confirmationDialog("Delete this note for good?", isPresented: Binding(
            get: { controller.pendingDelete != nil },
            set: { if !$0 { controller.pendingDelete = nil } }
        ), presenting: controller.pendingDelete) { s in
            Button("Delete for good", role: .destructive) { controller.delete(s); controller.pendingDelete = nil }
            Button("Cancel", role: .cancel) { controller.pendingDelete = nil }
        } message: { s in
            Text("\"\(s.title.isEmpty ? "Untitled note" : s.title)\" and its transcript and flashcards will be deleted. This can't be undone.")
        }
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
                SidebarRow(title: "All notes", icon: "tray.full", color: .secondary, count: sessions.count)
                    .tag(LibraryItem.all)
                SidebarRow(title: "Ask all notes", icon: "bubble.left.and.text.bubble.right", color: .secondary, count: nil)
                    .tag(LibraryItem.ask)
            }
            Section("Type") {
                SidebarRow(title: "Classes", icon: "graduationcap", color: Theme.color(for: SessionKind.classroom),
                           count: sessions.filter { $0.kind == .classroom }.count)
                    .tag(LibraryItem.kind(.classroom))
                SidebarRow(title: "Calls", icon: "phone", color: Theme.color(for: SessionKind.call),
                           count: sessions.filter { $0.kind == .call }.count)
                    .tag(LibraryItem.kind(.call))
                SidebarRow(title: "Interviews", icon: "briefcase", color: Theme.color(for: SessionKind.interview),
                           count: sessions.filter { $0.kind == .interview }.count)
                    .tag(LibraryItem.kind(.interview))
            }
            Section {
                ForEach(folders, id: \.self) { f in
                    let _ = FolderColorBump.shared.version
                    SidebarRow(title: f, icon: AppSettings.shared.colorfulFolders ? "folder.fill" : "folder", color: Theme.folderColor(f),
                               count: sessions.filter { $0.folder == f }.count)
                        .tag(LibraryItem.folder(f))
                        .contextMenu {
                            Menu("Colour") {
                                ForEach(Theme.folderPalette.indices, id: \.self) { i in
                                    Button {
                                        Theme.setFolderColor(f, i)
                                    } label: {
                                        Label(Theme.folderColorNames[i], systemImage: Theme.folderIndex(f) == i ? "checkmark.circle.fill" : "circle.fill")
                                    }
                                }
                            }
                            Button("New note in \(f)") { library = .folder(f); controller.newNote(folder: f) }
                        }
                }
                Button { showNewFolder = true } label: {
                    Label("New folder", systemImage: "plus")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("New folder, e.g. one per course")
            } header: {
                Text("Folders")
            }
            Section {
                SidebarRow(title: "Trash", icon: "trash", color: .secondary, count: trashed.count)
                    .tag(LibraryItem.trash)
                    .contextMenu {
                        Button("Empty Trash…") { confirmEmptyTrash = true }.disabled(trashed.isEmpty)
                    }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 8) {
                Button { newNote() } label: {
                    Label("New note", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.onInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.ink))
                }
                .buttonStyle(.plain)
                .help("New note (⌘N)")
                Button { controller.selectedSessionID = nil } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "house").foregroundStyle(.secondary).frame(width: 20)
                        Text("Home")
                        Spacer()
                    }
                    .font(.system(size: 13, weight: controller.selectedSessionID == nil ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(controller.selectedSessionID == nil ? Color.primary.opacity(0.07) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 4)
        }
        .navigationSplitViewColumnWidth(min: 200, ideal: 220)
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
                                if s.deletedAt != nil {
                                    Button("Restore") { controller.restore(s) }
                                    Button("Delete for good…", role: .destructive) { controller.pendingDelete = s }
                                } else {
                                    Menu("Move to folder") {
                                        Button("None") { s.folder = "" }
                                        ForEach(folders, id: \.self) { f in Button(f) { s.folder = f } }
                                    }
                                    Button("Move to Trash", role: .destructive) { controller.moveToTrash(s) }
                                }
                            }
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if library == .trash && !trashed.isEmpty {
                HStack {
                    Text("Notes are deleted after 30 days.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Empty") { confirmEmptyTrash = true }.controlSize(.small)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
            }
        }
        .onDeleteCommand {
            guard let id = controller.selectedSessionID, let s = allSessions.first(where: { $0.id == id }) else { return }
            if s.deletedAt == nil { controller.moveToTrash(s) } else { controller.pendingDelete = s }
        }
        .searchable(text: $search, prompt: "Search notes")
        .navigationSplitViewColumnWidth(min: 240, ideal: 290)
        .overlay {
            if visible.isEmpty {
                if !search.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else if library == .trash {
                    ContentUnavailableView("Trash is empty", systemImage: "trash",
                                           description: Text("Deleted notes stay here for 30 days, so you can restore them."))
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
        if library == .ask || library == .trash { library = .all }
        controller.newNote(kind: kind, folder: folder)
    }
}

struct SidebarRow: View {
    let title: String
    let icon: String
    let color: Color
    let count: Int?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(color)
                .frame(width: 20)
            Text(title).lineLimit(1)
            Spacer(minLength: 4)
            if let count, count > 0 {
                Text("\(count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}

struct NoteRow: View {
    let session: Session
    let live: Bool
    let enhancing: Bool

    private var color: Color {
        session.folder.isEmpty ? Theme.color(for: session.kind) : Theme.folderColor(session.folder)
    }

    var body: some View {
        let _ = FolderColorBump.shared.version
        HStack(alignment: .top, spacing: 9) {
            RoundedRectangle(cornerRadius: 2)
                .fill(AppSettings.shared.colorfulFolders ? AnyShapeStyle(color.gradient) : AnyShapeStyle(Color.clear))
                .frame(width: 3)
                .padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if live {
                        Circle().fill(.red).frame(width: 7, height: 7).symbolEffect(.pulse)
                    }
                    Text(session.title.isEmpty ? "Untitled note" : session.title)
                        .font(.headline).lineLimit(1)
                }
                Text(preview.isEmpty ? "Empty note" : preview).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                HStack(spacing: 6) {
                    Image(systemName: session.template.icon).foregroundStyle(Theme.color(for: session.template))
                    Text(session.date.formatted(date: .omitted, time: .shortened))
                    if session.duration > 0 { Text(Session.timestamp(session.duration)) }
                    if !session.folder.isEmpty {
                        Text(session.folder)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(color.opacity(0.18), in: Capsule())
                            .foregroundStyle(color)
                    }
                    if !session.flashcards.isEmpty {
                        Label("\(session.flashcards.count)", systemImage: "rectangle.on.rectangle.angled")
                    }
                    if enhancing { ProgressView().controlSize(.mini) }
                }
                .font(.caption2).foregroundStyle(.tertiary)
            }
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
    case myNotes = "My notes", enhanced = "Notes", transcript = "Transcript", flashcards = "Flashcards", copilot = "Copilot"
}

/// Tabs of the panel on the right of a note.
enum PanelTab: String, CaseIterable {
    case notes = "My notes", transcript = "Transcript", assistant = "Assistant"
    var icon: String {
        switch self { case .notes: "pencil.line"; case .transcript: "waveform"; case .assistant: "sparkles" }
    }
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

    @State private var panelTab: PanelTab = .notes
    @AppStorage("showNotePanel") private var showPanel = true

    private var tabs: [NoteTab] {
        var t: [NoteTab] = [.enhanced]
        if !session.flashcards.isEmpty { t.append(.flashcards) }
        if !session.exchanges.isEmpty { t.append(.copilot) }
        return t
    }

    @State private var roomForPanel = true

    var body: some View {
        // Never read a deleted note: SwiftData would abort the app.
        if session.isGone { Color.clear } else { content }
    }

    private var content: some View {
        HStack(alignment: .top, spacing: 16) {
            // The page
            VStack(spacing: 0) {
                header
                Rectangle().fill(Theme.hairline).frame(height: 1)
                Group {
                    switch tab {
                    case .enhanced, .myNotes, .transcript:
                        if session.enhancedNotes.isEmpty && !enhancing && live { transcript } else { enhanced }
                    case .flashcards: flashcards
                    case .copilot: copilot
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .card()
            .frame(minWidth: 360, maxWidth: 900)
            .frame(maxWidth: .infinity)

            // The side panel
            if showPanel && roomForPanel {
                VStack(spacing: 0) {
                    panelTabs
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    Group {
                        switch panelTab {
                        case .notes: myNotes
                        case .transcript: transcript
                        case .assistant: AssistantChat(session: session)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .card()
                .frame(width: 320)
                .transition(.opacity)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.desk)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 720 } action: { roomForPanel = $0 }
        .onAppear {
            tab = .enhanced
            panelTab = (live || session.enhancedNotes.isEmpty) ? .notes : .assistant
        }
        .onChange(of: live) { _, isLive in if isLive { panelTab = .notes; showPanel = true } }
        .toolbar { toolbar }
        .sheet(isPresented: $quizzing) {
            QuizView(title: session.title, allCards: session.flashcards)
        }
    }

    private var panelTabs: some View {
        HStack(spacing: 4) {
            ForEach(PanelTab.allCases, id: \.self) { t in
                PillTab(title: t.rawValue, selected: panelTab == t) { panelTab = t }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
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
                        .tint(Theme.color(for: session.kind))
                        Menu {
                            ForEach(NoteTemplate.allCases) { t in
                                Button { session.template = t } label: { Label(t.label, systemImage: t.icon) }
                            }
                        } label: { chip(session.template.label, session.template.icon) }
                        .tint(Theme.color(for: session.template))
                        Menu {
                            Button("None") { session.folder = "" }
                            ForEach(folders, id: \.self) { f in Button(f) { session.folder = f } }
                        } label: { chip(session.folder.isEmpty ? "No folder" : session.folder, session.folder.isEmpty ? "folder" : "folder.fill") }
                        .tint(session.folder.isEmpty ? Color.secondary : Theme.folderColor(session.folder))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize()
                }
                Spacer(minLength: 8)
                recorder
            }
            if live { RecordingBanner() }
            if let err = (live ? controller.errorMessage : nil) ?? (session.processingError.isEmpty ? nil : session.processingError) {
                Label(err, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
            if tabs.count > 1 {
                HStack(spacing: 4) {
                    ForEach(tabs, id: \.self) { t in
                        PillTab(title: t.rawValue, selected: tab == t || (t == .enhanced && [.myNotes, .transcript].contains(tab))) { tab = t }
                    }
                }
            }
        }
        .padding([.horizontal, .top], 24)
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
                    Text(controller.isStopping ? "Finishing…" : controller.isStarting ? "Starting…" : Session.timestamp(controller.elapsed)).monospacedDigit()
                }
                LevelMeter(level: max(controller.micLevel, controller.systemLevel))
                    .help("Input level. If this stays flat, Hams isn't hearing anything.")
                Button { controller.bookmark(); tab = .myNotes } label: { Image(systemName: "star") }
                    .help("Bookmark this moment (⌥⇧B)")
                Button { controller.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .disabled(controller.isStopping)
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
                        SummaryCard(summary: session.summary, keyPoints: session.keyPoints,
                                    duration: session.duration, cards: session.flashcards.count)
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
            Button { showPanel.toggle() } label: {
                Label(showPanel ? "Hide panel" : "Show panel", systemImage: "sidebar.right")
            }
            .help("Show or hide My notes, Transcript and Assistant (⌥⌘0)")
            .keyboardShortcut("0", modifiers: [.command, .option])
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
                if session.deletedAt == nil {
                    Button("Move to Trash", role: .destructive) { controller.moveToTrash(session) }
                } else {
                    Button("Restore") { controller.restore(session) }
                    Button("Delete for good…", role: .destructive) { controller.pendingDelete = session }
                }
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


/// The top of the Enhanced tab: summary, key points and quick stats.
struct SummaryCard: View {
    let summary: String
    let keyPoints: [String]
    let duration: TimeInterval
    let cards: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                Text("Summary").font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                Spacer()
                if duration > 0 { stat("clock", Session.timestamp(duration)) }
                if cards > 0 { stat("rectangle.on.rectangle.angled", "\(cards) cards") }
            }
            Text(summary).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if !keyPoints.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(Array(keyPoints.prefix(6).enumerated()), id: \.offset) { _, p in
                        Text(p)
                            .font(.caption.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Theme.page, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline, lineWidth: 1))
                            .foregroundStyle(.primary.opacity(0.8))
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.wash, in: RoundedRectangle(cornerRadius: 14))
    }

    private func stat(_ icon: String, _ text: String) -> some View {
        Label(text, systemImage: icon).font(.caption2).foregroundStyle(.secondary)
    }
}

/// Wraps its children onto new lines, like tags. A child longer than a line wraps its own text.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    private func fit(_ v: LayoutSubview, _ width: CGFloat) -> CGSize {
        let ideal = v.sizeThatFits(.unspecified)
        guard width.isFinite, ideal.width > width else { return ideal }
        return v.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let size = fit(v, width)
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let size = fit(v, bounds.width)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}


/// Shown above a note that's in the Trash.
struct TrashBanner: View {
    let session: Session
    private var controller: HamsController { .shared }
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash").foregroundStyle(.secondary)
            Text("This note is in the Trash.").font(.callout)
            Spacer()
            Button("Restore") { controller.restore(session) }
            Button("Delete for good…", role: .destructive) { controller.pendingDelete = session }
        }
        .controlSize(.small)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(Theme.wash)
    }
}
