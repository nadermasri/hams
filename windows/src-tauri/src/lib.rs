//! Hams for Windows: the Rust side. The windows (React) call these commands and listen for events.
mod ai;
mod audio;
mod demo;
mod models;
mod prompts;
mod quiet;
mod settings;
mod store;
mod system;
mod transcribe;

use ai::Effort;
use models::{now, ChatMessage, Exchange, Kind, Segment, Session, Template};
use serde_json::json;
use settings::Settings;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use tauri::{AppHandle, Emitter, Manager, State};
use tauri_plugin_notification::NotificationExt;

pub struct Recording {
    session_id: String,
    mode: String,
    stop: Arc<AtomicBool>,
    /// Set when you answer "Keep recording".
    keep: Arc<AtomicBool>,
    worker: Option<std::thread::JoinHandle<()>>,
    started: std::time::Instant,
    offset: f64,
}

impl Recording {
    fn elapsed(&self) -> f64 { self.offset + self.started.elapsed().as_secs_f64() }
}

/// Live Copilot state: what the other side said since the last answer, and the answer in progress.
#[derive(Default)]
struct Copilot {
    pending: Vec<String>,
    heard_gen: u64,
    answer_task: Option<tauri::async_runtime::JoinHandle<()>>,
    question: String,
    answer: String,
    error: String,
    busy: bool,
}

struct Listener { stop: Arc<AtomicBool>, worker: std::thread::JoinHandle<String> }

pub struct AppState {
    dir: PathBuf,
    store: Arc<store::Store>,
    pub settings: Mutex<Settings>,
    pub recording: Mutex<Option<Recording>>,
    busy: Mutex<std::collections::HashSet<String>>,
    copilot: Mutex<Copilot>,
    practice: Mutex<Option<Listener>>,
    demo: bool,
    told_about_tray: AtomicBool,
}

type R<T> = Result<T, String>;

fn emit_session(app: &AppHandle, s: &Session) { let _ = app.emit("session-updated", s); }

fn blank_session(st: &AppState, kind: Kind, mode: &str, folder: String) -> Session {
    Session {
        id: uuid::Uuid::new_v4().to_string(),
        mode: mode.into(),
        date: now(),
        template: match kind { Kind::Call => Template::Meeting, Kind::Classroom => Template::Lecture, Kind::Interview => Template::Interview },
        kind,
        folder,
        language: st.settings.lock().unwrap().language.clone(),
        ..Default::default()
    }
}

// MARK: Notes

#[tauri::command]
fn list_sessions(st: State<AppState>) -> Vec<Session> { st.store.all() }

#[tauri::command]
fn new_session(st: State<AppState>, kind: Kind, folder: String) -> Session {
    let s = blank_session(&st, kind, "notes", folder);
    st.store.save(&s);
    s
}

/// Saves only what the user edits, so it never overwrites transcript lines that arrive meanwhile.
#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct NotePatch {
    title: Option<String>,
    user_notes: Option<String>,
    enhanced_notes: Option<String>,
    folder: Option<String>,
    kind: Option<Kind>,
    template: Option<Template>,
    language: Option<String>,
    clear_chat: Option<bool>,
}

#[tauri::command]
fn update_session(app: AppHandle, st: State<AppState>, id: String, patch: NotePatch) -> R<Session> {
    let mut s = st.store.get(&id).ok_or("Note not found.")?;
    if let Some(v) = patch.title { s.title = v; }
    if let Some(v) = patch.user_notes { s.user_notes = v; }
    if let Some(v) = patch.enhanced_notes { s.enhanced_notes = v; }
    if let Some(v) = patch.folder { s.folder = v; }
    if let Some(v) = patch.kind { s.kind = v; }
    if let Some(v) = patch.template { s.template = v; }
    if let Some(v) = patch.language { s.language = v; }
    if patch.clear_chat == Some(true) { s.chat.clear(); }
    st.store.save(&s);
    emit_session(&app, &s);
    Ok(s)
}

#[tauri::command]
fn trash_session(app: AppHandle, st: State<AppState>, id: String) {
    if st.recording.lock().unwrap().as_ref().is_some_and(|r| r.session_id == id) { stop_inner(&app); }
    if let Some(mut s) = st.store.get(&id) { s.deleted_at = Some(now()); st.store.save(&s); emit_session(&app, &s); }
}

#[tauri::command]
fn restore_session(app: AppHandle, st: State<AppState>, id: String) {
    if let Some(mut s) = st.store.get(&id) { s.deleted_at = None; st.store.save(&s); emit_session(&app, &s); }
}

