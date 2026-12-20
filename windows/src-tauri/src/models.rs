//! The data Hams keeps: one `Session` per note (a class, call or interview).
use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize, Clone, Copy, PartialEq, Eq, Debug, Default)]
#[serde(rename_all = "camelCase")]
pub enum Kind { Call, #[default] Classroom, Interview }

#[derive(Serialize, Deserialize, Clone, Copy, PartialEq, Eq, Debug, Default)]
#[serde(rename_all = "camelCase")]
pub enum Template { #[default] Auto, Lecture, Meeting, OneOnOne, Interview, StudyGuide }

impl Template {
    pub fn outline(self) -> &'static str {
        match self {
            Template::Auto => "Pick the best structure for the content (a lecture, meeting, interview, etc.).",
            Template::Lecture => "## Overview, then one ## section per topic covered (definitions in **bold**, examples, formulas), then ## Things the instructor emphasized (exams, deadlines, \"this will be on the test\"), then ## Questions to review.",
            Template::Meeting => "## Summary, ## Discussion (one ### per topic), ## Decisions, ## Action items (as \"- [ ] owner: task\"), ## Open questions.",
            Template::OneOnOne => "## Updates, ## Feedback, ## Blockers, ## Next steps (as \"- [ ] task\").",
            Template::Interview => "## Role & company, ## Questions asked (each with a one-line note on how I answered), ## What they're looking for, ## Follow-ups (as \"- [ ] task\").",
            Template::StudyGuide => "## Key concepts (term — definition), ## Explanations by topic, ## Worked examples, ## Common mistakes, ## Self-test questions.",
        }
    }
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct Segment { pub speaker: String, pub text: String, pub time: f64 }

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct Flashcard { pub question: String, pub answer: String }

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct ChatMessage { pub from_user: bool, pub text: String }

/// One Copilot answer during an interview.
#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct Exchange { pub question: String, pub answer: String, pub time: f64 }

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct Session {
    /// "notes" or "copilot".
    pub mode: String,
    pub exchanges: Vec<Exchange>,
    pub id: String,
    pub title: String,
    /// Seconds since 1970.
    pub date: f64,
    pub duration: f64,
    pub kind: Kind,
    pub template: Template,
    pub language: String,
    pub folder: String,
    pub user_notes: String,
    pub enhanced_notes: String,
    pub summary: String,
    pub key_points: Vec<String>,
    pub action_items: Vec<String>,
    pub flashcards: Vec<Flashcard>,
    pub segments: Vec<Segment>,
    pub chat: Vec<ChatMessage>,
    pub processing_error: String,
    /// Set when the note is in the Trash.
    pub deleted_at: Option<f64>,
}

impl Session {
    pub fn transcript_text(&self) -> String {
        self.segments.iter()
            .map(|s| format!("[{}] {}: {}", timestamp(s.time), s.speaker, s.text))
            .collect::<Vec<_>>().join("\n")
    }
}

impl Kind {
    pub fn label(self) -> &'static str { match self { Kind::Call => "Call", Kind::Classroom => "Class", Kind::Interview => "Interview" } }
}

pub fn date_label(t: f64) -> String {
    // Days since 1970 → y-m-d (civil-from-days), good enough for prompts.
    let days = (t / 86400.0).floor() as i64;
    let z = days + 719468;
    let era = z.div_euclid(146097);
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + if m <= 2 { 1 } else { 0 };
    format!("{y}-{m:02}-{d:02}")
}

pub fn timestamp(t: f64) -> String {
    let t = t.max(0.0) as u64;
    if t >= 3600 { format!("{}:{:02}:{:02}", t / 3600, t / 60 % 60, t % 60) } else { format!("{}:{:02}", t / 60, t % 60) }
}

pub fn now() -> f64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs_f64()).unwrap_or(0.0)
}
