import { useEffect, useState } from "react";
import { enable, disable, isEnabled } from "@tauri-apps/plugin-autostart";
import { api, Provider, Settings, SetupStatus } from "./api";

type Tab = "ai" | "profile" | "recording" | "copilot" | "general";

export default function SettingsDialog({ settings, onClose, onChange, onCheckUpdates }: {
  settings: Settings; onClose: () => void; onChange: (s: Settings) => void; onCheckUpdates: () => Promise<string>;
}) {
  const [s, setS] = useState(settings);
  const [tab, setTab] = useState<Tab>("ai");
  const [status, setStatus] = useState<SetupStatus | null>(null);
  const [anthropicKey, setAnthropicKey] = useState("");
  const [openAIKey, setOpenAIKey] = useState("");
  const [test, setTest] = useState("");
  const [testing, setTesting] = useState(false);
  const [login, setLogin] = useState(false);
  const [update, setUpdate] = useState("");

  useEffect(() => { api.setup().then(setStatus); isEnabled().then(setLogin).catch(() => {}); }, []);

  async function save(next = s) {
    if (anthropicKey) await api.setKey("anthropicKey", anthropicKey);
    if (openAIKey) await api.setKey("openAIKey", openAIKey);
    setAnthropicKey(""); setOpenAIKey("");
    await api.saveSettings(next);
    onChange(next);
    setStatus(await api.setup());
  }

  async function runTest() {
    setTesting(true); setTest("");
    try { await save(); setTest("✓ " + await api.testAI()); } catch (e) { setTest("✗ " + String(e)); }
    setTesting(false);
  }

  const set = <K extends keyof Settings>(k: K, v: Settings[K]) => setS({ ...s, [k]: v });
  const usesCLI = s.provider === "claudeCLI" || s.provider === "codexCLI";
  const tabs: [Tab, string][] = [["ai", "AI"], ["profile", "Profile"], ["recording", "Recording"], ["copilot", "Copilot"], ["general", "General"]];

  return (
    <div className="overlay" onClick={onClose}>
      <div className="dialog settings" onClick={(e) => e.stopPropagation()}>
        <h2>Settings</h2>
        <div className="tabs" style={{ padding: "0 0 14px" }}>
          {tabs.map(([t, l]) => <button key={t} className={"tab" + (tab === t ? " on" : "")} onClick={() => setTab(t)}>{l}</button>)}
        </div>

        {tab === "ai" && <>
          <div className="field">
            <label>Use</label>
            <div className="seg-ctl">
              {([["anthropicAPI", "Claude API key"], ["openAIAPI", "OpenAI API key"], ["claudeCLI", "Claude Code"], ["codexCLI", "Codex"]] as [Provider, string][]).map(([v, l]) => (
                <button key={v} className={s.provider === v ? "on" : ""} onClick={() => set("provider", v)}>{l}</button>
              ))}
            </div>
            <small>Hams works with Claude or ChatGPT using your own account. Notes are only sent to the AI you pick, when you ask for notes, chat or Copilot answers.</small>
          </div>

          {usesCLI && <div className="field">
            <label>{s.provider === "claudeCLI" ? "Claude Code" : "Codex"}</label>
            <small>{s.provider === "claudeCLI"
              ? (status?.claudePath ? `Found: ${status.claudePath}` : "Not found. Install Claude Code and sign in with `claude`, or set its path.")
              : (status?.codexPath ? `Found: ${status.codexPath}` : "Not found. Install Codex and run `codex login`, or set its path.")}</small>
            {s.provider === "claudeCLI"
              ? <input type="text" placeholder="Path to claude.exe (optional)" value={s.claudePath} onChange={(e) => set("claudePath", e.target.value)} />
              : <input type="text" placeholder="Path to codex (optional)" value={s.codexPath} onChange={(e) => set("codexPath", e.target.value)} />}
            {s.provider === "claudeCLI" && <div className="two">
              <input type="text" placeholder="Model for notes (default)" value={s.claudeCliModel} onChange={(e) => set("claudeCliModel", e.target.value)} />
              <input type="text" placeholder="Copilot model (haiku)" value={s.copilotCliModel} onChange={(e) => set("copilotCliModel", e.target.value)} />
            </div>}
            <small>{s.provider === "claudeCLI" ? "Hams runs it with no tools, so it can only read the note text and answer."
              : "Hams runs it read-only with its shell turned off, so it can only read the note text and answer."} Check that your plan's terms allow use in other apps; an API key is the safer choice.</small>
            <label style={{ fontWeight: 400 }}><input type="checkbox" checked={s.useApiFallback} onChange={(e) => set("useApiFallback", e.target.checked)} /> If it fails, use an API key below</label>
          </div>}

          <div className="field">
            <label>Anthropic API key {status?.anthropicKey && <span className="ok">· saved</span>}</label>
            <input type="password" placeholder={status?.anthropicKey ? "Paste a new key to replace it" : "sk-ant-…"} value={anthropicKey} onChange={(e) => setAnthropicKey(e.target.value)} />
            <div className="two">
              <select value={s.anthropicModel} onChange={(e) => set("anthropicModel", e.target.value)} title="Model for notes">
                <option value="claude-opus-5-5">Notes: Claude Opus 5.5 (best)</option>
                <option value="claude-sonnet-5-5">Notes: Claude Sonnet 5.5</option>
                <option value="claude-haiku-5-5">Notes: Claude Haiku 5.5</option>
              </select>
              <select value={s.copilotApiModel} onChange={(e) => set("copilotApiModel", e.target.value)} title="Model for live Copilot answers">
                <option value="claude-haiku-5-5">Copilot: Claude Haiku 5.5 (fastest)</option>
                <option value="claude-sonnet-5-5">Copilot: Claude Sonnet 5.5</option>
              </select>
            </div>
            <small>Create one at console.anthropic.com → API keys. Keys are kept in Windows Credential Manager.</small>
          </div>
          <div className="field">
            <label>OpenAI API key {status?.openAIKey && <span className="ok">· saved</span>}</label>
            <input type="password" placeholder={status?.openAIKey ? "Paste a new key to replace it" : "sk-…"} value={openAIKey} onChange={(e) => setOpenAIKey(e.target.value)} />
            <div className="two">
              <input type="text" title="Model for notes" value={s.openaiModel} onChange={(e) => set("openaiModel", e.target.value)} />
              <input type="text" title="Model for Copilot" value={s.copilotOpenaiModel} onChange={(e) => set("copilotOpenaiModel", e.target.value)} />
            </div>
          </div>
          <div className="field">
            <button className="btn" style={{ alignSelf: "flex-start" }} disabled={testing} onClick={runTest}>{testing ? "Testing…" : "Test connection"}</button>
            {test && <small style={{ color: test.startsWith("✓") ? "var(--accent)" : "var(--danger)" }}>{test}</small>}
          </div>
        </>}

        {tab === "profile" && <>
          <p style={{ color: "var(--muted)", marginTop: 0 }}>Used by the Copilot and practice interviews to tailor answers. It stays on this PC and is only sent with those requests.</p>
          <div className="field"><label>Resume</label>
            <textarea rows={6} value={s.resumeText} placeholder="Paste your resume as text" onChange={(e) => set("resumeText", e.target.value)} /></div>
          <div className="field"><label>Job description</label>
            <textarea rows={4} value={s.jobDescription} onChange={(e) => set("jobDescription", e.target.value)} /></div>
          <div className="field"><label>Other notes (talking points, class materials…)</label>
            <textarea rows={3} value={s.extraContext} onChange={(e) => set("extraContext", e.target.value)} /></div>
        </>}

        {tab === "recording" && <>
          <div className="field">
            <label>Capture</label>
            <label className="plain"><input type="checkbox" checked={s.captureMic} onChange={(e) => set("captureMic", e.target.checked)} /> My microphone ("Me")</label>
            <label className="plain"><input type="checkbox" checked={s.captureCallAudio} onChange={(e) => set("captureCallAudio", e.target.checked)} /> Call audio: whatever the PC plays ("Them")</label>
            <small>Classes always use the microphone. Tell people when you're recording.</small>
          </div>
          <div className="field">
            <label className="plain"><input type="checkbox" checked={s.detectCalls} onChange={(e) => set("detectCalls", e.target.checked)} /> Offer to take notes when a call starts (Zoom, Teams, Meet in a browser…)</label>
            <label className="plain"><input type="checkbox" checked={s.notifyWhenReady} onChange={(e) => set("notifyWhenReady", e.target.checked)} /> Notify me when notes are ready</label>
          </div>
          <div className="field">
            <label>Stop recording when nobody talks</label>
            <select value={s.autoStopMinutes} onChange={(e) => set("autoStopMinutes", Number(e.target.value))}>
              {[5, 10, 15, 30, 60].map((m) => <option key={m} value={m}>After {m} minutes</option>)}
              <option value={0}>Never</option>
            </select>
            <small>Hams asks first, and keeps going if you answer or people talk again.</small>
          </div>
          <div className="field">
            <label>Speech model</label>
            <select value={s.whisperModel} onChange={(e) => set("whisperModel", e.target.value as Settings["whisperModel"])}>
              <option value="base">Fast (base, 140 MB)</option>
              <option value="small">More accurate (small, 470 MB, needs a recent PC)</option>
            </select>
            {status && !status.model && <small>Not downloaded yet. Download it from Home after saving.</small>}
          </div>
          <div className="field">
            <label>Language</label>
            <select value={s.language} onChange={(e) => set("language", e.target.value)}>
              <option value="en">English</option><option value="fr">Français</option>
            </select>
          </div>
        </>}

        {tab === "copilot" && <>
          <div className="field">
            <label className="plain"><input type="checkbox" checked={s.autoAnswer} onChange={(e) => set("autoAnswer", e.target.checked)} /> Answer automatically when a question is detected</label>
            <label className="plain"><input type="checkbox" checked={s.hideFromScreenShare} onChange={(e) => set("hideFromScreenShare", e.target.checked)} /> Hide the Copilot window from screen sharing and recordings</label>
          </div>
          <div className="field"><label>Opacity: {Math.round(s.overlayOpacity * 100)}%</label>
            <input type="range" min={0.35} max={1} step={0.05} value={s.overlayOpacity} onChange={(e) => set("overlayOpacity", Number(e.target.value))} /></div>
          <div className="field">
            <label>Shortcuts (work in any app)</label>
            <small><b>Alt+Shift+Space</b> answer what was just said · <b>Alt+Shift+H</b> show or hide · <b>Alt+Shift+B</b> mark this moment</small>
          </div>
        </>}

        {tab === "general" && <>
          <div className="field">
            <label>Appearance</label>
            <div className="seg-ctl">
              {(["system", "light", "dark"] as const).map((v) => (
                <button key={v} className={s.appearance === v ? "on" : ""} onClick={() => set("appearance", v)}>{v[0].toUpperCase() + v.slice(1)}</button>
              ))}
            </div>
            <label className="plain"><input type="checkbox" checked={s.colorfulLabels} onChange={(e) => set("colorfulLabels", e.target.checked)} /> Colourful folders and note types</label>
          </div>
          <div className="field">
            <label className="plain"><input type="checkbox" checked={login} onChange={async (e) => {
              const on = e.target.checked; setLogin(on);
              try { on ? await enable() : await disable(); } catch { setLogin(!on); }
            }} /> Open Hams when I sign in to Windows</label>
          </div>
          <div className="field">
            <label>Updates {status && <span style={{ fontWeight: 400, color: "var(--muted)" }}>· version {status.version}</span>}</label>
            <label className="plain"><input type="checkbox" checked={s.checkUpdates} onChange={(e) => set("checkUpdates", e.target.checked)} /> Check for updates automatically</label>
            <button className="btn" style={{ alignSelf: "flex-start" }} onClick={async () => { setUpdate("Checking…"); setUpdate(await onCheckUpdates()); }}>Check now</button>
            {update && <small>{update}</small>}
          </div>
          <div className="field">
            <label>Welcome guide</label>
            <button className="btn" style={{ alignSelf: "flex-start" }} onClick={async () => { const n = { ...s, onboardingDone: false }; await api.saveSettings(n); onChange(n); onClose(); }}>Open it again</button>
          </div>
        </>}

        <div className="row-btns">
          <button className="btn" onClick={onClose}>Cancel</button>
          <button className="btn primary" onClick={async () => { await save(); onClose(); }}>Save</button>
        </div>
      </div>
    </div>
  );
}
