//! The same instructions the Mac app gives the AI, so notes look the same on both.
use crate::models::{date_label, Kind, Session, Template};
use crate::settings::Settings;

pub const META_MARKER: &str = "<<<META>>>";

pub fn language_name(id: &str) -> &'static str { if id.starts_with("fr") { "French" } else { "English" } }

pub fn enhance_system(template: Template, kind: Kind, language: &str) -> String {
    let wants_cards = kind == Kind::Classroom || matches!(template, Template::Lecture | Template::StudyGuide);
    format!(
"You are Hams, a note-taking assistant. You get the user's own rough notes (typed live, often terse) and an automatic transcript (the user is \"Me\", others are \"Them\"). Write the notes the user would have written with unlimited time.

Rules for \"notes\" (Markdown):
- The user's notes are the skeleton: keep every point they wrote, in their order and wording where possible, and expand each with detail from the transcript.
- Add important points from the transcript the user missed.
- Structure: {outline}
- Use headings (##, ###), bullet lists, **bold** for key terms. No preamble, no title heading.
- If there is no transcript, work from the user's notes alone and don't mention the missing transcript.
- Never invent facts that are not in the notes or transcript. The transcript comes from speech recognition and may contain errors; fix obvious ones silently.

Output format: first write the notes in Markdown (no code fence). Then, on its own line, write exactly {META_MARKER} followed by one JSON object with exactly these keys:
{{\"title\": string (max 8 words), \"summary\": string (2-4 sentences), \"keyPoints\": [string], \"actionItems\": [string], \"flashcards\": [{{\"question\": string, \"answer\": string}}]}}
{cards}
Lines starting with ★ and a time are bookmarks the user set during the session: give the transcript around that time extra attention and make sure it appears in the notes.
Only include action items that were actually said. Write in {lang}.",
        outline = template.outline(),
        cards = if wants_cards { "Write 6-12 flashcards testing the key ideas." } else { "Set \"flashcards\" to []." },
        lang = language_name(language),
    )
}

pub fn enhance_prompt(s: &Session) -> String {
    let mut p = String::new();
    if !s.folder.is_empty() { p += &format!("<course_or_folder>{}</course_or_folder>\n", s.folder); }
    if !s.title.is_empty() { p += &format!("<title>{}</title>\n", s.title); }
    let notes = if s.user_notes.is_empty() { "(none)".to_string() } else { s.user_notes.clone() };
    let tr = s.transcript_text();
    p += &format!("<my_notes>\n{notes}\n</my_notes>\n\n<transcript>\n{}\n</transcript>\n",
                  if tr.is_empty() { "(no transcript)".to_string() } else { tr });
    if !s.exchanges.is_empty() {
        p += "\n<questions_answered>\n";
        p += &s.exchanges.iter().map(|e| format!("- {}", e.question)).collect::<Vec<_>>().join("\n");
        p += "\n</questions_answered>\n";
    }
    p + "\nWrite the JSON for this session."
}

pub const NOTE_CHAT_SYSTEM: &str = "You answer questions about one of the user's notes (a class, call or interview). Use the notes and transcript provided; you may add general knowledge to explain a concept, but say when something wasn't in the session. Be concise and use Markdown.";

pub fn note_chat_prompt(s: &Session) -> String {
    let mut p = format!("<note title=\"{}\">\n", s.title);
    if !s.user_notes.is_empty() { p += &format!("<my_notes>\n{}\n</my_notes>\n", s.user_notes); }
    if !s.enhanced_notes.is_empty() { p += &format!("<enhanced_notes>\n{}\n</enhanced_notes>\n", s.enhanced_notes); }
    p += &format!("<transcript>\n{}\n</transcript>\n</note>\n\n<conversation>\n", s.transcript_text());
    p += &s.chat.iter().map(|m| format!("{}{}", if m.from_user { "User: " } else { "Hams: " }, m.text))
        .collect::<Vec<_>>().join("\n\n");
    p + "\n</conversation>\n\nReply to the user's last message."
}

#[derive(serde::Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct NotesMeta {
    pub title: Option<String>,
    pub summary: Option<String>,
    pub key_points: Option<Vec<String>>,
    pub action_items: Option<Vec<String>>,
    pub flashcards: Option<Vec<crate::models::Flashcard>>,
}

/// The Markdown part of a reply: everything before the marker (hiding a half-streamed marker).
pub fn notes_part(reply: &str) -> String {
    let mut notes = reply.split(META_MARKER).next().unwrap_or(reply).to_string();
    if let Some(i) = notes.rfind("<<<") {
        if META_MARKER.starts_with(&notes[i..]) { notes.truncate(i); }
    }
    notes.trim().to_string()
}

pub fn meta_part(reply: &str) -> Option<NotesMeta> {
    let rest = reply.split_once(META_MARKER)?.1;
    let (a, b) = (rest.find('{')?, rest.rfind('}')?);
    serde_json::from_str(&rest[a..=b]).ok()
}

// MARK: Copilot

pub fn copilot_system(language: &str) -> String {
    format!("You are Hams, a discreet real-time interview copilot. The user is in a live interview and glances at your answer while speaking. Write what the user could say, in the first person, as 3-5 short bullet points (each under 15 words), most important first. No preamble, no headings, no closing remarks. Base answers on the user's resume and notes when relevant; never invent employers, degrees or numbers that aren't in them. If the question is technical, give the key idea and one concrete example. Answer in {} unless the question is in another language.", language_name(language))
}

fn profile(s: &Settings, with_notes: bool) -> String {
    let mut p = String::new();
    if !s.resume_text.is_empty() { p += &format!("<resume>\n{}\n</resume>\n\n", s.resume_text); }
    if !s.job_description.is_empty() { p += &format!("<job_description>\n{}\n</job_description>\n\n", s.job_description); }
    if with_notes && !s.extra_context.is_empty() { p += &format!("<my_notes>\n{}\n</my_notes>\n\n", s.extra_context); }
    p
}

pub fn copilot_prompt(question: &str, recent: &str, s: &Settings) -> String {
    let mut p = profile(s, true);
    if !recent.is_empty() { p += &format!("<recent_conversation>\n{recent}\n</recent_conversation>\n\n"); }
    p + &format!("<question>\n{question}\n</question>\n\nGive me the bullet points to answer this question.")
}

// MARK: Course study guide

pub fn course_guide_system(language: &str) -> String {
    format!("You are Hams. You get several class notes from one course, oldest first. Write a single study guide for the whole course so far: {} Group by topic across classes (not class by class), merge duplicates, and mark anything the instructor said would be on an exam with \"⚠️ Exam\". Use headings, bullets and **bold** key terms. Never invent facts that aren't in the notes.

Output format: first write the guide in Markdown (no code fence). Then, on its own line, write exactly {META_MARKER} followed by one JSON object with exactly these keys:
{{\"title\": string, \"summary\": string (2-4 sentences), \"keyPoints\": [string], \"actionItems\": [string], \"flashcards\": [{{\"question\": string, \"answer\": string}}]}}
Write 15-30 flashcards covering the whole course. Write in {}.", Template::StudyGuide.outline(), language_name(language))
}

pub fn course_guide_prompt(folder: &str, sessions: &[Session]) -> String {
    let mut p = format!("<course>{folder}</course>\n");
    let mut budget: i64 = 500_000;
    let mut list: Vec<&Session> = sessions.iter().collect();
    list.sort_by(|a, b| a.date.total_cmp(&b.date));
    for s in list {
        let body = if !s.enhanced_notes.is_empty() { s.enhanced_notes.clone() } else { format!("{}\n{}", s.user_notes, s.transcript_text()) };
        if body.len() as i64 >= budget { break; }
        budget -= body.len() as i64;
        p += &format!("<class title=\"{}\" date=\"{}\">\n{body}\n</class>\n", s.title, date_label(s.date));
    }
    p + "\nWrite the course study guide."
}

// MARK: Ask your notes

pub const ASK_SYSTEM: &str = "You answer questions about the user's saved meeting, interview and class notes. Use only the notes provided. Mention which session (title and date) the answer comes from. If the notes don't contain the answer, say so plainly. Be concise.";

pub fn ask_prompt(question: &str, sessions: &[Session]) -> String {
    let mut p = String::from("<sessions>\n");
    let mut budget: i64 = 600_000;
    for s in sessions {
        let mut b = format!("<session title=\"{}\" date=\"{}\" type=\"{}\">\n", s.title, date_label(s.date), s.kind.label());
        if !s.summary.is_empty() { b += &format!("Summary: {}\n", s.summary); }
        if !s.key_points.is_empty() { b += &format!("Key points:\n{}\n", s.key_points.iter().map(|k| format!("- {k}")).collect::<Vec<_>>().join("\n")); }
        if !s.user_notes.is_empty() { b += &format!("My notes:\n{}\n", s.user_notes); }
        if !s.enhanced_notes.is_empty() { b += &format!("Notes:\n{}\n", s.enhanced_notes); }
        b += &format!("Transcript:\n{}\n</session>\n", s.transcript_text());
        if b.len() as i64 > budget { continue; }
        budget -= b.len() as i64;
        p += &b;
    }
    p + &format!("</sessions>\n\n<question>\n{question}\n</question>")
}

// MARK: Practice interview

pub fn practice_question_system(language: &str) -> String {
    format!("You are a realistic, friendly interviewer. Ask exactly one interview question and nothing else: no greeting, no numbering, no quotes. Tailor it to the role and the candidate's resume when provided. Don't repeat earlier questions. Ask in {}.", language_name(language))
}

pub fn practice_question_prompt(style: &str, asked: &[String], s: &Settings) -> String {
    let mut p = profile(s, false);
    if !asked.is_empty() { p += &format!("<already_asked>\n{}\n</already_asked>\n", asked.iter().map(|q| format!("- {q}")).collect::<Vec<_>>().join("\n")); }
    let kind = match style {
        "behavioral" => "a behavioral question (past experience, teamwork, conflict, impact)",
        "technical" => "a technical question that fits the role",
        _ => if asked.len() % 2 == 0 { "a behavioral question" } else { "a technical or role-specific question" },
    };
    p + &format!("\nAsk {kind}.")
}

pub fn practice_feedback_system(language: &str) -> String {
    format!("You are an interview coach. Judge the candidate's spoken answer (transcribed automatically, so ignore filler words and small transcription errors). Reply in Markdown, briefly:
**Score: N/10**
**What worked:** 1-2 bullets
**Improve:** 2-3 concrete bullets (structure such as STAR, specifics, numbers, length)
**Stronger answer:** 3-5 bullets the candidate could say, using only facts from their answer and resume.
If the answer is empty, say so and give the stronger answer anyway. Write in {}.", language_name(language))
}

pub fn practice_feedback_prompt(question: &str, answer: &str, s: &Settings) -> String {
    profile(s, false) + &format!("<question>\n{question}\n</question>\n<my_answer>\n{}\n</my_answer>", if answer.is_empty() { "(no answer)" } else { answer })
}

// MARK: Question detection (for auto-answer)

const STARTERS: &[&str] = &[
    "what", "why", "how", "when", "where", "who", "which", "can you", "could you", "would you",
    "tell me", "describe", "walk me through", "explain", "give me an example", "have you", "do you",
    "did you", "are you", "is there", "talk about", "what about", "how about", "i'd like to hear",
    "i'm curious", "share", "elaborate", "imagine", "suppose", "let's say", "why should", "where do you see",
    "qu'est-ce", "quoi", "pourquoi", "comment", "quand", "où", "qui", "quel", "quelle", "quels", "quelles",
    "pouvez-vous", "peux-tu", "pourriez-vous", "parlez-moi", "parle-moi", "décrivez", "expliquez",
    "avez-vous", "est-ce que", "êtes-vous", "donnez-moi", "racontez-moi", "imaginez", "selon vous",
    "qu'est-ce qui", "en quoi", "combien",
];

pub fn is_question(text: &str) -> bool {
    let t = text.trim().to_lowercase();
    if t.split_whitespace().count() < 3 { return false; }
    let tail: String = t.chars().rev().take(160).collect();
    if tail.contains('?') { return true; }
    let mut last = t.split(|c| c == '.' || c == '!').filter(|x| !x.trim().is_empty()).last().unwrap_or(&t).trim().to_string();
    // Spoken questions often open with a filler word: "So tell me…", "Okay, why…".
    const FILLERS: &[&str] = &["so", "okay", "ok", "and", "well", "alright", "right", "great", "now", "um", "uh", "alors", "donc", "bon", "et", "bien"];
    loop {
        let first = last.split(|c: char| c.is_whitespace() || c == ',').next().unwrap_or("").to_string();
        if first.is_empty() || !FILLERS.contains(&first.as_str()) { break; }
        last = last[first.len()..].trim_start_matches(|c: char| c.is_whitespace() || c == ',').to_string();
    }
    STARTERS.iter().any(|s| last.starts_with(s))
}

/// True when two transcripts are mostly the same words (the mic hearing the speakers).
pub fn similar(a: &str, b: &str) -> bool {
    let words = |s: &str| s.to_lowercase().split(|c: char| !c.is_alphanumeric()).filter(|w| !w.is_empty()).map(String::from).collect::<std::collections::HashSet<_>>();
    let (x, y) = (words(a), words(b));
    if x.len() < 3 || y.len() < 3 { return x == y && !x.is_empty(); }
    x.intersection(&y).count() as f64 / x.len().min(y.len()) as f64 >= 0.6
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn detects_questions() {
        assert!(is_question("So tell me about a project you're proud of"));
        assert!(is_question("Great. Why do you want to work here?"));
        assert!(is_question("Parlez-moi de votre dernier stage"));
        assert!(!is_question("Thanks for joining today."));
        assert!(!is_question("Okay"));
    }
    #[test]
    fn matches_echo() {
        assert!(similar("Why do you want to work here at Acme", "why do you want to work at acme"));
        assert!(!similar("Why do you want to work here", "I built a compiler last summer"));
    }
    #[test]
    fn parses_notes_and_meta() {
        let r = "## Hi\n- a\n<<<META>>>\n{\"title\":\"T\",\"summary\":\"S\",\"keyPoints\":[\"k\"],\"actionItems\":[],\"flashcards\":[{\"question\":\"q\",\"answer\":\"a\"}]}";
        assert_eq!(notes_part(r), "## Hi\n- a");
        assert_eq!(notes_part("## Hi\n<<<ME"), "## Hi");
        let m = meta_part(r).unwrap();
        assert_eq!(m.title.as_deref(), Some("T"));
        assert_eq!(m.flashcards.unwrap().len(), 1);
    }
}
