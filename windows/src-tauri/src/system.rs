//! Windows-level pieces: the Copilot overlay, the "call detected" prompt, the tray menu,
//! global hotkeys and call detection.
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::TrayIconBuilder;
use tauri::{AppHandle, Emitter, Manager, WebviewUrl, WebviewWindowBuilder};

pub fn show_main(app: &AppHandle) {
    if let Some(w) = app.get_webview_window("main") {
        let _ = w.show();
        let _ = w.unminimize();
        let _ = w.set_focus();
    }
}

// MARK: Copilot overlay: always on top, not in the taskbar, hidden from screen sharing.

pub fn show_overlay(app: &AppHandle) {
    let hide = app.state::<crate::AppState>().settings.lock().unwrap().hide_from_screen_share;
    if let Some(w) = app.get_webview_window("overlay") {
        let _ = w.set_content_protected(hide);
        let _ = w.show();
        return;
    }
    let (w, h) = (380.0, 300.0);
    let (mut x, mut y) = (200.0, 8.0);
    if let Ok(Some(m)) = app.primary_monitor() {
        let size = m.size().to_logical::<f64>(m.scale_factor());
        // Top centre, near the camera, so glancing at it looks natural.
        x = (size.width - w) / 2.0;
        y = 8.0;
    }
    let builder = WebviewWindowBuilder::new(app, "overlay", WebviewUrl::App("index.html#overlay".into()))
        .title("Hams Copilot")
        .inner_size(w, h)
        .min_inner_size(280.0, 160.0)
        .position(x, y)
        .always_on_top(true)
        .visible_on_all_workspaces(true)
        .decorations(false)
        .skip_taskbar(true)
        .focused(false)
        .resizable(true)
        .content_protected(hide);
    #[cfg(windows)]
    let builder = builder.transparent(true);
    let _ = builder.build();
}

pub fn hide_overlay(app: &AppHandle) {
    if let Some(w) = app.get_webview_window("overlay") { let _ = w.hide(); }
}

pub fn toggle_overlay(app: &AppHandle) {
    match app.get_webview_window("overlay") {
        Some(w) if w.is_visible().unwrap_or(false) => { let _ = w.hide(); }
        _ => show_overlay(app),
    }
}

pub fn apply_overlay_settings(app: &AppHandle) {
    let hide = app.state::<crate::AppState>().settings.lock().unwrap().hide_from_screen_share;
    if let Some(w) = app.get_webview_window("overlay") { let _ = w.set_content_protected(hide); }
}

// MARK: "Looks like you're on a call" and "Still recording?" prompts

pub fn close_prompt(app: &AppHandle) {
    if let Some(w) = app.get_webview_window("prompt") { let _ = w.destroy(); }
}

pub fn show_call_prompt(app: &AppHandle, app_name: &str) {
    if show_prompt(app, format!("index.html#prompt={}", app_name.replace(' ', "%20"))) {
        let app = app.clone();
        tauri::async_runtime::spawn(async move {
            tokio::time::sleep(std::time::Duration::from_secs(25)).await;
            // While recording, the prompt on screen would be "Still recording?"; leave that one.
            if app.state::<crate::AppState>().recording.lock().unwrap().is_none() { close_prompt(&app); }
        });
    }
}

/// Stays until it's answered, people talk again, or the recording stops.
pub fn show_quiet_prompt(app: &AppHandle, minutes: u32) {
    show_prompt(app, format!("index.html#prompt-quiet={minutes}"));
}

fn show_prompt(app: &AppHandle, url: String) -> bool {
    close_prompt(app);
    let (w, h) = (340.0, 104.0);
    let mut x = 900.0;
    if let Ok(Some(m)) = app.primary_monitor() {
        x = m.size().to_logical::<f64>(m.scale_factor()).width - w - 16.0;
    }
    WebviewWindowBuilder::new(app, "prompt", WebviewUrl::App(url.into()))
        .title("Hams")
        .inner_size(w, h)
        .position(x, 12.0)
        .always_on_top(true)
        .decorations(false)
        .skip_taskbar(true)
        .focused(false)
        .resizable(false)
        .content_protected(true)
        .build()
        .is_ok()
}

/// Checks every 3 s whether a call app started using the microphone.
pub fn start_call_detection(app: &AppHandle) {
    let app = app.clone();
    std::thread::spawn(move || {
        let mut was_active = false;
        loop {
            std::thread::sleep(std::time::Duration::from_secs(3));
            let st = app.state::<crate::AppState>();
            let enabled = st.settings.lock().unwrap().detect_calls;
            let recording = st.recording.lock().unwrap().is_some();
            if recording { was_active = true; continue; }
            let found = if enabled { call_app_using_mic() } else { None };
            if let Some(name) = &found {
                if !was_active { show_call_prompt(&app, name); }
            }
            was_active = found.is_some();
        }
    });
}