#[tauri::command]
fn delete_session(st: State<AppState>, id: String) { st.store.delete(&id); }

#[tauri::command]
fn empty_trash(st: State<AppState>) {
    for s in st.store.all() { if s.deleted_at.is_some() { st.store.delete(&s.id); } }
}

/// Writes an export the user picked a place for (Markdown, Anki).
#[tauri::command]
fn write_text_file(path: String, text: String) -> R<()> { std::fs::write(path, text).map_err(|e| e.to_string()) }

// MARK: Settings and keys

#[tauri::command]
fn get_settings(st: State<AppState>) -> Settings { st.settings.lock().unwrap().clone() }

#[tauri::command]
fn save_settings(app: AppHandle, st: State<AppState>, settings: Settings) {
    if !st.demo { settings::save(&st.dir, &settings); }
    *st.settings.lock().unwrap() = settings.clone();
    system::apply_overlay_settings(&app);
    let _ = app.emit("settings-updated", &settings);
}

#[tauri::command]
fn set_api_key(name: String, value: String) -> R<()> { settings::set_key(&name, value.trim()) }

#[tauri::command]
fn setup_status(st: State<AppState>) -> serde_json::Value {
    let s = st.settings.lock().unwrap().clone();
    json!({
        "claudePath": ai::find_claude(&s).map(|p| p.to_string_lossy().to_string()),
        "codexPath": ai::find_codex(&s).map(|p| p.to_string_lossy().to_string()),
        "anthropicKey": !settings::get_key("anthropicKey").is_empty(),
        "openAIKey": !settings::get_key("openAIKey").is_empty(),
        "model": transcribe::model_path(&st.dir, &s.whisper_model).exists(),
        "modelSize": s.whisper_model,
        "loopback": cfg!(windows),
        "demo": st.demo,
        "version": env!("CARGO_PKG_VERSION"),
    })
}

#[tauri::command]
async fn test_ai(st: State<'_, AppState>) -> R<String> {
    let s = st.settings.lock().unwrap().clone();
    let started = std::time::Instant::now();
    let reply = ai::stream(&s, "Reply with exactly: OK", "Say OK.", Effort::Low, true, |_| {}).await?;
    Ok(format!("Connected in {:.1}s: {}", started.elapsed().as_secs_f32(), reply.trim()))
}

// MARK: AI notes, study guides, chat, ask

#[tauri::command]
async fn enhance(app: AppHandle, id: String) -> R<()> {
    let st = app.state::<AppState>();
    let s = st.store.get(&id).ok_or("Note not found.")?;
    let system = prompts::enhance_system(s.template, s.kind, &s.language);
    run_enhance(&app, &id, system, prompts::enhance_prompt(&s)).await
}

async fn run_enhance(app: &AppHandle, id: &str, system: String, prompt: String) -> R<()> {
    let st = app.state::<AppState>();
    if !st.busy.lock().unwrap().insert(id.to_string()) { return Ok(()); }
    let _ = app.emit("ai-busy", json!({"id": id, "busy": true}));
    let result = enhance_inner(app, id, &system, &prompt).await;
    st.busy.lock().unwrap().remove(id);
    let _ = app.emit("ai-busy", json!({"id": id, "busy": false}));
    match &result {
        Err(e) => if let Some(mut s) = st.store.get(id) { s.processing_error = e.clone(); st.store.save(&s); emit_session(app, &s); },
        Ok(()) => notify_ready(app, id),
    }
    result
}

async fn enhance_inner(app: &AppHandle, id: &str, system: &str, prompt: &str) -> R<()> {
    let st = app.state::<AppState>();
    let s = st.store.get(id).ok_or("Note not found.")?;
    if s.template != Template::StudyGuide && s.user_notes.trim().is_empty() && s.segments.is_empty() && s.exchanges.is_empty() {
        return Err("Nothing to write notes from yet.".into());
    }
    let settings = st.settings.lock().unwrap().clone();
    let mut reply = String::new();
    let mut last = std::time::Instant::now();
    let full = ai::stream(&settings, system, prompt, Effort::Medium, false, |t| {
        reply.push_str(t);
        if last.elapsed().as_millis() > 120 {
            last = std::time::Instant::now();
            let _ = app.emit("ai-notes", json!({"id": id, "text": prompts::notes_part(&reply)}));
        }
    }).await?;
    let mut s = st.store.get(id).ok_or("Note not found.")?;
    s.enhanced_notes = prompts::notes_part(&full);
    if let Some(m) = prompts::meta_part(&full) {
        if let Some(t) = m.title.filter(|t| !t.is_empty()) { if s.title.is_empty() { s.title = t; } }
        s.summary = m.summary.unwrap_or_default();
        s.key_points = m.key_points.unwrap_or_default();
        s.action_items = m.action_items.unwrap_or_default();
        if let Some(cards) = m.flashcards.filter(|c| !c.is_empty()) { s.flashcards = cards; }
    }
    s.processing_error.clear();
    st.store.save(&s);
    emit_session(app, &s);
    Ok(())
}

