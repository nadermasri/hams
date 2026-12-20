//! Talks to the AI the user picked. Every provider streams text back through `on_text`.
use crate::settings::{get_key, Settings};
use futures_util::StreamExt;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};

pub type Result<T> = std::result::Result<T, String>;

/// How hard the model thinks: Low for live Copilot answers, Medium for notes.
#[derive(Clone, Copy, PartialEq)]
pub enum Effort { Low, Medium }

/// `fast` uses the quicker Copilot model from Settings.
pub async fn stream(s: &Settings, system: &str, prompt: &str, effort: Effort, fast: bool, mut on_text: impl FnMut(&str) + Send) -> Result<String> {
    let mut out = String::new();
    let first = run(&s.provider, s, system, prompt, effort, fast, &mut |t: &str| { out.push_str(t); on_text(t); }).await;
    match first {
        Ok(()) => Ok(out),
        // A command-line app failed before writing anything: try an API key if allowed.
        Err(e) if out.is_empty() && fallback(s).is_some() => {
            let p = fallback(s).unwrap();
            run(p, s, system, prompt, effort, fast, &mut |t: &str| { out.push_str(t); on_text(t); }).await
                .map_err(|e2| format!("{e} (Then the API key failed too: {e2})"))?;
            Ok(out)
        }
        Err(e) => Err(e),
    }
}

fn fallback(s: &Settings) -> Option<&'static str> {
    if !s.use_api_fallback { return None; }
    let (a, o) = (!get_key("anthropicKey").is_empty(), !get_key("openAIKey").is_empty());
    match s.provider.as_str() {
        "claudeCLI" => if a { Some("anthropicAPI") } else if o { Some("openAIAPI") } else { None },
        "codexCLI" => if o { Some("openAIAPI") } else if a { Some("anthropicAPI") } else { None },
        _ => None,
    }
}

async fn run(provider: &str, s: &Settings, system: &str, prompt: &str, effort: Effort, fast: bool, push: &mut (dyn FnMut(&str) + Send)) -> Result<()> {
    match provider {
        "claudeCLI" => claude_cli(s, system, prompt, fast, push).await,
        "codexCLI" => codex_cli(s, system, prompt, push).await,
        "openAIAPI" => openai(s, system, prompt, fast, push).await,
        _ => anthropic_api(s, system, prompt, effort, fast, push).await,
    }
}

// MARK: Anthropic API (official Rust SDK)

async fn anthropic_api(s: &Settings, system: &str, prompt: &str, effort: Effort, fast: bool, push: &mut (dyn FnMut(&str) + Send)) -> Result<()> {
    use anthropic::types::beta::messages::{BetaEffortLevel, BetaFallbacksParam, BetaMessageParam, BetaOutputConfig, BetaThinkingConfigParam, MessageCreateParams};
    let key = get_key("anthropicKey");
    if key.is_empty() { return Err("No Anthropic API key yet. Add one in Settings.".into()); }
    let client = anthropic::Client::new(key).map_err(|e| e.to_string())?;
    let model = if fast { s.copilot_api_model.clone() } else { s.anthropic_model.clone() };
    let level = if effort == Effort::Low { BetaEffortLevel::Low } else { BetaEffortLevel::Medium };
    let mut params = MessageCreateParams::new(model.clone(), [BetaMessageParam::user(prompt.to_string())], if fast { 4000 } else { 64000 })
        .system(system.to_string())
        .thinking(BetaThinkingConfigParam::adaptive())
        .output_config(BetaOutputConfig::new().effort(level));
    // If the model declines, let the API answer with another model instead of failing.
    if ["claude-opus-5-5", "claude-sonnet-5-5", "claude-fable-5-2"].contains(&model.as_str()) {
        params = params.add_beta("server-side-fallback-2026-07-01").fallbacks(BetaFallbacksParam::Default);
    }
    let mut stream = client.beta().messages().create_stream(params).await.map_err(|e| e.to_string())?;
    while let Some(event) = stream.try_next().await.map_err(|e| e.to_string())? {
        if let Some(text) = event.text_delta() { push(text); }
    }
    Ok(())
}

// MARK: OpenAI API (no official Rust SDK, so plain HTTPS)

