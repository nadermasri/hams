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
    private(set) var mode: HamsMode = .notes
    private(set) var kind: SessionKind = .call
    private(set) var startDate = Date()
    private(set) var segments: [Segment] = []
    private(set) var volatileMe = ""
    private(set) var volatileThem = ""
    var errorMessage: String?
    /// The note the current recording belongs to.
    private(set) var liveSession: Session?

    // AI work in progress, by session id.
    private(set) var enhancing: Set<UUID> = []
    private(set) var chatting: Set<UUID> = []

    // Window navigation
    /// Remembered across launches so Hams reopens on the last note.
    var selectedSessionID: UUID? = UserDefaults.standard.string(forKey: "selectedSessionID").flatMap(UUID.init) {
        didSet { UserDefaults.standard.set(selectedSessionID?.uuidString, forKey: "selectedSessionID") }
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

    let overlay = OverlayController()
    let callDetector = CallDetector()
    let startPrompt = StartPromptController()

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Hams", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let config = ModelConfiguration(url: support.appendingPathComponent("Hams.store"))
        do {
            container = try ModelContainer(for: Session.self, configurations: config)
        } catch {
            fatalError("Hams could not open its database: \(error)")
        }
    }

    func boot() {
        NSApp.setActivationPolicy(settings.showInDock ? .regular : .accessory)
        HotKeys.shared.register(.answerNow) { [weak self] in self?.answerNow() }
        HotKeys.shared.register(.toggleOverlay) { [weak self] in self?.overlay.toggle() }
        callDetector.onCallStarted = { [weak self] app in
            guard let self, !self.isRunning, self.settings.detectCalls else { return }
            self.startPrompt.show(appName: app)
        }
        callDetector.start()
    }

    var elapsed: TimeInterval { Date().timeIntervalSince(startDate) }
    var isRecording: Bool { isRunning || isStarting }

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

    func delete(_ session: Session) {
        if isLive(session) { stop() }
        if selectedSessionID == session.id { selectedSessionID = nil }
        context.delete(session)
        try? context.save()
    }

    func showMainWindow(selecting session: Session? = nil) {
        if let session { selectedSessionID = session.id }
        NSApp.activate()
        openWindowAction?(id: "main")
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
                        Task { @MainActor in self?.handle(text: text, final: final, speaker: .me) }
                    }
                    try await t.start(localeID: language)
                    let m = MicCapture()
                    try await m.start { buffer in t.append(buffer) }
                    meTranscriber = t; mic = m
                }
                if useSystem {
                    let t = LiveTranscriber()
                    t.onResult = { [weak self] text, final in
                        Task { @MainActor in self?.handle(text: text, final: final, speaker: .them) }
                    }
                    try await t.start(localeID: language)
                    let s = SystemAudioCapture()
                    try await s.start { buffer in t.append(buffer) }
                    themTranscriber = t; system = s
                }
                isRunning = true
            } catch {
                errorMessage = error.localizedDescription
                await teardownAudio()
            }
            isStarting = false
        }
    }

    func stop() {
        guard isRecording else { return }
        isRunning = false
        autoAnswerTask?.cancel()
        Task {
            await teardownAudio()
            isStarting = false
            flushVolatile()
            finishSession()
        }
    }

    private func teardownAudio() async {
        mic?.stop(); mic = nil
        await system?.stop(); system = nil
        await meTranscriber?.stop(); meTranscriber = nil
        await themTranscriber?.stop(); themTranscriber = nil
    }

    private func flushVolatile() {
        if !volatileMe.isEmpty { segments.append(Segment(speaker: .me, text: volatileMe, time: elapsed)) }
        if !volatileThem.isEmpty { segments.append(Segment(speaker: .them, text: volatileThem, time: elapsed)) }
        volatileMe = ""; volatileThem = ""
    }

    private func syncLiveSession() {
        guard let s = liveSession else { return }
        s.segments = segments
        s.exchanges = exchanges
        s.duration = elapsed
        try? context.save()
    }

    private func finishSession() {
        guard let s = liveSession else { return }
        syncLiveSession()
        liveSession = nil
        let empty = s.segments.isEmpty && s.exchanges.isEmpty
            && s.userNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if empty {
            if selectedSessionID == s.id { selectedSessionID = nil }
            context.delete(s)
            try? context.save()
            return
        }
        if s.title.isEmpty { s.title = "\(s.kind.label) · \(s.date.formatted(date: .abbreviated, time: .shortened))" }
        try? context.save()
        if !s.segments.isEmpty || !s.userNotes.isEmpty { enhance(s) }
    }

    // MARK: Transcription

    private func handle(text: String, final: Bool, speaker: Speaker) {
        guard !text.isEmpty else { return }
        if final {
            segments.append(Segment(speaker: speaker, text: text, time: elapsed))
            if speaker == .me { volatileMe = "" } else { volatileThem = "" }
            if speaker == .them && mode == .copilot { themFinished(text) }
            unsavedFinals += 1
            if unsavedFinals >= 10 { unsavedFinals = 0; syncLiveSession() }   // autosave
        } else {
            if speaker == .me { volatileMe = text } else { volatileThem = text }
        }
    }

    var recentTranscript: String { Session.format(Array(segments.suffix(16))) }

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
                for try await chunk in AIClient.shared.stream(system: system, prompt: prompt, effort: .low) {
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
        guard !enhancing.contains(session.id) else { return }
        enhancing.insert(session.id)
        session.processingError = ""
        let system = Prompts.enhanceSystem(template: session.template, kind: session.kind, language: session.language)
        let prompt = Prompts.enhancePrompt(session: session)
        let id = session.id
        Task {
            defer { enhancing.remove(id) }
            do {
                let reply = try await AIClient.shared.complete(system: system, prompt: prompt, effort: .medium)
                guard let notes = NotesResult.parse(reply) else {
                    session.enhancedNotes = reply
                    session.processingError = "The AI reply wasn't in the expected format; showing it as-is."
                    try? context.save()
                    return
                }
                if let t = notes.title, !t.isEmpty, session.title.isEmpty || session.title.contains(" · ") {
                    session.title = t
                }
                session.summary = notes.summary ?? ""
                session.keyPoints = notes.keyPoints ?? []
                session.actionItems = notes.actionItems ?? []
                session.enhancedNotes = notes.notes ?? ""
                if let cards = notes.flashcards, !cards.isEmpty { session.flashcards = cards }
            } catch {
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
        "did you", "are you", "is there", "talk about",
        // French
        "qu'est-ce", "quoi", "pourquoi", "comment", "quand", "où", "qui", "quel", "quelle", "quels", "quelles",
        "pouvez-vous", "peux-tu", "pourriez-vous", "parlez-moi", "parle-moi", "décrivez", "expliquez",
        "avez-vous", "est-ce que", "êtes-vous", "donnez-moi"
    ]

    static func isQuestion(_ text: String) -> Bool {
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.split(separator: " ").count >= 3 else { return false }
        if t.hasSuffix("?") { return true }
        let lastSentence = t.split(whereSeparator: { ".!".contains($0) }).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? t
        return starters.contains { lastSentence.hasPrefix($0) }
    }
}
