//! Preferences live in settings.json next to the notes. API keys go to Windows Credential Manager.
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase", default)]
pub struct Settings {
    /// "anthropicAPI", "openAIAPI", "claudeCLI" or "codexCLI".
    pub provider: String,
    pub anthropic_model: String,
    pub openai_model: String,
    /// Quicker models for live Copilot answers.
    pub copilot_api_model: String,
    pub copilot_openai_model: String,
    pub copilot_cli_model: String,
    /// Claude Code model for notes; empty = its default.
    pub claude_cli_model: String,
    /// Optional full paths; empty = find them automatically.
    pub claude_path: String,
    pub codex_path: String,
    /// If the command-line app fails, try an API key.
    pub use_api_fallback: bool,
    /// Profile for the Copilot and practice interviews.
    pub resume_text: String,
    pub job_description: String,
    pub extra_context: String,
    pub overlay_opacity: f64,
    pub hide_from_screen_share: bool,
    pub auto_answer: bool,
    pub detect_calls: bool,
    /// Stop a forgotten recording after this many minutes with hardly any talking. 0 = never.
    pub auto_stop_minutes: u32,
    pub notify_when_ready: bool,
    pub check_updates: bool,
    pub colorful_labels: bool,
    /// "en" or "fr".
    pub language: String,
    pub capture_mic: bool,
    pub capture_call_audio: bool,
    /// Whisper model size: "base" (fast) or "small" (more accurate).
    pub whisper_model: String,
    /// "system", "light" or "dark".
    pub appearance: String,
    pub onboarding_done: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            provider: "anthropicAPI".into(),
            anthropic_model: "claude-opus-5-5".into(),
            openai_model: "gpt-5".into(),
            copilot_api_model: "claude-haiku-5-5".into(),
            copilot_openai_model: "gpt-5".into(),
            copilot_cli_model: "haiku".into(),
            claude_cli_model: String::new(),
            claude_path: String::new(),
            codex_path: String::new(),
            use_api_fallback: true,
            resume_text: String::new(),
            job_description: String::new(),
            extra_context: String::new(),
            overlay_opacity: 0.95,
            hide_from_screen_share: true,
            auto_answer: true,
            detect_calls: true,
            auto_stop_minutes: 15,
            notify_when_ready: true,
            check_updates: true,
            colorful_labels: false,
            language: "en".into(),
            capture_mic: true,
            capture_call_audio: true,
            whisper_model: "base".into(),
            appearance: "system".into(),
            onboarding_done: false,
        }
    }
}

fn file(dir: &Path) -> PathBuf { dir.join("settings.json") }

pub fn load(dir: &Path) -> Settings {
    std::fs::read_to_string(file(dir)).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default()
}

pub fn save(dir: &Path, s: &Settings) {
    let _ = std::fs::write(file(dir), serde_json::to_string_pretty(s).unwrap_or_default());
}

const SERVICE: &str = "app.hams.windows";

pub fn get_key(name: &str) -> String {
    keyring::Entry::new(SERVICE, name).ok().and_then(|e| e.get_password().ok()).unwrap_or_default()
}

pub fn set_key(name: &str, value: &str) -> Result<(), String> {
    let entry = keyring::Entry::new(SERVICE, name).map_err(|e| e.to_string())?;
    if value.is_empty() { let _ = entry.delete_credential(); Ok(()) } else { entry.set_password(value).map_err(|e| e.to_string()) }
}