/// "Your notes are ready", only when you're looking at something else.
fn notify_ready(app: &AppHandle, id: &str) {
    let st = app.state::<AppState>();
    if !st.settings.lock().unwrap().notify_when_ready || st.demo { return; }
    let focused = app.get_webview_window("main").and_then(|w| w.is_focused().ok()).unwrap_or(false);
    if focused { return; }
    let Some(s) = st.store.get(id) else { return };
    let body = if s.flashcards.is_empty() { "Your notes are ready.".to_string() } else { format!("Your notes and {} flashcards are ready.", s.flashcards.len()) };
    let _ = app.notification().builder().title(if s.title.is_empty() { "Your notes" } else { &s.title }).body(body).show();
}

/// One study guide (with flashcards) from every note in a course folder.
#[tauri::command]
async fn study_guide(app: AppHandle, folder: String) -> R<String> {
    let st = app.state::<AppState>();
    let notes: Vec<Session> = st.store.all().into_iter()
        .filter(|s| s.folder == folder && s.deleted_at.is_none() && s.template != Template::StudyGuide).collect();
    if notes.is_empty() { return Err("This folder has no notes yet.".into()); }
    let mut guide = blank_session(&st, Kind::Classroom, "notes", folder.clone());
    guide.title = format!("{folder} — Study guide");
    guide.template = Template::StudyGuide;
    st.store.save(&guide);
    emit_session(&app, &guide);
    let (id, lang) = (guide.id.clone(), guide.language.clone());
    let app2 = app.clone();
    tauri::async_runtime::spawn(async move {
        let _ = run_enhance(&app2, &id, prompts::course_guide_system(&lang), prompts::course_guide_prompt(&folder, &notes)).await;
    });
    Ok(guide.id)
}

#[tauri::command]
async fn chat(app: AppHandle, st: State<'_, AppState>, id: String, text: String) -> R<()> {
    let mut s = st.store.get(&id).ok_or("Note not found.")?;
    s.chat.push(ChatMessage { from_user: true, text });
    s.chat.push(ChatMessage { from_user: false, text: String::new() });
    st.store.save(&s);
    emit_session(&app, &s);
    let settings = st.settings.lock().unwrap().clone();
    let mut asked = s.clone();
    asked.chat.pop();
    let mut reply = String::new();
    let result = ai::stream(&settings, prompts::NOTE_CHAT_SYSTEM, &prompts::note_chat_prompt(&asked), Effort::Medium, false, |t| {
        reply.push_str(t);
        let _ = app.emit("ai-chat", json!({"id": id, "text": reply}));
    }).await;
    let mut s = st.store.get(&id).ok_or("Note not found.")?;
    if let Some(last) = s.chat.last_mut() {
        last.text = match &result { Ok(r) => r.trim().to_string(), Err(e) => format!("⚠️ {e}") };
    }
    st.store.save(&s);
    emit_session(&app, &s);
    result.map(|_| ())
}

/// Ask a question across every saved note.
#[tauri::command]
async fn ask_notes(app: AppHandle, st: State<'_, AppState>, question: String) -> R<String> {
    let sessions: Vec<Session> = st.store.all().into_iter().filter(|s| s.deleted_at.is_none()).collect();
    if sessions.is_empty() { return Err("You don't have any notes yet.".into()); }
    let settings = st.settings.lock().unwrap().clone();
    let mut reply = String::new();
    ai::stream(&settings, prompts::ASK_SYSTEM, &prompts::ask_prompt(&question, &sessions), Effort::Medium, false, |t| {
        reply.push_str(t);
        let _ = app.emit("ai-ask", &reply);
    }).await
}

// MARK: Speech model

