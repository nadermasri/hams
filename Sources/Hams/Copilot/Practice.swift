import SwiftUI
import AVFoundation
import Observation

/// Mock interview: Hams asks a question (optionally out loud), you answer by speaking,
/// then it scores the answer and suggests a stronger one. Saved as an Interview note at the end.
@MainActor
@Observable
final class PracticeController {
    static let shared = PracticeController()

    enum Style: String, CaseIterable, Identifiable {
        case behavioral = "Behavioral", technical = "Technical", mixed = "Mixed"
        var id: String { rawValue }
    }
    enum Phase { case setup, loadingQuestion, ready, answering, reviewing, finished }

    struct Round: Identifiable {
        let id = UUID()
        var question: String
        var answer = ""
        var feedback = ""
    }

    var style: Style = .mixed
    var questionCount = 5
    var speakQuestions = true
    private(set) var phase: Phase = .setup
    private(set) var rounds: [Round] = []
    private(set) var liveAnswer = ""
    private(set) var volatileAnswer = ""
    private(set) var error: String?

    private var transcriber: LiveTranscriber?
    private var mic: MicCapture?
    private var task: Task<Void, Never>?
    private let synth = AVSpeechSynthesizer()
    private var savedSession: Session?

    var current: Round? { rounds.last }
    var settings: AppSettings { .shared }

    func begin() {
        rounds = []; error = nil; savedSession = nil
        nextQuestion()
    }

    func nextQuestion() {
        guard rounds.count < questionCount else { finish(); return }
        phase = .loadingQuestion
        error = nil
        let asked = rounds.map(\.question)
        let system = PracticePrompts.questionSystem(language: settings.language)
        let prompt = PracticePrompts.questionPrompt(style: style, asked: asked, settings: settings)
        task = Task {
            do {
                let q = try await AIClient.shared.complete(system: system, prompt: prompt, effort: .low, fast: true)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
                rounds.append(Round(question: q))
                phase = .ready
                if speakQuestions { speak(q) }
            } catch {
                self.error = error.localizedDescription
                phase = rounds.isEmpty ? .setup : .ready
            }
        }
    }

    func startAnswering() {
        guard !HamsController.shared.isRecording else {
            error = "Stop the current recording first."
            return
        }
        synth.stopSpeaking(at: .immediate)
        liveAnswer = ""; volatileAnswer = ""; error = nil
        phase = .answering
        task = Task {
            do {
                let t = LiveTranscriber()
                t.onResult = { [weak self] text, final in
                    Task { @MainActor in
                        guard let self else { return }
                        if final { self.liveAnswer += (self.liveAnswer.isEmpty ? "" : " ") + text; self.volatileAnswer = "" }
                        else { self.volatileAnswer = text }
                    }
                }
                try await t.start(localeID: settings.language)
                let m = MicCapture()
                try await m.start { buffer in t.append(buffer) }
                transcriber = t; mic = m
            } catch {
                self.error = error.localizedDescription
                phase = .ready
            }
        }
    }