async fn openai(s: &Settings, system: &str, prompt: &str, fast: bool, push: &mut (dyn FnMut(&str) + Send)) -> Result<()> {
    let key = get_key("openAIKey");
    if key.is_empty() { return Err("No OpenAI API key yet. Add one in Settings.".into()); }
    let body = serde_json::json!({
        "model": if fast { &s.copilot_openai_model } else { &s.openai_model }, "stream": true,
        "messages": [{"role": "system", "content": system}, {"role": "user", "content": prompt}],
    });
    let resp = reqwest::Client::new().post("https://api.openai.com/v1/chat/completions")
        .bearer_auth(key).json(&body).send().await.map_err(|e| e.to_string())?;
    if !resp.status().is_success() {
        return Err(format!("OpenAI error {}: {}", resp.status(), resp.text().await.unwrap_or_default()));
    }
    let mut bytes = resp.bytes_stream();
    let mut buf = String::new();
    while let Some(chunk) = bytes.next().await {
        buf.push_str(&String::from_utf8_lossy(&chunk.map_err(|e| e.to_string())?));
        while let Some(i) = buf.find('\n') {
            let line = buf[..i].trim().to_string();
            buf.drain(..=i);
            let Some(data) = line.strip_prefix("data:") else { continue };
            if let Ok(v) = serde_json::from_str::<serde_json::Value>(data.trim()) {
                if let Some(t) = v["choices"][0]["delta"]["content"].as_str() { push(t); }
            }
        }
    }
    Ok(())
}

// MARK: Claude Code CLI (the user's own install and sign-in)

pub fn find_cli(name: &str, custom: &str) -> Option<std::path::PathBuf> {
    if !custom.is_empty() && std::path::Path::new(custom).exists() { return Some(custom.into()); }
    if let Ok(p) = which::which(name) { return Some(p); }
    let home = std::path::PathBuf::from(std::env::var_os("USERPROFILE").or_else(|| std::env::var_os("HOME"))?);
    let appdata = std::env::var_os("APPDATA").map(std::path::PathBuf::from).unwrap_or_default();
    [home.join(format!(".local/bin/{name}.exe")), home.join(format!(".local/bin/{name}")),
     appdata.join(format!("npm/{name}.cmd")), home.join(format!(".bun/bin/{name}.exe"))]
        .into_iter().find(|p| p.exists())
}

pub fn find_claude(s: &Settings) -> Option<std::path::PathBuf> { find_cli("claude", &s.claude_path) }
pub fn find_codex(s: &Settings) -> Option<std::path::PathBuf> { find_cli("codex", &s.codex_path) }

/// A private, empty folder the command-line apps run in, so they have nothing to look at.
fn work_dir() -> std::path::PathBuf {
    let d = std::env::temp_dir().join("hams-cli");
    std::fs::create_dir_all(&d).ok();
    d
}

fn command(exe: &std::path::Path) -> tokio::process::Command {
    // npm installs .cmd shims, which only run through cmd.exe.
    let mut cmd = if exe.extension().is_some_and(|e| e.eq_ignore_ascii_case("cmd")) {
        let mut c = tokio::process::Command::new("cmd");
        c.arg("/C").arg(exe);
        c
    } else { tokio::process::Command::new(exe) };
    cmd.current_dir(work_dir())
        .stdin(std::process::Stdio::piped()).stdout(std::process::Stdio::piped()).stderr(std::process::Stdio::piped())
        .kill_on_drop(true);
    #[cfg(windows)]
    cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW: no console window flashing up
    cmd
}

