import Foundation
import SwiftData
import SwiftUI
import Observation
import AppKit

/// The brain of Hams: runs a recording (Notes or Copilot) attached to a note, owns audio +
/// transcription, and talks to the AI.
@MainActor
@Observable
final class HamsController {
    static let shared = HamsController()

    let settings = AppSettings.shared
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    // Recording state
    private(set) var isRunning = false
    private(set) var isStarting = false
    /// Stop was pressed and the last words are still being transcribed.
    private(set) var isStopping = false
    private(set) var mode: HamsMode = .notes
    private(set) var kind: SessionKind = .call
    private(set) var startDate = Date()
    private(set) var segments: [Segment] = []
    private(set) var volatileMe = ""
    private(set) var volatileThem = ""
    var errorMessage: String?
    /// A note waiting for the user to confirm its deletion.
    var pendingDelete: Session?
    /// Live input levels (0…1) for the recording meters.
    var micLevel: Double = 0 { didSet { if micLevel > Self.audible { heardSound = true } } }
    var systemLevel: Double = 0 { didSet { if systemLevel > Self.audible { heardSound = true } } }
    /// Levels above this count as sound rather than silence.
    static let audible = 0.08
    /// Any sound at all since the recording started.
    private(set) var heardSound = false
    /// Several seconds in and still silent: probably muted or the wrong microphone.
    private(set) var seemsSilent = false
    /// The note the current recording belongs to.
    private(set) var liveSession: Session?

    /// Notes about to be deleted for good. Windows stop showing them first.
    private(set) var removing: Set<UUID> = []

    // AI work in progress, by session id.
    private(set) var enhancing: Set<UUID> = []
    private(set) var chatting: Set<UUID> = []

    // Window navigation
    /// Remembered across launches so Hams reopens on the last note.
    var selectedSessionID: UUID? = UserDefaults.standard.string(forKey: "selectedSessionID").flatMap(UUID.init) {
        didSet { if !Demo.isOn { UserDefaults.standard.set(selectedSessionID?.uuidString, forKey: "selectedSessionID") } }
    }
    var openWindowAction: OpenWindowAction?

    // Copilot state
    private(set) var currentQuestion = ""
    private(set) var currentAnswer = ""
    private(set) var isAnswering = false
    private(set) var answerError: String?
    private(set) var exchanges: [CopilotExchange] = []

    private var mic: MicCapture?
    private var system: SystemAudioCapture?
    private var meTranscriber: LiveTranscriber?
    private var themTranscriber: LiveTranscriber?
    private var answerTask: Task<Void, Never>?
    private var autoAnswerTask: Task<Void, Never>?
    private var pendingThem: [String] = []
    private var unsavedFinals = 0
    private var stopRequested = false
    /// Recording time when you last showed you were still there.
    private var activeAt: TimeInterval = 0
    /// Recording time when Hams asked whether to keep recording, while it's asking.
    private var askedAt: TimeInterval?

