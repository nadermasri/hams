//! Offline speech-to-text with Whisper (whisper.cpp). Audio never leaves the PC.
use crate::audio::{Source, RATE};
use std::path::{Path, PathBuf};
use whisper_rs::{FullParams, SamplingStrategy, WhisperContext, WhisperContextParameters};

pub fn model_path(dir: &Path, size: &str) -> PathBuf { dir.join("models").join(format!("ggml-{size}.bin")) }

pub fn model_url(size: &str) -> String {
    format!("https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-{size}.bin")
}

pub struct Transcriber { ctx: WhisperContext, language: String }

impl Transcriber {
    pub fn load(path: &Path, language: &str) -> Result<Self, String> {
        let ctx = WhisperContext::new_with_params(path, WhisperContextParameters::default())
            .map_err(|e| format!("Couldn't load the speech model: {e}"))?;
        Ok(Transcriber { ctx, language: if language.starts_with("fr") { "fr".into() } else { "en".into() } })
    }

    pub fn transcribe(&self, samples: &[f32]) -> String {
        let Ok(mut state) = self.ctx.create_state() else { return String::new() };
        let mut p = FullParams::new(SamplingStrategy::Greedy { best_of: 1 });
        p.set_language(Some(&self.language));
        p.set_print_progress(false);
        p.set_print_realtime(false);
        p.set_print_special(false);
        p.set_print_timestamps(false);
        p.set_no_context(true);
        p.set_suppress_blank(true);
        let threads = std::thread::available_parallelism().map(|n| n.get().min(8) as i32).unwrap_or(4);
        p.set_n_threads(threads);
        if state.full(p, samples).is_err() { return String::new(); }
        let text: String = state.as_iter().map(|s| s.to_string()).collect::<Vec<_>>().join(" ");
        clean(&text)
    }
}

/// Whisper sometimes "hears" captions in silence; drop those.
fn clean(text: &str) -> String {
    let t = text.trim();
    let lower = t.to_lowercase();
    let junk = ["[blank_audio]", "(silence)", "[silence]", "[music]", "(music)", "thank you.", "thanks for watching!", "merci.", "sous-titres"];
    if t.is_empty() || junk.iter().any(|j| lower == *j || lower.starts_with("[") && lower.ends_with("]")) { String::new() } else { t.to_string() }
}

fn rms(s: &[f32]) -> f32 { (s.iter().map(|x| x * x).sum::<f32>() / s.len().max(1) as f32).sqrt() }

/// Takes the next piece of speech from a source: up to 12 s, cut at a pause when there is one.
/// Returns None while there isn't enough audio yet. `flush` takes whatever is left.
pub fn next_chunk(src: &Source, flush: bool) -> Option<Vec<f32>> {
    let mut buf = src.samples.lock().ok()?;
    let n = buf.len();
    let (min, max, tail) = ((RATE * 3) as usize, (RATE * 12) as usize, (RATE as f32 * 0.6) as usize);
    let paused = n > min + tail && rms(&buf[n - tail..]) < 0.004;
    if !(flush && n > (RATE / 2) as usize || n >= max || paused) { return None; }
    let take = n.min(max);
    let chunk: Vec<f32> = buf.drain(..take).collect();
    // Skip chunks that are basically silence.
    if rms(&chunk) < 0.003 { return Some(Vec::new()); }
    Some(chunk)
}

#[cfg(test)]
mod tests {
    /// HAMS_TEST_WAV = a 16 kHz mono float WAV, HAMS_TEST_MODEL = a ggml model. Skipped when unset.
    #[test]
    fn transcribes_a_wav() {
        let (Ok(wav), Ok(model)) = (std::env::var("HAMS_TEST_WAV"), std::env::var("HAMS_TEST_MODEL")) else { return };
        let bytes = std::fs::read(wav).unwrap();
        let data = bytes.windows(4).position(|w| w == b"data").unwrap() + 8;
        let samples: Vec<f32> = bytes[data..].chunks_exact(4).map(|c| f32::from_le_bytes([c[0], c[1], c[2], c[3]])).collect();
        let t = super::Transcriber::load(std::path::Path::new(&model), "en").unwrap();
        let text = t.transcribe(&samples);
        println!("TRANSCRIPT: {text}");
        assert!(text.to_lowercase().contains("photosynthesis"), "got: {text}");
    }
}