    func doneAnswering() {
        guard phase == .answering else { return }
        phase = .reviewing
        task = Task {
            mic?.stop(); mic = nil
            await transcriber?.stop(); transcriber = nil
            if !volatileAnswer.isEmpty { liveAnswer += " " + volatileAnswer; volatileAnswer = "" }
            guard var round = rounds.popLast() else { return }
            round.answer = liveAnswer.trimmingCharacters(in: .whitespaces)
            rounds.append(round)
            let system = PracticePrompts.feedbackSystem(language: settings.language)
            let prompt = PracticePrompts.feedbackPrompt(question: round.question, answer: round.answer, settings: settings)
            do {
                for try await chunk in AIClient.shared.stream(system: system, prompt: prompt, effort: .low, fast: true) {
                    rounds[rounds.count - 1].feedback += chunk
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func skip() {
        synth.stopSpeaking(at: .immediate)
        if phase == .answering { mic?.stop(); mic = nil; Task { await transcriber?.stop(); transcriber = nil } }
        if !rounds.isEmpty, rounds[rounds.count - 1].answer.isEmpty { rounds.removeLast() }
        nextQuestion()
    }

    func repeatQuestion() { if let q = current?.question { speak(q) } }

    func finish() {
        synth.stopSpeaking(at: .immediate)
        mic?.stop(); mic = nil
        Task { await transcriber?.stop(); transcriber = nil }
        phase = .finished
        save()
    }

    func reset() {
        task?.cancel()
        finish()
        phase = .setup
    }

    private func save() {
        let answered = rounds.filter { !$0.answer.isEmpty }
        guard !answered.isEmpty, savedSession == nil else { return }
        let c = HamsController.shared
        let s = Session(mode: .copilot, kind: .interview, language: settings.language)
        s.title = "Practice interview · \(style.rawValue)"
        s.template = .interview
        s.exchanges = answered.map { CopilotExchange(question: $0.question, answer: "**My answer:** \($0.answer)\n\n\($0.feedback)", time: 0) }
        s.segments = answered.enumerated().flatMap { i, r in
            [Segment(speaker: .them, text: r.question, time: Double(i) * 60),
             Segment(speaker: .me, text: r.answer, time: Double(i) * 60 + 5)]
        }
        c.context.insert(s)
        try? c.context.save()
        savedSession = s
    }

    private func speak(_ text: String) {
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: settings.language)
        synth.speak(u)
    }
}

enum PracticePrompts {
    static func questionSystem(language: String) -> String {
        """
        You are a realistic, friendly interviewer. Ask exactly one interview question and nothing \
        else: no greeting, no numbering, no quotes. Tailor it to the role and the candidate's resume \
        when provided. Don't repeat earlier questions. Ask in \(Prompts.languageName(language)).
        """
    }

    static func questionPrompt(style: PracticeController.Style, asked: [String], settings: AppSettings) -> String {
        var p = ""
        if !settings.jobDescription.isEmpty { p += "<job_description>\n\(settings.jobDescription)\n</job_description>\n" }
        if !settings.resumeText.isEmpty { p += "<resume>\n\(settings.resumeText)\n</resume>\n" }
        if !asked.isEmpty { p += "<already_asked>\n" + asked.map { "- \($0)" }.joined(separator: "\n") + "\n</already_asked>\n" }
        let kind = switch style {
        case .behavioral: "a behavioral question (past experience, teamwork, conflict, impact)"
        case .technical: "a technical question that fits the role"
        case .mixed: asked.count.isMultiple(of: 2) ? "a behavioral question" : "a technical or role-specific question"
        }
        return p + "\nAsk \(kind)."
    }

    static func feedbackSystem(language: String) -> String {
        """
        You are an interview coach. Judge the candidate's spoken answer (transcribed automatically, so \
        ignore filler words and small transcription errors). Reply in Markdown, briefly:
        **Score: N/10**
        **What worked:** 1-2 bullets
        **Improve:** 2-3 concrete bullets (structure such as STAR, specifics, numbers, length)
        **Stronger answer:** 3-5 bullets the candidate could say, using only facts from their answer \
        and resume.
        If the answer is empty, say so and give the stronger answer anyway. Write in \(Prompts.languageName(language)).
        """
    }

    static func feedbackPrompt(question: String, answer: String, settings: AppSettings) -> String {
        var p = ""
        if !settings.jobDescription.isEmpty { p += "<job_description>\n\(settings.jobDescription)\n</job_description>\n" }
        if !settings.resumeText.isEmpty { p += "<resume>\n\(settings.resumeText)\n</resume>\n" }
        return p + "<question>\n\(question)\n</question>\n<my_answer>\n\(answer.isEmpty ? "(no answer)" : answer)\n</my_answer>"
    }
}

struct PracticeView: View {
    @Bindable var practice = PracticeController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Practice interview", systemImage: "person.wave.2").font(.title2.bold())
                Spacer()
                if practice.phase != .setup {
                    Text("Question \(max(practice.rounds.count, 1)) of \(practice.questionCount)")
                        .foregroundStyle(.secondary).monospacedDigit()
                    Button("End") { practice.finish() }.disabled(practice.phase == .finished)
                }
            }
            if let err = practice.error {
                Label(err, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            switch practice.phase {
            case .setup: setup
            case .finished: finished
            default: round
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(minWidth: 620, minHeight: 560)
    }

    private var setup: some View {
        Form {
            Picker("Questions", selection: $practice.style) {
                ForEach(PracticeController.Style.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Stepper("Number of questions: \(practice.questionCount)", value: $practice.questionCount, in: 1...15)
            Toggle("Read questions out loud", isOn: $practice.speakQuestions)
            LabeledContent("Language", value: AppSettings.languages.first { $0.id == practice.settings.language }?.label ?? practice.settings.language)
            Text(practice.settings.jobDescription.isEmpty
                 ? "Tip: add the job description and your resume in Settings › Profile for tailored questions."
                 : "Questions are tailored to your job description and resume.")
                .font(.caption).foregroundStyle(.secondary)
            Button { practice.begin() } label: { Label("Start practice", systemImage: "play.fill") }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var round: some View {
        if practice.phase == .loadingQuestion {
            HStack { ProgressView().controlSize(.small); Text("Thinking of a question…") }
        } else if let r = practice.current {
            VStack(alignment: .leading, spacing: 14) {
                Text(r.question)
                    .font(.title3.weight(.semibold))
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
                    .textSelection(.enabled)

                switch practice.phase {
                case .ready:
                    HStack {
                        Button { practice.startAnswering() } label: { Label("Answer (speak)", systemImage: "mic.fill") }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                        Button { practice.repeatQuestion() } label: { Label("Repeat", systemImage: "speaker.wave.2") }
                        Button("Skip") { practice.skip() }
                    }
                case .answering:
                    ScrollView {
                        Text(practice.liveAnswer + (practice.volatileAnswer.isEmpty ? "" : " " + practice.volatileAnswer))
                            .foregroundStyle(practice.liveAnswer.isEmpty && practice.volatileAnswer.isEmpty ? .secondary : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 160)
                    HStack {
                        Circle().fill(.red).frame(width: 9, height: 9).symbolEffect(.pulse)
                        Text("Listening… answer out loud").foregroundStyle(.secondary)
                        Spacer()
                        Button { practice.doneAnswering() } label: { Label("Done answering", systemImage: "checkmark") }
                            .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: [])
                    }
                case .reviewing:
                    if !r.answer.isEmpty {
                        Text("You said: \(r.answer)").font(.callout).foregroundStyle(.secondary).lineLimit(4)
                    }
                    ScrollView {
                        if r.feedback.isEmpty { ProgressView().controlSize(.small) }
                        else { MarkdownView(markdown: r.feedback).frame(maxWidth: .infinity, alignment: .leading) }
                    }
                    HStack {
                        Spacer()
                        Button {
                            practice.nextQuestion()
                        } label: {
                            Label(practice.rounds.count >= practice.questionCount ? "Finish" : "Next question", systemImage: "arrow.right")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                default: EmptyView()
                }
            }
        }
    }

    private var finished: some View {
        VStack(alignment: .leading, spacing: 12) {
            let scores = practice.rounds.compactMap { r -> Int? in
                guard let range = r.feedback.range(of: #"Score:\**\s*(\d+)"#, options: .regularExpression) else { return nil }
                return Int(r.feedback[range].filter(\.isNumber))
            }
            Text(scores.isEmpty ? "Practice complete" :
                 "Practice complete. Average score \(String(format: "%.1f", Double(scores.reduce(0, +)) / Double(scores.count)))/10")
                .font(.title3.bold())
            Text("Saved to your notes under Interviews.").foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(practice.rounds) { r in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(r.question).font(.headline)
                            MarkdownView(markdown: r.feedback)
                        }
                    }
                }
            }
            Button("Practice again") { practice.reset() }.buttonStyle(.borderedProminent)
        }
    }
}