/// Windows records which apps are using the microphone right now (LastUsedTimeStop = 0).
#[cfg(windows)]
fn call_app_using_mic() -> Option<String> {
    use winreg::{enums::HKEY_CURRENT_USER, RegKey};
    let base = RegKey::predef(HKEY_CURRENT_USER)
        .open_subkey(r"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone").ok()?;
    let in_use = |k: &RegKey| k.get_value::<u64, _>("LastUsedTimeStop").ok() == Some(0);
    let mut names = Vec::new();
    for name in base.enum_keys().flatten() {
        let Ok(key) = base.open_subkey(&name) else { continue };
        if name == "NonPackaged" {
            for sub in key.enum_keys().flatten() {
                if key.open_subkey(&sub).is_ok_and(|k| in_use(&k)) { names.push(sub); }
            }
        } else if in_use(&key) { names.push(name); }
    }
    let apps = [("zoom", "Zoom"), ("teams", "Teams"), ("webex", "Webex"), ("slack", "Slack"), ("discord", "Discord"),
                ("whatsapp", "WhatsApp"), ("skype", "Skype"), ("chrome", "Chrome"), ("msedge", "Edge"),
                ("firefox", "Firefox"), ("brave", "Brave"), ("opera", "Opera")];
    names.iter().map(|n| n.to_lowercase()).filter(|n| !n.contains("hams"))
        .find_map(|n| apps.iter().find(|(k, _)| n.contains(k)).map(|(_, v)| v.to_string()))
}

#[cfg(not(windows))]
fn call_app_using_mic() -> Option<String> { None }

// MARK: Tray menu

pub fn build_tray(app: &AppHandle) -> tauri::Result<()> {
    let item = |id: &str, text: &str| MenuItem::with_id(app, id, text, true, None::<&str>);
    let menu = Menu::with_items(app, &[
        &item("open", "Open Hams")?,
        &item("new_note", "New note")?,
        &PredefinedMenuItem::separator(app)?,
        &item("record_class", "Record a class")?,
        &item("record_call", "Record a call")?,
        &item("copilot", "Start interview Copilot")?,
        &item("practice", "Practice an interview")?,
        &PredefinedMenuItem::separator(app)?,
        &item("overlay", "Show/hide Copilot (Alt+Shift+H)")?,
        &item("stop", "Stop recording")?,
        &PredefinedMenuItem::separator(app)?,
        &item("quit", "Quit Hams")?,
    ])?;
    TrayIconBuilder::with_id("hams")
        .icon(app.default_window_icon().cloned().expect("app icon"))
        .tooltip("Hams")
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_tray_icon_event(|tray, event| {
            if let tauri::tray::TrayIconEvent::Click { button: tauri::tray::MouseButton::Left, button_state: tauri::tray::MouseButtonState::Up, .. } = event {
                show_main(tray.app_handle());
            }
        })
        .on_menu_event(|app, event| {
            let id = event.id.as_ref();
            match id {
                "quit" => app.exit(0),
                "overlay" => toggle_overlay(app),
                "copilot" => { let _ = crate::start_copilot(app); }
                "stop" => { let _ = app.emit("tray", "stop"); }
                _ => { show_main(app); let _ = app.emit("tray", id); }
            }
        })
        .build(app)?;
    Ok(())
}

// MARK: Global hotkeys (work while another app is in front)

pub fn hotkeys_plugin() -> tauri::plugin::TauriPlugin<tauri::Wry> {
    use tauri_plugin_global_shortcut::{Code, Modifiers, Shortcut, ShortcutState};
    let answer = Shortcut::new(Some(Modifiers::ALT | Modifiers::SHIFT), Code::Space);
    let toggle = Shortcut::new(Some(Modifiers::ALT | Modifiers::SHIFT), Code::KeyH);
    let mark = Shortcut::new(Some(Modifiers::ALT | Modifiers::SHIFT), Code::KeyB);
    tauri_plugin_global_shortcut::Builder::new()
        .with_handler(move |app, shortcut, event| {
            if event.state != ShortcutState::Pressed { return; }
            if shortcut == &answer { crate::answer_now(app); }
            else if shortcut == &toggle { toggle_overlay(app); }
            else if shortcut == &mark { crate::bookmark_live(app); }
        })
        .build()
}

pub fn register_hotkeys(app: &AppHandle) {
    use tauri_plugin_global_shortcut::GlobalShortcutExt;
    for key in ["alt+shift+space", "alt+shift+h", "alt+shift+b"] {
        if let Err(e) = app.global_shortcut().register(key) { eprintln!("hotkey {key}: {e}"); }
    }
}