#[tauri::command]
async fn download_model(app: AppHandle, st: State<'_, AppState>) -> R<()> {
    use futures_util::StreamExt;
    use tokio::io::AsyncWriteExt;
    let size = st.settings.lock().unwrap().whisper_model.clone();
    let path = transcribe::model_path(&st.dir, &size);
    std::fs::create_dir_all(path.parent().unwrap()).map_err(|e| e.to_string())?;
    let resp = reqwest::get(transcribe::model_url(&size)).await.map_err(|e| e.to_string())?;
    if !resp.status().is_success() { return Err(format!("Download failed ({}).", resp.status())); }
    let total = resp.content_length().unwrap_or(0);
    let tmp = path.with_extension("part");
    let mut file = tokio::fs::File::create(&tmp).await.map_err(|e| e.to_string())?;
    let (mut done, mut stream) = (0u64, resp.bytes_stream());
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(|e| e.to_string())?;
        file.write_all(&chunk).await.map_err(|e| e.to_string())?;
        done += chunk.len() as u64;
        let _ = app.emit("model-progress", json!({"done": done, "total": total}));
    }
    file.flush().await.map_err(|e| e.to_string())?;
    tokio::fs::rename(&tmp, &path).await.map_err(|e| e.to_string())?;
    Ok(())
}

fn load_transcriber(app: &AppHandle, language: &str) -> R<transcribe::Transcriber> {
    let st = app.state::<AppState>();
    let size = st.settings.lock().unwrap().whisper_model.clone();
    let model = transcribe::model_path(&st.dir, &size);
    if !model.exists() { return Err("Download the speech model first (Home, or Settings).".into()); }
    transcribe::Transcriber::load(&model, language)
}

// MARK: Recording

/// `mic` / `call`: None = use Settings. Classes always use the microphone.
fn start_inner(app: &AppHandle, id: &str, mode: &str, mic: Option<bool>, call: Option<bool>) -> R<()> {
    stop_inner(app);
    let st = app.state::<AppState>();
    if st.practice.lock().unwrap().is_some() { return Err("Finish the practice interview first.".into()); }
    let settings = st.settings.lock().unwrap().clone();
    let session = st.store.get(id).ok_or("Note not found.")?;
    let transcriber = load_transcriber(app, &session.language)?;
    let use_mic = mic.unwrap_or(settings.capture_mic || session.kind == Kind::Classroom);
    let use_call = call.unwrap_or(settings.capture_call_audio) && cfg!(windows);
    let mut capture = audio::Capture::start(use_mic, use_call)?;
    let both = use_mic && use_call;
    let stop = Arc::new(AtomicBool::new(false));
    let (store, stop2, app2, id2, copilot) = (st.store.clone(), stop.clone(), app.clone(), id.to_string(), mode == "copilot");
    let keep = Arc::new(AtomicBool::new(false));
    let keep2 = keep.clone();
    let offset = session.duration; // resuming continues the clock
    *st.copilot.lock().unwrap() = Copilot::default();
    let worker = std::thread::spawn(move || {
        let started = std::time::Instant::now();
        let sources = [("Me", capture.mic.clone()), ("Them", capture.call.clone())];
        let mut heard = [0.0f64; 2];
        let mut watch = quiet::Watch::default();
        let mut typed = session.user_notes;
        let mut next_check = 0.0;
        let mut stopping_itself = false;
        loop {
            let stopping = stop2.load(Ordering::Relaxed);
            if stopping { capture.stop(); }
            let elapsed = offset + started.elapsed().as_secs_f64();
            let _ = app2.emit("levels", json!({"id": id2, "mic": sources[0].1.level(), "call": sources[1].1.level(), "elapsed": elapsed}));
            let mut worked = false;
            for (i, (speaker, src)) in sources.iter().enumerate() {
                while let Some(chunk) = transcribe::next_chunk(src, stopping) {
                    let start = offset + heard[i];
                    heard[i] += chunk.len() as f64 / audio::RATE as f64;
                    worked = true;
                    if chunk.is_empty() { continue; }
                    let text = transcriber.transcribe(&chunk);
                    if text.is_empty() { continue; }
                    watch.heard(started.elapsed().as_secs_f64(), &text);
                    let Some(mut s) = store.get(&id2) else { break };
                    // With speakers on, the mic also hears the call: keep the "Them" copy, drop the echo.
                    let recent = |sp: &str, s: &Session| s.segments.iter().any(|g| g.speaker == sp && (start - g.time).abs() < 15.0 && prompts::similar(&g.text, &text));
                    if both && *speaker == "Me" && recent("Them", &s) { continue; }
                    if both && *speaker == "Them" {
                        s.segments.retain(|g| !(g.speaker == "Me" && (start - g.time).abs() < 15.0 && prompts::similar(&g.text, &text)));
                    }
                    s.segments.push(Segment { speaker: speaker.to_string(), text: text.clone(), time: start.min(elapsed) });
                    s.segments.sort_by(|a, b| a.time.total_cmp(&b.time));
                    s.duration = elapsed;
                    store.save(&s);
                    let _ = app2.emit("session-updated", &s);
                    if copilot && *speaker == "Them" { copilot_heard(&app2, text); }
                    if !stopping { break; }
                }
            }
            if stopping { break; }
            let now = started.elapsed().as_secs_f64();
            if keep2.swap(false, Ordering::Relaxed) { watch.keep(now); system::close_prompt(&app2); }
            if now >= next_check && !stopping_itself {
                next_check = now + 5.0;
                let minutes = app2.state::<AppState>().settings.lock().unwrap().auto_stop_minutes;
                // Typing notes counts as being there, even in a silent room.
                let notes = store.get(&id2).map(|s| s.user_notes).unwrap_or_default();
                let action = if notes != typed { typed = notes; watch.keep(now) } else { watch.check(now, minutes) };
                match action {
                    quiet::Action::None => {}
                    quiet::Action::Ask => system::show_quiet_prompt(&app2, minutes),
                    quiet::Action::Dismiss => system::close_prompt(&app2),
                    quiet::Action::Stop => {
                        stopping_itself = true;
                        let _ = app2.notification().builder().title("Hams stopped recording")
                            .body(format!("Almost nothing was said for {minutes} minutes. Everything before that is saved.")).show();
                        // Stopping waits for this thread to end, so it has to run on another one.
                        let app3 = app2.clone();
                        tauri::async_runtime::spawn(async move { let _ = stop_recording(app3).await; });
                    }
                }
            }
            if !worked { std::thread::sleep(std::time::Duration::from_millis(150)); }
        }
        if watch.asking() { system::close_prompt(&app2); }
        if let Some(mut s) = store.get(&id2) {
            s.duration = offset + started.elapsed().as_secs_f64();
            store.save(&s);
            let _ = app2.emit("session-updated", &s);
        }
        let _ = app2.emit("recording-stopped", json!({"id": id2}));
    });
    *st.recording.lock().unwrap() = Some(Recording {
        session_id: id.to_string(), mode: mode.to_string(), stop, keep, worker: Some(worker), started: std::time::Instant::now(), offset,
    });
    let _ = app.emit("recording-started", json!({"id": id, "mode": mode}));
    Ok(())
}

