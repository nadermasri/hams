import Foundation

enum Prompts {
    static func languageName(_ id: String) -> String { id.hasPrefix("fr") ? "French" : "English" }

    // MARK: Copilot

    static func copilotSystem(language: String) -> String {
        """
        You are Hams, a discreet real-time interview copilot. The user is in a live interview and glances \
        at your answer while speaking. Write what the user could say, in the first person, as 3-5 short \
        bullet points (each under 15 words), most important first. No preamble, no headings, no closing \
        remarks. Base answers on the user's resume and notes when relevant; never invent employers, \
        degrees or numbers that aren't in them. If the question is technical, give the key idea and one \
        concrete example. Answer in \(languageName(language)) unless the question is in another language.
        """
    }

    static func copilotPrompt(question: String, recentTranscript: String, settings: AppSettings) -> String {
        var p = ""
        if !settings.resumeText.isEmpty { p += "<resume>\n\(settings.resumeText)\n</resume>\n\n" }
        if !settings.jobDescription.isEmpty { p += "<job_description>\n\(settings.jobDescription)\n</job_description>\n\n" }
        if !settings.extraContext.isEmpty { p += "<my_notes>\n\(settings.extraContext)\n</my_notes>\n\n" }
        if !recentTranscript.isEmpty { p += "<recent_conversation>\n\(recentTranscript)\n</recent_conversation>\n\n" }
        p += "<question>\n\(question)\n</question>\n\nGive me the bullet points to answer this question."
        return p
    }

    // MARK: Enhanced notes

    static func enhanceSystem(template: NoteTemplate, kind: SessionKind, language: String) -> String {
        let wantsCards = kind == .classroom || template == .lecture || template == .studyGuide
        return """
        You are Hams, a note-taking assistant. You get the user's own rough notes (typed live, often \
        terse) and an automatic transcript (the user is "Me", others are "Them"). Write the notes the \
        user would have written with unlimited time.

        Rules for "notes" (Markdown):
        - The user's notes are the skeleton: keep every point they wrote, in their order and wording \
        where possible, and expand each with detail from the transcript.
        - Add important points from the transcript the user missed.
        - Structure: \(template.outline)
        - Use headings (##, ###), bullet lists, **bold** for key terms. No preamble, no title heading.
        - If there is no transcript, work from the user's notes alone and don't mention the missing transcript.
        - Never invent facts that are not in the notes or transcript. The transcript comes from speech \
        recognition and may contain errors; fix obvious ones silently.

        Output format: first write the notes in Markdown (no code fence). Then, on its own line, \
        write exactly <<<META>>> followed by one JSON object with exactly these keys:
        {"title": string (max 8 words), "summary": string (2-4 sentences), "keyPoints": [string], \
        "actionItems": [string], "flashcards": [{"question": string, "answer": string}]}
        \(wantsCards ? "Write 6-12 flashcards testing the key ideas." : "Set \"flashcards\" to [].")
        Lines starting with ★ and a time are bookmarks the user set during the session: give the \
        transcript around that time extra attention and make sure it appears in the notes.
        Only include action items that were actually said. Write in \(languageName(language)).
        """
    }

    static func courseGuideSystem(language: String) -> String {
        """
        You are Hams. You get several class notes from one course, oldest first. Write a single \
        study guide for the whole course so far: \(NoteTemplate.studyGuide.outline) Group by topic \
        across classes (not class by class), merge duplicates, and mark anything the instructor said \
        would be on an exam with "⚠️ Exam". Use headings, bullets and **bold** key terms. Never invent \
        facts that aren't in the notes.

        Output format: first write the guide in Markdown (no code fence). Then, on its own line, \
        write exactly <<<META>>> followed by one JSON object with exactly these keys:
        {"title": string, "summary": string (2-4 sentences), "keyPoints": [string], \
        "actionItems": [string], "flashcards": [{"question": string, "answer": string}]}
        Write 15-30 flashcards covering the whole course. Write in \(languageName(language)).
        """
    }

    static func courseGuidePrompt(folder: String, sessions: [Session]) -> String {
        var p = "<course>\(folder)</course>\n"
        var budget = 500_000
        for s in sessions.sorted(by: { $0.date < $1.date }) {
            let body = !s.enhancedNotes.isEmpty ? s.enhancedNotes
                : (s.userNotes + "\n" + s.transcriptText)
            guard body.count < budget else { break }
            budget -= body.count
            p += "<class title=\"\(s.title)\" date=\"\(s.date.formatted(date: .abbreviated, time: .omitted))\">\n\(body)\n</class>\n"
        }
        return p + "\nWrite the course study guide."
    }