    let overlay = OverlayController()
    let callDetector = CallDetector()
    let startPrompt = StartPromptController()

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Hams", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        // Notes, transcripts and flashcards are private: only your account can open the folder.
        Self.makePrivate(support)
        let config = ModelConfiguration(url: Demo.isOn ? Demo.storeURL : support.appendingPathComponent("Hams.store"))
        do {
            container = try ModelContainer(for: Session.self, configurations: config)
        } catch {
            fatalError("Hams could not open its database: \(error)")
        }
        if Demo.isOn { Demo.seed(container.mainContext) }
        Self.makePrivate(support)
        Self.makePrivate(CLILocator.workDir)
    }

    /// Owner-only permissions: folder 700, files inside 600.
    static func makePrivate(_ dir: URL) {
        let fm = FileManager.default
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] {
            let path = dir.appendingPathComponent(name).path
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue {
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
            }
        }
    }

    func boot() {
        NSApp.setActivationPolicy(settings.showInDock ? .regular : .accessory)
        HotKeys.shared.register(.answerNow) { [weak self] in self?.answerNow() }
        HotKeys.shared.register(.toggleOverlay) { [weak self] in self?.overlay.toggle() }
        HotKeys.shared.register(.bookmark) { [weak self] in self?.bookmark() }
        callDetector.onCallStarted = { [weak self] app in
            guard let self, !self.isRunning, self.settings.detectCalls else { return }
            self.startPrompt.show(appName: app)
        }
        callDetector.start()
    }

    var elapsed: TimeInterval { Date().timeIntervalSince(startDate) }
    var hearingMic: Bool { mic != nil }
    var hearingCall: Bool { system != nil }
    /// The newest words heard, for the live banner.
    var latestLine: String {
        let live = [volatileThem, volatileMe].first { !$0.isEmpty }
        return live ?? segments.last?.text ?? ""
    }
    var isRecording: Bool { isRunning || isStarting || isStopping }

    func isLive(_ session: Session) -> Bool { isRecording && liveSession?.id == session.id }

    // MARK: Notes (no recording)

    @discardableResult
    func newNote(kind: SessionKind = .classroom, folder: String = "") -> Session {
        let s = Session(mode: .notes, kind: kind, language: settings.language)
        s.title = ""
        s.folder = folder
        context.insert(s)
        try? context.save()
        selectedSessionID = s.id
        return s
    }

    var selectedSession: Session? {
        guard let id = selectedSessionID else { return nil }
        return try? context.fetch(FetchDescriptor<Session>(predicate: #Predicate { $0.id == id })).first
    }

    /// Moves a note to the Trash. It can be restored for 30 days.
    func moveToTrash(_ session: Session) {
        if isLive(session) { stop() }
        if selectedSessionID == session.id { selectedSessionID = nil }
        session.deletedAt = .now
        try? context.save()
    }

    func restore(_ session: Session) {
        session.deletedAt = nil
        try? context.save()
    }

    /// Deletes a note for good.
    func delete(_ session: Session) {
        if isLive(session) { stop() }
        remove([session])
    }

    /// Deletes notes, after giving the windows a moment to stop showing them. Deleting a note
    /// that's still on screen crashes the app.
    private func remove(_ sessions: [Session]) {
        let sessions = sessions.filter { !$0.isGone }
        let ids = Set(sessions.map(\.id))
        guard !ids.isEmpty else { return }
        if let id = selectedSessionID, ids.contains(id) { selectedSessionID = nil }
        removing.formUnion(ids)
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            // Still finishing a recording into one of them: let that end first.
            while let live = liveSession, ids.contains(live.id) { try? await Task.sleep(for: .milliseconds(200)) }
            for s in sessions where !s.isGone { context.delete(s) }
            try? context.save()
            removing.subtract(ids)
        }
    }

    func emptyTrash() {
        let trashed = (try? context.fetch(FetchDescriptor<Session>(predicate: #Predicate { $0.deletedAt != nil }))) ?? []
        remove(trashed)
    }

    /// Clears notes that have been in the Trash for more than 30 days.
    func purgeOldTrash() {
        let cutoff = Date.now.addingTimeInterval(-30 * 24 * 3600)
        let old = (try? context.fetch(FetchDescriptor<Session>(predicate: #Predicate { $0.deletedAt != nil }))) ?? []
        remove(old.filter { ($0.deletedAt ?? .now) < cutoff })
    }

    func showMainWindow(selecting session: Session? = nil) {
        if let session { selectedSessionID = session.id }
        showWindow("main")
    }

    func showWindow(_ id: String) {
        NSApp.activate()
        openWindowAction?(id: id)
    }

    // MARK: Start / stop recording

    /// Starts recording. Pass `session` to record into an existing note (resumes its transcript).
    func start(mode: HamsMode, kind: SessionKind? = nil, session: Session? = nil) {
        guard !isRecording else { return }
        startPrompt.hide()
        let kind = kind ?? session?.kind ?? (mode == .copilot ? .interview : .call)
        self.mode = mode
        self.kind = kind

        let note: Session
        if let session {
            note = session
        } else {
            note = Session(mode: mode, kind: kind, language: settings.language)
            note.title = ""
            context.insert(note)
            try? context.save()
        }
        liveSession = note
        segments = note.segments
        exchanges = note.exchanges
        startDate = Date().addingTimeInterval(-note.duration)
        note.processingError = ""
        heardSound = false; seemsSilent = false
        volatileMe = ""; volatileThem = ""; errorMessage = nil
        currentQuestion = ""; currentAnswer = ""; answerError = nil; pendingThem = []
        isStarting = true

        if mode == .copilot { overlay.show() } else { showMainWindow(selecting: note) }

        let useMic = settings.captureMic || kind == .classroom
        let useSystem = settings.captureSystemAudio
        let language = settings.language

        Task {
            do {
                if useMic {
                    let t = LiveTranscriber()
                    t.onResult = { [weak self] text, final in
                        self?.handle(text: text, final: final, speaker: .me)
                    }
                    meTranscriber = t   // set first, so it's shut down if something below fails
                    try await t.start(localeID: language)
                    let m = MicCapture()
                    m.onLost = { [weak self] in
                        self?.errorMessage = "The microphone stopped working. Check System Settings › Sound › Input, then stop and press Resume."
                    }
                    let meter = LevelTracker { v in Task { @MainActor in HamsController.shared.micLevel = v } }
                    try await m.start { buffer in t.append(buffer); meter.process(buffer) }
                    mic = m
                }
                if useSystem {
                    let t = LiveTranscriber()
                    t.onResult = { [weak self] text, final in
                        self?.handle(text: text, final: final, speaker: .them)
                    }
                    do {
                        try await t.start(localeID: language)
                        let s = SystemAudioCapture()
                        s.onLost = { [weak self] in
                            self?.errorMessage = "Hams stopped hearing the call audio. Stop, then press Resume to continue."
                        }
                        let meter = LevelTracker { v in Task { @MainActor in HamsController.shared.systemLevel = v } }
                        try await s.start { buffer in t.append(buffer); meter.process(buffer) }
                        themTranscriber = t; system = s
                        SetupStatus.shared.screen = true   // it works, whatever macOS reports
                    } catch {
                        await t.stop()
                        // Keep going with the mic if we have it; call audio is optional.
                        guard mic != nil else { throw error }
                        errorMessage = Self.friendly(error) + " Recording your microphone only."
                    }
                }
                if stopRequested {
                    // Stop was pressed while we were still starting up.
                    stopRequested = false
                    await teardownAudio()
                    flushVolatile()
                    finishSession()
                    isStarting = false; isStopping = false
                    return
                }
                isRunning = true
                watchForSilence()
                stopWhenForgotten()
            } catch {
                errorMessage = Self.friendly(error)
                stopRequested = false
                await teardownAudio()
                finishSession(failed: errorMessage)
            }
            isStarting = false; isStopping = false
        }
    }

    /// Turns permission errors into instructions.
    static func friendly(_ error: Error) -> String {
        let text = error.localizedDescription
        let lower = text.lowercased()
        if lower.contains("tcc") || lower.contains("declined") || lower.contains("not authorized") || lower.contains("permission") {
            return "Hams needs Screen & System Audio Recording permission to hear calls. Turn it on in System Settings › Privacy & Security › Screen & System Audio Recording, then try again."
        }
        return text
    }

    func stop() {
        guard isRecording, !isStopping else { return }
        startPrompt.hide()
        isStopping = true   // still "recording" until the note is saved, so nothing else can start
        if isStarting && !isRunning { stopRequested = true; return }   // the start task finishes up
        isRunning = false
        autoAnswerTask?.cancel()
        Task {
            await teardownAudio()
            flushVolatile()
            finishSession()
            isStopping = false
        }
    }

    /// Hams is quitting: save what was heard so far.
    func saveBeforeQuit() {
        guard isRecording else { return }
        flushVolatile()
        syncLiveSession()
    }

    /// Warns early when nothing is coming in, instead of after a whole silent class.
    private func watchForSilence() {
        let started = startDate
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, self.isRunning, self.startDate == started else { return }
            while self.isRunning, self.startDate == started, !self.heardSound {
                self.seemsSilent = true
                try? await Task.sleep(for: .seconds(1))
            }
            if self.startDate == started { self.seemsSilent = false }
        }
    }

    /// Stops a recording that was left running: when hardly anything is said for a while, asks
    /// whether to keep going, and stops if nobody answers.
    private func stopWhenForgotten() {
        let started = startDate
        keepRecording()
        Task { [weak self] in
            var typed = self?.liveSession?.userNotes
            while true {
                try? await Task.sleep(for: .seconds(5))
                guard let self, self.isRunning, self.startDate == started,
                      let note = self.liveSession, !note.isGone else { return }
                let minutes = self.settings.autoStopMinutes
                // Typing notes counts as being there, even in a silent room.
                if note.userNotes != typed || minutes == 0 {
                    typed = note.userNotes
                    self.keepRecording()
                } else if let asked = self.askedAt {
                    if QuietRule.words(in: self.segments, after: asked) >= QuietRule.wordsToContinue {
                        self.keepRecording()
                    } else if self.elapsed - asked >= QuietRule.secondsToAnswer {
                        self.stop()
                        Notifier.stoppedByItself(note, minutes: minutes)
                        return
                    }
                } else if QuietRule.isQuiet(self.segments, now: self.elapsed, since: self.activeAt, minutes: minutes) {
                    self.askedAt = self.elapsed
                    self.startPrompt.showQuiet(minutes: minutes)
                }
            }
        }
    }

    /// Someone is still there: start counting quiet time again.
    func keepRecording() {
        if askedAt != nil { startPrompt.hide() }
        askedAt = nil
        activeAt = elapsed
    }

    private func teardownAudio() async {
        mic?.stop(); mic = nil
        await system?.stop(); system = nil
        await meTranscriber?.stop(); meTranscriber = nil
        await themTranscriber?.stop(); themTranscriber = nil
        micLevel = 0; systemLevel = 0
        SetupStatus.shared.refresh()
    }

    private func flushVolatile() {
        if !volatileMe.isEmpty { segments.append(Segment(speaker: .me, text: volatileMe, time: elapsed)) }
        if !volatileThem.isEmpty { segments.append(Segment(speaker: .them, text: volatileThem, time: elapsed)) }
        volatileMe = ""; volatileThem = ""
    }

    private func syncLiveSession() {
        guard let s = liveSession, !s.isGone else { return }
        s.segments = segments
        s.exchanges = exchanges
        s.duration = elapsed
        try? context.save()
    }

    /// Saves the recording into its note and starts writing the notes. `failed` is why it couldn't start.
    private func finishSession(failed: String? = nil) {
        guard let s = liveSession else { return }
        syncLiveSession()
        liveSession = nil
        guard !s.isGone else { return }
        let empty = s.segments.isEmpty && s.exchanges.isEmpty
            && s.userNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if empty {
            if s.mode == .copilot { remove([s]); return }
            // Keep the note open and say what happened, so it can be tried again.
            s.duration = 0
            s.processingError = failed ?? (heardSound
                ? "Hams didn't catch any words. Try again a little closer to the speaker, and check the language in Settings."
                : "Hams didn't hear anything. Check that the right microphone is picked in System Settings › Sound › Input, then press Record.")
            try? context.save()
            return
        }
        if let failed { s.processingError = failed }
        if s.title.isEmpty { s.title = "\(s.kind.label) · \(s.date.formatted(date: .abbreviated, time: .shortened))" }
        try? context.save()
        // Nothing new to write from if recording failed, and no point for a note in the Trash.
        if failed == nil, s.deletedAt == nil { enhance(s) }
    }

    // MARK: Transcription

    private func handle(text: String, final: Bool, speaker: Speaker) {
        guard !text.isEmpty else { return }
        if final {
            if speaker == .me { volatileMe = "" } else { volatileThem = "" }
            // With speakers on, the mic also hears the call. Keep the "Them" copy, drop the echo.
            if mic != nil && system != nil {
                if speaker == .me, segments.contains(where: { $0.speaker == .them && elapsed - $0.time < 12 && Self.similar($0.text, text) }) {
                    return
                }
                if speaker == .them {
                    segments.removeAll { $0.speaker == .me && elapsed - $0.time < 12 && Self.similar($0.text, text) }
                }
            }
            segments.append(Segment(speaker: speaker, text: text, time: elapsed))
            if speaker == .them && mode == .copilot { themFinished(text) }
            unsavedFinals += 1
            if unsavedFinals >= 4 { unsavedFinals = 0; syncLiveSession() }   // autosave
        } else {
            if speaker == .me { volatileMe = text } else { volatileThem = text }
        }
    }

    var recentTranscript: String { Session.format(Array(segments.suffix(16))) }

    /// True when two transcripts are mostly the same words (echo of the same sentence).
    static func similar(_ a: String, _ b: String) -> Bool {
        func words(_ s: String) -> Set<String> {
            Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        }
        let x = words(a), y = words(b)
        guard x.count >= 3, y.count >= 3 else { return x == y && !x.isEmpty }
        return Double(x.intersection(y).count) / Double(min(x.count, y.count)) >= 0.6
    }

    /// Drops a "★ 12:34" bookmark line into the live note (button or ⌥⇧B), so the AI
    /// pays extra attention to that moment.
    func bookmark() {
        guard isRecording, let s = liveSession else { return }
        let stamp = "★ \(Session.timestamp(elapsed)) "
        s.userNotes += (s.userNotes.isEmpty || s.userNotes.hasSuffix("\n") ? "" : "\n") + stamp
        try? context.save()
    }

    // MARK: Copilot

    private func themFinished(_ text: String) {
        pendingThem.append(text)
        guard settings.autoAnswer else { return }
        let combined = pendingThem.joined(separator: " ")
        guard QuestionDetector.isQuestion(combined) else { return }
        autoAnswerTask?.cancel()
        autoAnswerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))   // let the interviewer finish
            guard !Task.isCancelled, let self else { return }
            self.answerNow()
        }
    }

    /// Answers whatever the other side said since the last answer (hotkey ⌥⇧Space).
    func answerNow() {
        guard mode == .copilot, isRecording else { return }
        autoAnswerTask?.cancel()
        var question = pendingThem.joined(separator: " ")
        if !volatileThem.isEmpty { question += " " + volatileThem }
        question = question.trimmingCharacters(in: .whitespaces)
        if question.isEmpty { question = segments.last(where: { $0.speaker == .them })?.text ?? "" }
        guard !question.isEmpty else { return }
        pendingThem = []
        ask(question)
    }

    /// Ask a question directly (typed in the overlay, or from answerNow).
    func ask(_ question: String) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        answerTask?.cancel()
        currentQuestion = q
        currentAnswer = ""
        answerError = nil
        isAnswering = true
        overlay.show()
        let system = Prompts.copilotSystem(language: settings.language)
        let prompt = Prompts.copilotPrompt(question: q, recentTranscript: recentTranscript, settings: settings)
        let askedAt = elapsed
        answerTask = Task { [weak self] in
            do {
                for try await chunk in AIClient.shared.stream(system: system, prompt: prompt, effort: .low, fast: true) {
                    guard let self, !Task.isCancelled else { return }
                    self.currentAnswer += chunk
                }
                guard let self, !Task.isCancelled else { return }
                self.exchanges.append(CopilotExchange(question: q, answer: self.currentAnswer, time: askedAt))
                self.syncLiveSession()
            } catch {
                guard !Task.isCancelled else { return }
                self?.answerError = error.localizedDescription
            }
            self?.isAnswering = false
        }
    }

    // MARK: Enhanced notes

    /// Turns the user's rough notes + transcript into structured notes using the note's template.
    func enhance(_ session: Session) {
        let system = Prompts.enhanceSystem(template: session.template, kind: session.kind, language: session.language)
        runEnhance(session, system: system, prompt: Prompts.enhancePrompt(session: session))
    }

    /// Builds one study guide (with flashcards) from every note in a course folder.
    func studyGuide(folder: String, from sessions: [Session]) {
        let notes = sessions.filter { $0.folder == folder && $0.template != .studyGuide }
        guard !notes.isEmpty else { return }
        let guide = Session(mode: .notes, kind: .classroom, language: settings.language)
        guide.title = "\(folder) — Study guide"
        guide.folder = folder
        guide.template = .studyGuide
        context.insert(guide)
        try? context.save()
        selectedSessionID = guide.id
        runEnhance(guide, system: Prompts.courseGuideSystem(language: settings.language),
                   prompt: Prompts.courseGuidePrompt(folder: folder, sessions: notes))
    }

    private func runEnhance(_ session: Session, system: String, prompt: String) {
        guard !enhancing.contains(session.id) else { return }
        enhancing.insert(session.id)
        session.processingError = ""
        let id = session.id
        let previous = session.enhancedNotes
        Task {
            defer { enhancing.remove(id) }
            var reply = ""
            do {
                for try await chunk in AIClient.shared.stream(system: system, prompt: prompt, effort: .medium) {
                    reply += chunk
                    guard !session.isGone else { return }
                    // Show the notes as they are written (everything before the metadata marker).
                    session.enhancedNotes = NotesResult.notesPart(reply)
                }
                guard !session.isGone else { return }
                let notes = NotesResult.metaPart(reply)
                if notes == nil {
                    session.processingError = "Notes were written, but the summary and flashcards couldn't be read."
                }
                if let t = notes?.title, !t.isEmpty, session.title.isEmpty || session.title.contains(" · ") {
                    session.title = t
                }
                if let notes {
                    session.summary = notes.summary ?? ""
                    session.keyPoints = notes.keyPoints ?? []
                    session.actionItems = notes.actionItems ?? []
                    if let cards = notes.flashcards, !cards.isEmpty { session.flashcards = cards }
                }
                Notifier.notesReady(session)
            } catch {
                guard !session.isGone else { return }
                if reply.isEmpty { session.enhancedNotes = previous }
                session.processingError = error.localizedDescription
            }
            try? context.save()
        }
    }

    // MARK: Chat about one note

    func chat(about session: Session, _ question: String) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !chatting.contains(session.id) else { return }
        var thread = session.chat
        thread.append(ChatMessage(fromUser: true, text: q))
        let reply = ChatMessage(fromUser: false, text: "")
        thread.append(reply)
        session.chat = thread
        chatting.insert(session.id)
        let system = Prompts.noteChatSystem
        let prompt = Prompts.noteChatPrompt(session: session, history: Array(thread.dropLast()))
        let id = session.id
        Task {
            defer { chatting.remove(id); try? context.save() }
            var text = ""
            do {
                for try await chunk in AIClient.shared.stream(system: system, prompt: prompt, effort: .low) {
                    text += chunk
                    update(session, reply: reply.id, text: text)
                }
            } catch {
                update(session, reply: reply.id, text: text + "\n\n⚠️ \(error.localizedDescription)")
            }
        }
    }

    private func update(_ session: Session, reply id: UUID, text: String) {
        guard !session.isGone else { return }
        var thread = session.chat
        if let i = thread.firstIndex(where: { $0.id == id }) { thread[i].text = text }
        session.chat = thread
    }
}