#[tauri::command]
fn start_recording(app: AppHandle, id: String, mic: Option<bool>, call: Option<bool>) -> R<()> {
    let mode = app.state::<AppState>().store.get(&id).map(|s| s.mode).unwrap_or_default();
    let mode = if mode == "copilot" { "copilot" } else { "notes" };
    start_inner(&app, &id, mode, mic, call)?;
    if mode == "copilot" { system::show_overlay(&app); }
    Ok(())
}

fn stop_inner(app: &AppHandle) -> Option<String> {
    let st = app.state::<AppState>();
    let mut rec = st.recording.lock().unwrap().take()?;
    rec.stop.store(true, Ordering::Relaxed);
    if let Some(w) = rec.worker.take() { let _ = w.join(); }
    Some(rec.session_id)
}

/// Stops recording, then writes the notes.
#[tauri::command]
async fn stop_recording(app: AppHandle) -> R<()> {
    let Some(id) = stop_inner(&app) else { return Ok(()) };
    enhance(app, id).await
}

/// From the "Still recording?" prompt.
#[tauri::command]
fn keep_recording(st: State<AppState>) {
    if let Some(r) = st.recording.lock().unwrap().as_ref() { r.keep.store(true, Ordering::Relaxed); }
}

#[tauri::command]
fn recording_info(st: State<AppState>) -> Option<serde_json::Value> {
    st.recording.lock().unwrap().as_ref().map(|r| json!({"id": r.session_id, "mode": r.mode, "elapsed": r.elapsed()}))
}

/// Drops a "★ 12:34" line into the live note (button or Alt+Shift+B), so the AI pays extra attention there.
pub fn bookmark_live(app: &AppHandle) {
    let st = app.state::<AppState>();
    let Some((id, t)) = st.recording.lock().unwrap().as_ref().map(|r| (r.session_id.clone(), r.elapsed())) else { return };
    if let Some(mut s) = st.store.get(&id) {
        let sep = if s.user_notes.is_empty() || s.user_notes.ends_with('\n') { "" } else { "\n" };
        s.user_notes = format!("{}{sep}★ {} ", s.user_notes, models::timestamp(t));
        st.store.save(&s);
        emit_session(app, &s);
    }
}

#[tauri::command]
fn bookmark(app: AppHandle) { bookmark_live(&app); }

// MARK: Copilot