    static func enhancePrompt(session: Session) -> String {
        var p = ""
        if !session.folder.isEmpty { p += "<course_or_folder>\(session.folder)</course_or_folder>\n" }
        if !session.title.isEmpty && !session.title.contains(" · ") { p += "<title>\(session.title)</title>\n" }
        p += "<my_notes>\n\(session.userNotes.isEmpty ? "(none)" : session.userNotes)\n</my_notes>\n\n"
        p += "<transcript>\n\(session.transcriptText.isEmpty ? "(no transcript)" : session.transcriptText)\n</transcript>\n"
        if !session.exchanges.isEmpty {
            p += "\n<questions_answered>\n" + session.exchanges.map { "- \($0.question)" }.joined(separator: "\n") + "\n</questions_answered>\n"
        }
        return p + "\nWrite the JSON for this session."
    }

    // MARK: Chat about one note

    static let noteChatSystem = """
    You answer questions about one of the user's notes (a class, call or interview). Use the notes and \
    transcript provided; you may add general knowledge to explain a concept, but say when something \
    wasn't in the session. Be concise and use Markdown.
    """

    static func noteChatPrompt(session: Session, history: [ChatMessage]) -> String {
        var p = "<note title=\"\(session.title)\">\n"
        if !session.userNotes.isEmpty { p += "<my_notes>\n\(session.userNotes)\n</my_notes>\n" }
        if !session.enhancedNotes.isEmpty { p += "<enhanced_notes>\n\(session.enhancedNotes)\n</enhanced_notes>\n" }
        p += "<transcript>\n\(session.transcriptText)\n</transcript>\n</note>\n\n"
        p += "<conversation>\n" + history.map { ($0.fromUser ? "User: " : "Hams: ") + $0.text }.joined(separator: "\n\n") + "\n</conversation>\n"
        return p + "\nReply to the user's last message."
    }

    // MARK: Ask your notes

    static let askSystem = """
    You answer questions about the user's saved meeting, interview and class notes. Use only the notes \
    provided. Mention which session (title and date) the answer comes from. If the notes don't contain \
    the answer, say so plainly. Be concise.
    """

    static func askPrompt(question: String, sessions: [Session]) -> String {
        var p = "<sessions>\n"
        for s in sessions {
            p += "<session title=\"\(s.title)\" date=\"\(s.date.formatted(date: .abbreviated, time: .shortened))\" type=\"\(s.kind.label)\">\n"
            if !s.summary.isEmpty { p += "Summary: \(s.summary)\n" }
            if !s.keyPoints.isEmpty { p += "Key points:\n" + s.keyPoints.map { "- \($0)" }.joined(separator: "\n") + "\n" }
            if !s.userNotes.isEmpty { p += "My notes:\n\(s.userNotes)\n" }
            if !s.enhancedNotes.isEmpty { p += "Notes:\n\(s.enhancedNotes)\n" }
            p += "Transcript:\n\(s.transcriptText)\n</session>\n"
        }
        return p + "</sessions>\n\n<question>\n\(question)\n</question>"
    }
}

struct NotesResult: Decodable {
    var title: String?
    var summary: String?
    var keyPoints: [String]?
    var actionItems: [String]?
    var notes: String?
    var flashcards: [Flashcard]?

    static let marker = "<<<META>>>"

    /// The Markdown notes: everything before the metadata marker (or a partial marker).
    static func notesPart(_ reply: String) -> String {
        var notes = reply.components(separatedBy: marker).first ?? reply
        // Hide a marker that is only partly streamed in, e.g. "<<<ME".
        if let lt = notes.range(of: "<<<", options: .backwards), marker.hasPrefix(String(notes[lt.lowerBound...])) {
            notes = String(notes[..<lt.lowerBound])
        }
        return notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func metaPart(_ reply: String) -> NotesResult? {
        guard let r = reply.range(of: marker) else { return nil }
        return parse(String(reply[r.upperBound...]))
    }

    /// Extracts the JSON object from a model reply (tolerates code fences or stray text).
    static func parse(_ text: String) -> NotesResult? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") else { return nil }
        return try? JSONDecoder().decode(NotesResult.self, from: Data(text[start...end].utf8))
    }
}