enum QuestionDetector {
    private static let starters: [String] = [
        // English
        "what", "why", "how", "when", "where", "who", "which", "can you", "could you", "would you",
        "tell me", "describe", "walk me through", "explain", "give me an example", "have you", "do you",
        "did you", "are you", "is there", "talk about", "what about", "how about", "i'd like to hear",
        "i'm curious", "share", "elaborate", "imagine", "suppose", "let's say", "why should", "where do you see",
        // French
        "qu'est-ce", "quoi", "pourquoi", "comment", "quand", "où", "qui", "quel", "quelle", "quels", "quelles",
        "pouvez-vous", "peux-tu", "pourriez-vous", "parlez-moi", "parle-moi", "décrivez", "expliquez",
        "avez-vous", "est-ce que", "êtes-vous", "donnez-moi", "racontez-moi", "imaginez", "selon vous",
        "qu'est-ce qui", "en quoi", "combien"
    ]

    static func isQuestion(_ text: String) -> Bool {
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.split(separator: " ").count >= 3 else { return false }
        if t.hasSuffix("?") { return true }
        // A question mark in the last sentence or two, even if more words followed.
        if t.suffix(160).contains("?") { return true }
        let lastSentence = t.split(whereSeparator: { ".!".contains($0) }).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? t
        return starters.contains { lastSentence.hasPrefix($0) }
    }
}