/// Starts an interview note in Copilot mode and shows the overlay.
pub fn start_copilot(app: &AppHandle) -> R<Session> {
    let st = app.state::<AppState>();
    let s = blank_session(&st, Kind::Interview, "copilot", String::new());
    st.store.save(&s);
    emit_session(app, &s);
    system::show_overlay(app);
    if let Err(e) = start_inner(app, &s.id, "copilot", None, None) {
        let mut c = st.copilot.lock().unwrap();
        c.error = e.clone();
        let _ = app.emit("copilot", copilot_json(&c));
        drop(c);
        st.store.delete(&s.id);
        return Err(e);
    }
    Ok(s)
}

#[tauri::command]
fn start_copilot_cmd(app: AppHandle) -> R<Session> { start_copilot(&app) }

fn copilot_json(c: &Copilot) -> serde_json::Value {
    json!({"question": c.question, "answer": c.answer, "error": c.error, "busy": c.busy})
}

#[tauri::command]
fn copilot_state(app: AppHandle) -> serde_json::Value {
    let st = app.state::<AppState>();
    let mut v = copilot_json(&st.copilot.lock().unwrap());
    let rec = st.recording.lock().unwrap().as_ref().map(|r| (r.session_id.clone(), r.mode.clone()));
    v["running"] = json!(rec.as_ref().is_some_and(|r| r.1 == "copilot"));
    v["exchanges"] = json!(rec.and_then(|r| st.store.get(&r.0)).map(|s| s.exchanges).unwrap_or_default());
    v
}

fn copilot_heard(app: &AppHandle, text: String) {
    let st = app.state::<AppState>();
    let _ = app.emit("copilot-heard", &text);
    let (combined, seq) = {
        let mut c = st.copilot.lock().unwrap();
        c.pending.push(text);
        c.heard_gen += 1;
        (c.pending.join(" "), c.heard_gen)
    };
    if !st.settings.lock().unwrap().auto_answer || !prompts::is_question(&combined) { return; }
    let app = app.clone();
    tauri::async_runtime::spawn(async move {
        tokio::time::sleep(std::time::Duration::from_millis(1600)).await; // let the interviewer finish
        let current = app.state::<AppState>().copilot.lock().unwrap().heard_gen;
        if current == seq { answer_now(&app); }
    });
}

/// Answers whatever the other side said since the last answer (Alt+Shift+Space).
pub fn answer_now(app: &AppHandle) {
    let st = app.state::<AppState>();
    let live = st.recording.lock().unwrap().as_ref().filter(|r| r.mode == "copilot").map(|r| r.session_id.clone());
    let Some(id) = live else { return };
    let mut q = std::mem::take(&mut st.copilot.lock().unwrap().pending).join(" ");
    if q.trim().is_empty() {
        q = st.store.get(&id).and_then(|s| s.segments.iter().rev().find(|g| g.speaker == "Them").map(|g| g.text.clone())).unwrap_or_default();
    }
    if !q.trim().is_empty() { copilot_ask(app.clone(), q); }
}

#[tauri::command]
fn answer_now_cmd(app: AppHandle) { answer_now(&app); }

/// A question typed in the overlay, or picked up from the call.
#[tauri::command]
fn copilot_ask(app: AppHandle, question: String) {
    let q = question.trim().to_string();
    if q.is_empty() { return; }
    let st = app.state::<AppState>();
    let settings = st.settings.lock().unwrap().clone();
    let rec = st.recording.lock().unwrap().as_ref().map(|r| (r.session_id.clone(), r.elapsed()));
    let recent = rec.as_ref().and_then(|r| st.store.get(&r.0)).map(|s| {
        let n = s.segments.len().saturating_sub(16);
        s.segments[n..].iter().map(|g| format!("[{}] {}: {}", models::timestamp(g.time), g.speaker, g.text)).collect::<Vec<_>>().join("\n")
    }).unwrap_or_default();
    system::show_overlay(&app);
    let mut c = st.copilot.lock().unwrap();
    if let Some(t) = c.answer_task.take() { t.abort(); }
    c.question = q.clone(); c.answer.clear(); c.error.clear(); c.busy = true;
    let _ = app.emit("copilot", copilot_json(&c));
    let app2 = app.clone();
    c.answer_task = Some(tauri::async_runtime::spawn(async move {
        let system = prompts::copilot_system(&settings.language);
        let prompt = prompts::copilot_prompt(&q, &recent, &settings);
        let result = ai::stream(&settings, &system, &prompt, Effort::Low, true, |t| {
            let st = app2.state::<AppState>();
            let mut c = st.copilot.lock().unwrap();
            c.answer.push_str(t);
            let _ = app2.emit("copilot", copilot_json(&c));
        }).await;
        let st = app2.state::<AppState>();
        let mut c = st.copilot.lock().unwrap();
        c.busy = false;
        match result {
            Ok(answer) => {
                if let Some((id, t)) = &rec {
                    if let Some(mut s) = st.store.get(id) {
                        s.exchanges.push(Exchange { question: q.clone(), answer, time: *t });
                        st.store.save(&s);
                        emit_session(&app2, &s);
                    }
                }
            }
            Err(e) => c.error = e,
        }
        let _ = app2.emit("copilot", copilot_json(&c));
    }));
}

