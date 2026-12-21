import Foundation
import SwiftData

enum HamsMode: String, Codable, CaseIterable, Identifiable {
    case notes, copilot
    var id: String { rawValue }
    var label: String { self == .notes ? "Notes" : "Copilot" }
}

enum SessionKind: String, Codable, CaseIterable, Identifiable {
    case call, classroom, interview
    var id: String { rawValue }
    var label: String {
        switch self {
        case .call: "Call"
        case .classroom: "Class"
        case .interview: "Interview"
        }
    }
}

enum Speaker: String, Codable {
    case me = "Me", them = "Them"
}

struct Segment: Codable, Hashable, Identifiable {
    var id = UUID()
    var speaker: Speaker
    var text: String
    /// Seconds since session start.
    var time: TimeInterval
}

struct Flashcard: Codable, Hashable, Identifiable {
    var id = UUID()
    var question: String
    var answer: String

    enum CodingKeys: String, CodingKey { case question, answer }
    init(question: String, answer: String) { self.question = question; self.answer = answer }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        question = try c.decode(String.self, forKey: .question)
        answer = try c.decode(String.self, forKey: .answer)
    }
}

/// Shapes how AI-enhanced notes are structured.
enum NoteTemplate: String, Codable, CaseIterable, Identifiable {
    case auto, lecture, meeting, oneOnOne, interview, studyGuide
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: "Auto"
        case .lecture: "Lecture"
        case .meeting: "Meeting"
        case .oneOnOne: "1:1"
        case .interview: "Interview"
        case .studyGuide: "Study guide"
        }
    }
    var icon: String {
        switch self {
        case .auto: "wand.and.stars"
        case .lecture: "graduationcap"
        case .meeting: "person.3"
        case .oneOnOne: "person.2"
        case .interview: "briefcase"
        case .studyGuide: "book"
        }
    }
    /// Section outline the AI follows.
    var outline: String {
        switch self {
        case .auto: "Pick the best structure for the content (a lecture, meeting, interview, etc.)."
        case .lecture: "## Overview, then one ## section per topic covered (definitions in **bold**, examples, formulas), then ## Things the instructor emphasized (exams, deadlines, \"this will be on the test\"), then ## Questions to review."
        case .meeting: "## Summary, ## Discussion (one ### per topic), ## Decisions, ## Action items (as \"- [ ] owner: task\"), ## Open questions."
        case .oneOnOne: "## Updates, ## Feedback, ## Blockers, ## Next steps (as \"- [ ] task\")."
        case .interview: "## Role & company, ## Questions asked (each with a one-line note on how I answered), ## What they're looking for, ## Follow-ups (as \"- [ ] task\")."
        case .studyGuide: "## Key concepts (term — definition), ## Explanations by topic, ## Worked examples, ## Common mistakes, ## Self-test questions."
        }
    }
    static func defaultFor(_ kind: SessionKind) -> NoteTemplate {
        switch kind {
        case .call: .meeting
        case .classroom: .lecture
        case .interview: .interview
        }
    }
}

struct ChatMessage: Codable, Hashable, Identifiable {
    var id = UUID()
    var fromUser: Bool
    var text: String
}

struct CopilotExchange: Codable, Hashable, Identifiable {
    var id = UUID()
    var question: String
    var answer: String
    var time: TimeInterval
}

@Model
final class Session {
    var id: UUID = UUID()
    var title: String = "Untitled session"
    var date: Date = Date()
    var duration: TimeInterval = 0
    var modeRaw: String = HamsMode.notes.rawValue
    var kindRaw: String = SessionKind.call.rawValue
    var language: String = "en-US"

    var segmentsData: Data = Data()
    var exchangesData: Data = Data()
    var flashcardsData: Data = Data()

    var summary: String = ""
    var keyPoints: [String] = []
    var actionItems: [String] = []
    var studyNotes: String = ""
    var processingError: String = ""

    /// What the user typed during the session (rough notes).
    var userNotes: String = ""
    /// AI notes: the user's notes expanded with the transcript, in Markdown.
    var enhancedNotes: String = ""
    /// Folder / course name ("" = none).
    var folder: String = ""
    /// Set when the note is moved to the Trash; nil for normal notes.
    var deletedAt: Date? = nil
    var templateRaw: String = NoteTemplate.auto.rawValue
    var chatData: Data = Data()

    init(mode: HamsMode, kind: SessionKind, language: String) {
        self.modeRaw = mode.rawValue
        self.kindRaw = kind.rawValue
        self.language = language
        self.templateRaw = NoteTemplate.defaultFor(kind).rawValue
    }

    /// True once the note has been deleted. Reading any other property then crashes the app
    /// (SwiftData aborts), so check this first in code that can outlive the note.
    var isGone: Bool { isDeleted || modelContext == nil }

    var mode: HamsMode { HamsMode(rawValue: modeRaw) ?? .notes }
    var kind: SessionKind {
        get { SessionKind(rawValue: kindRaw) ?? .call }
        set { kindRaw = newValue.rawValue }
    }
    var template: NoteTemplate {
        get { NoteTemplate(rawValue: templateRaw) ?? .auto }
        set { templateRaw = newValue.rawValue }
    }
    var chat: [ChatMessage] {
        get { (try? JSONDecoder().decode([ChatMessage].self, from: chatData)) ?? [] }
        set { chatData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var segments: [Segment] {
        get { (try? JSONDecoder().decode([Segment].self, from: segmentsData)) ?? [] }
        set { segmentsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
    var exchanges: [CopilotExchange] {
        get { (try? JSONDecoder().decode([CopilotExchange].self, from: exchangesData)) ?? [] }
        set { exchangesData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
    var flashcards: [Flashcard] {
        get { (try? JSONDecoder().decode([Flashcard].self, from: flashcardsData)) ?? [] }
        set { flashcardsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var transcriptText: String { Session.format(segments) }

    static func format(_ segments: [Segment]) -> String {
        segments.map { "[\(timestamp($0.time))] \($0.speaker.rawValue): \($0.text)" }.joined(separator: "\n")
    }

    static func timestamp(_ t: TimeInterval) -> String {
        let s = Int(t)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
                         : String(format: "%02d:%02d", s / 60, s % 60)
    }

    var markdown: String {
        var md = "# \(title)\n\n_\(date.formatted(date: .long, time: .shortened)) · \(kind.label) · \(Session.timestamp(duration))_\n\n"
        if !enhancedNotes.isEmpty { md += "\(enhancedNotes)\n\n" }
        else if !userNotes.isEmpty { md += "## My notes\n\n\(userNotes)\n\n" }
        if !summary.isEmpty && enhancedNotes.isEmpty { md += "## Summary\n\n\(summary)\n\n" }
        if !keyPoints.isEmpty { md += "## Key points\n\n" + keyPoints.map { "- \($0)" }.joined(separator: "\n") + "\n\n" }
        if !actionItems.isEmpty { md += "## Action items\n\n" + actionItems.map { "- [ ] \($0)" }.joined(separator: "\n") + "\n\n" }
        if !studyNotes.isEmpty { md += "## Study notes\n\n\(studyNotes)\n\n" }
        if !flashcards.isEmpty { md += "## Flashcards\n\n" + flashcards.map { "**Q:** \($0.question)  \n**A:** \($0.answer)" }.joined(separator: "\n\n") + "\n\n" }
        if !exchanges.isEmpty { md += "## Copilot answers\n\n" + exchanges.map { "**\($0.question)**\n\n\($0.answer)" }.joined(separator: "\n\n") + "\n\n" }
        md += "## Transcript\n\n```\n\(transcriptText)\n```\n"
        return md
    }
}