async fn claude_cli(s: &Settings, system: &str, prompt: &str, fast: bool, push: &mut (dyn FnMut(&str) + Send)) -> Result<()> {
    let exe = find_claude(s).ok_or("Claude Code isn't installed, or Hams can't find it. Install it, or add an API key instead.")?;
    let mut cmd = command(&exe);
    // No tools, no MCP servers, no settings files: Claude can only read this text and answer.
    cmd.args(["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
              "--tools", "", "--no-session-persistence", "--setting-sources", "", "--strict-mcp-config",
              "--system-prompt", system]);
    let model = if fast { &s.copilot_cli_model } else { &s.claude_cli_model };
    if !model.is_empty() { cmd.args(["--model", model]); }
    let mut child = cmd.spawn().map_err(|e| format!("Couldn't start Claude Code: {e}"))?;
    let mut stdin = child.stdin.take().unwrap();
    let input = prompt.to_string();
    tokio::spawn(async move { let _ = stdin.write_all(input.as_bytes()).await; });

    let mut lines = BufReader::new(child.stdout.take().unwrap()).lines();
    let (mut saw_text, mut error) = (false, None::<String>);
    while let Ok(Some(line)) = lines.next_line().await {
        let Ok(v) = serde_json::from_str::<serde_json::Value>(&line) else { continue };
        match v["type"].as_str() {
            Some("stream_event") => {
                let ev = &v["event"];
                if ev["type"] == "content_block_delta" && ev["delta"]["type"] == "text_delta" {
                    if let Some(t) = ev["delta"]["text"].as_str() { saw_text = true; push(t); }
                }
            }
            Some("assistant") => {
                let text: String = v["message"]["content"].as_array().into_iter().flatten()
                    .filter(|b| b["type"] == "text").filter_map(|b| b["text"].as_str()).collect();
                if v["message"]["model"] == "<synthetic>" { error = Some(text); }
                else if !saw_text && !text.is_empty() { saw_text = true; push(&text); }
            }
            Some("result") if v["is_error"].as_bool().unwrap_or(false) => {
                error = error.or_else(|| v["result"].as_str().map(String::from));
            }
            _ => {}
        }
    }
    let status = child.wait().await.map_err(|e| e.to_string())?;
    if let Some(e) = error {
        let low = e.to_lowercase();
        return Err(if low.contains("login") || low.contains("auth") {
            format!("Claude Code isn't signed in. Open a terminal, run `claude`, then type /login. ({e})")
        } else { e });
    }
    if !status.success() && !saw_text { return Err(format!("Claude Code stopped with {status}.")); }
    Ok(())
}

// MARK: Codex CLI (the user's own ChatGPT sign-in)

async fn codex_cli(s: &Settings, system: &str, prompt: &str, push: &mut (dyn FnMut(&str) + Send)) -> Result<()> {
    let exe = find_codex(s).ok_or("Codex isn't installed, or Hams can't find it. Install it, or add an API key instead.")?;
    let out = work_dir().join(format!("codex-{}.txt", uuid::Uuid::new_v4()));
    let out_s = out.to_string_lossy().to_string();
    let wd = work_dir().to_string_lossy().to_string();
    // Locked down: read-only sandbox, no shell tool (so no file access), no web search, no user config.
    let locked: Vec<&str> = vec!["exec", "--skip-git-repo-check", "--sandbox", "read-only", "--ignore-user-config",
        "--ephemeral", "--disable", "shell_tool", "-c", "web_search=disabled", "-C", &wd, "--color", "never",
        "--output-last-message", &out_s, "-"];
    let base: Vec<&str> = vec!["exec", "--skip-git-repo-check", "--sandbox", "read-only", "--color", "never",
        "--output-last-message", &out_s, "-"];
    let input = format!("{system}\n\n{prompt}");
    let mut last_err = String::new();
    for args in [locked, base] {
        let mut cmd = command(&exe);
        cmd.args(&args);
        let mut child = cmd.spawn().map_err(|e| format!("Couldn't start Codex: {e}"))?;
        let mut stdin = child.stdin.take().unwrap();
        let text = input.clone();
        tokio::spawn(async move { let _ = stdin.write_all(text.as_bytes()).await; });
        let res = child.wait_with_output().await.map_err(|e| e.to_string())?;
        if res.status.success() {
            let reply = std::fs::read_to_string(&out).unwrap_or_default();
            let _ = std::fs::remove_file(&out);
            if reply.trim().is_empty() { return Err("Codex returned nothing.".into()); }
            push(&reply);
            return Ok(());
        }
        last_err = String::from_utf8_lossy(&res.stderr).chars().take(400).collect();
        let low = last_err.to_lowercase();
        let unsupported = ["unexpected argument", "unrecognized", "unknown feature", "invalid value"].iter().any(|k| low.contains(k));
        if !unsupported { break; }
    }
    let low = last_err.to_lowercase();
    Err(if low.contains("login") || low.contains("auth") { format!("Codex isn't signed in. Run `codex login` in a terminal. ({last_err})") }
        else { format!("Codex failed: {last_err}") })
}