#[tauri::command]
fn overlay_visibility(app: AppHandle, show: bool) { if show { system::show_overlay(&app) } else { system::hide_overlay(&app) } }

#[tauri::command]
fn close_prompt(app: AppHandle) { system::close_prompt(&app); }

/// From the "call detected" prompt: record the call as a note.
#[tauri::command]
fn record_detected_call(app: AppHandle) -> R<()> {
    close_prompt(app.clone());
    system::show_main(&app);
    let _ = app.emit("tray", "record_call");
    Ok(())
}

// MARK: Practice interview

#[tauri::command]
async fn practice_question(st: State<'_, AppState>, style: String, asked: Vec<String>) -> R<String> {
    let s = st.settings.lock().unwrap().clone();
    let q = ai::stream(&s, &prompts::practice_question_system(&s.language), &prompts::practice_question_prompt(&style, &asked, &s), Effort::Low, true, |_| {}).await?;
    Ok(q.trim().trim_matches(|c| c == '"' || c == '“' || c == '”').to_string())
}

/// Listens to the microphone and transcribes the spoken answer; text arrives as "practice-text".
#[tauri::command]
fn practice_listen_start(app: AppHandle) -> R<()> {
    let st = app.state::<AppState>();
    if st.recording.lock().unwrap().is_some() { return Err("Stop the current recording first.".into()); }
    if let Some(old) = st.practice.lock().unwrap().take() { old.stop.store(true, Ordering::Relaxed); let _ = old.worker.join(); }
    let lang = st.settings.lock().unwrap().language.clone();
    let transcriber = load_transcriber(&app, &lang)?;
    let mut capture = audio::Capture::start(true, false)?;
    let stop = Arc::new(AtomicBool::new(false));
    let (stop2, app2) = (stop.clone(), app.clone());
    let worker = std::thread::spawn(move || {
        let mut text = String::new();
        loop {
            let stopping = stop2.load(Ordering::Relaxed);
            if stopping { capture.stop(); }
            let _ = app2.emit("levels", json!({"id": "practice", "mic": capture.mic.level(), "call": 0, "elapsed": 0}));
            let mut worked = false;
            while let Some(chunk) = transcribe::next_chunk(&capture.mic, stopping) {
                worked = true;
                if chunk.is_empty() { continue; }
                let t = transcriber.transcribe(&chunk);
                if t.is_empty() { continue; }
                if !text.is_empty() { text.push(' '); }
                text.push_str(&t);
                let _ = app2.emit("practice-text", &text);
                if !stopping { break; }
            }
            if stopping { break; }
            if !worked { std::thread::sleep(std::time::Duration::from_millis(150)); }
        }
        text
    });
    *st.practice.lock().unwrap() = Some(Listener { stop, worker });
    Ok(())
}

#[tauri::command]
async fn practice_listen_stop(st: State<'_, AppState>) -> R<String> {
    let Some(l) = st.practice.lock().unwrap().take() else { return Ok(String::new()) };
    l.stop.store(true, Ordering::Relaxed);
    tauri::async_runtime::spawn_blocking(move || l.worker.join().unwrap_or_default()).await.map_err(|e| e.to_string())
}

#[tauri::command]
async fn practice_feedback(app: AppHandle, st: State<'_, AppState>, question: String, answer: String) -> R<String> {
    let s = st.settings.lock().unwrap().clone();
    let mut reply = String::new();
    ai::stream(&s, &prompts::practice_feedback_system(&s.language), &prompts::practice_feedback_prompt(&question, &answer, &s), Effort::Medium, false, |t| {
        reply.push_str(t);
        let _ = app.emit("ai-practice", &reply);
    }).await
}

#[derive(serde::Deserialize)]
struct Round { question: String, answer: String, feedback: String }

/// Saves a finished practice as an Interview note.
#[tauri::command]
fn practice_save(app: AppHandle, st: State<AppState>, style: String, rounds: Vec<Round>) -> Option<Session> {
    let answered: Vec<&Round> = rounds.iter().filter(|r| !r.answer.is_empty()).collect();
    if answered.is_empty() { return None; }
    let mut s = blank_session(&st, Kind::Interview, "copilot", String::new());
    let label = match style.as_str() { "behavioral" => "Behavioral", "technical" => "Technical", _ => "Mixed" };
    s.title = format!("Practice interview · {label}");
    s.exchanges = answered.iter().map(|r| Exchange { question: r.question.clone(), answer: format!("**My answer:** {}\n\n{}", r.answer, r.feedback), time: 0.0 }).collect();
    s.segments = answered.iter().enumerate().flat_map(|(i, r)| [
        Segment { speaker: "Them".into(), text: r.question.clone(), time: i as f64 * 60.0 },
        Segment { speaker: "Me".into(), text: r.answer.clone(), time: i as f64 * 60.0 + 5.0 },
    ]).collect();
    s.enhanced_notes = answered.iter().map(|r| format!("## {}\n\n**My answer:** {}\n\n{}", r.question, r.answer, r.feedback)).collect::<Vec<_>>().join("\n\n");
    st.store.save(&s);
    emit_session(&app, &s);
    Some(s)
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let demo = std::env::args().any(|a| a == "--demo");
    tauri::Builder::default()
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_process::init())
        .plugin(tauri_plugin_autostart::init(tauri_plugin_autostart::MacosLauncher::LaunchAgent, Some(vec!["--background"])))
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(system::hotkeys_plugin())
        .setup(move |app| {
            let dir = if demo {
                let d = std::env::temp_dir().join("HamsDemo");
                let _ = std::fs::remove_dir_all(&d);
                d
            } else { app.path().app_data_dir().expect("no app data folder") };
            let store = store::Store::open(&dir).expect("couldn't open the notes database");
            if demo {
                demo::seed(&store);
                // The demo shares the real speech model so it can still record.
                let real = app.path().app_data_dir().expect("no app data folder").join("models");
                if real.exists() { let _ = std::fs::create_dir_all(&dir); let _ = copy_dir_link(&real, &dir.join("models")); }
            }
            let mut s = settings::load(&if demo { app.path().app_data_dir().unwrap() } else { dir.clone() });
            if demo { s.onboarding_done = true; s.appearance = "light".into(); }
            app.manage(AppState {
                settings: Mutex::new(s),
                dir,
                store: Arc::new(store),
                recording: Mutex::new(None),
                busy: Mutex::new(Default::default()),
                copilot: Mutex::new(Copilot::default()),
                practice: Mutex::new(None),
                demo,
                told_about_tray: AtomicBool::new(false),
            });
            system::build_tray(app.handle())?;
            if std::env::args().any(|a| a == "--background") {
                if let Some(w) = app.get_webview_window("main") { let _ = w.hide(); }
            }
            system::register_hotkeys(app.handle());
            system::start_call_detection(app.handle());
            Ok(())
        })
        .on_window_event(|window, event| {
            // Closing the main window keeps Hams in the tray, like the Mac menu bar app.
            if let tauri::WindowEvent::CloseRequested { api, .. } = event {
                if window.label() == "main" {
                    api.prevent_close();
                    let _ = window.hide();
                    let app = window.app_handle();
                    let st = app.state::<AppState>();
                    if !st.told_about_tray.swap(true, Ordering::Relaxed) {
                        let _ = app.notification().builder().title("Hams is still running")
                            .body("It's in the tray, by the clock. Right-click it to quit.").show();
                    }
                }
            }
        })
        .invoke_handler(tauri::generate_handler![
            list_sessions, new_session, update_session, trash_session, restore_session, delete_session, empty_trash, write_text_file,
            get_settings, save_settings, set_api_key, setup_status, test_ai,
            enhance, study_guide, chat, ask_notes, download_model,
            start_recording, stop_recording, keep_recording, recording_info, bookmark,
            start_copilot_cmd, copilot_state, answer_now_cmd, copilot_ask, overlay_visibility, close_prompt, record_detected_call,
            practice_question, practice_listen_start, practice_listen_stop, practice_feedback, practice_save
        ])
        .run(tauri::generate_context!())
        .expect("error while running Hams");
}

/// Points the demo's models folder at the real one (copy if links aren't allowed).
fn copy_dir_link(from: &std::path::Path, to: &std::path::Path) -> std::io::Result<()> {
    std::fs::create_dir_all(to)?;
    for e in std::fs::read_dir(from)? {
        let e = e?;
        let dest = to.join(e.file_name());
        if std::fs::hard_link(e.path(), &dest).is_err() { std::fs::copy(e.path(), &dest)?; }
    }
    Ok(())
}
