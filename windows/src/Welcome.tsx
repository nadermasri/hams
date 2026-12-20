// First-run guide: connect an AI, download the speech model, a few tips.
import { useEffect, useState } from "react";
import { enable, isEnabled } from "@tauri-apps/plugin-autostart";
import { api, on, Provider, Settings, SetupStatus } from "./api";

export default function Welcome({ settings, onDone }: { settings: Settings; onDone: (s: Settings) => void }) {
  const [step, setStep] = useState(0);
  const [s, setS] = useState(settings);
  const [status, setStatus] = useState<SetupStatus | null>(null);
  const [key, setKey] = useState("");
  const [test, setTest] = useState("");
  const [busy, setBusy] = useState(false);
  const [progress, setProgress] = useState<number | null>(null);
  const [login, setLogin] = useState(true);

  useEffect(() => {
    api.setup().then((st) => {
      setStatus(st);
      // Already have Claude Code and no key? Start there.
      if (st.claudePath && !st.anthropicKey && !st.openAIKey) setS((x) => ({ ...x, provider: "claudeCLI" }));
    });
    const sub = on<{ done: number; total: number }>("model-progress", (e) => setProgress(e.payload.total ? e.payload.done / e.payload.total : 0));
    return () => { sub.then((off) => off()); };
  }, []);

  async function connect() {
    setBusy(true); setTest("");
    try {
      if (key && s.provider === "anthropicAPI") await api.setKey("anthropicKey", key);
      if (key && s.provider === "openAIAPI") await api.setKey("openAIKey", key);
      await api.saveSettings(s);
      setTest("✓ " + await api.testAI());
      setStatus(await api.setup());
    } catch (e) { setTest("✗ " + String(e)); }
    setBusy(false);
  }

  async function download() {
    setProgress(0);
    try { await api.downloadModel(); } catch (e) { setTest("✗ " + String(e)); }
    setProgress(null); setStatus(await api.setup());
  }

  async function finish() {
    if (login && !(await isEnabled().catch(() => true))) await enable().catch(() => {});
    const next = { ...s, onboardingDone: true };
    await api.saveSettings(next);
    onDone(next);
  }

  const steps = ["Welcome", "AI", "Speech", "Ready"];
  return (
    <div className="overlay">
      <div className="dialog welcome">
        <div className="steps">{steps.map((t, i) => <span key={t} className={i === step ? "on" : i < step ? "done" : ""}>{t}</span>)}</div>

        {step === 0 && <div className="center">
          <img src="/logo.svg" alt="" style={{ width: 84, height: 84 }} />
          <h2>Welcome to Hams <span style={{ color: "var(--accent)" }}>همس</span></h2>
          <p>Your quiet note-taker. Hams listens to classes and calls, turns your rough notes into full notes, makes flashcards, and whispers answers during interviews.</p>
          <p style={{ color: "var(--muted)" }}>Setup takes about a minute. Your notes are saved only on this PC.</p>
        </div>}

        {step === 1 && <div>
          <h2>Connect an AI</h2>
          <p style={{ color: "var(--muted)" }}>Hams works with Claude or ChatGPT using your own account. An API key is the simplest.</p>
          <div className="seg-ctl" style={{ marginBottom: 12 }}>
            {([["anthropicAPI", "Claude API key"], ["openAIAPI", "OpenAI API key"], ["claudeCLI", "Claude Code"], ["codexCLI", "Codex"]] as [Provider, string][]).map(([v, l]) => (
              <button key={v} className={s.provider === v ? "on" : ""} onClick={() => { setS({ ...s, provider: v }); setTest(""); }}>{l}</button>))}
          </div>
          {(s.provider === "anthropicAPI" || s.provider === "openAIAPI") && <div className="field">
            <input type="password" value={key} onChange={(e) => setKey(e.target.value)}
              placeholder={(s.provider === "anthropicAPI" ? status?.anthropicKey : status?.openAIKey) ? "Key saved. Paste a new one to replace it" : s.provider === "anthropicAPI" ? "sk-ant-…" : "sk-…"} />
            <small>{s.provider === "anthropicAPI" ? "Create one at console.anthropic.com → API keys." : "Create one at platform.openai.com → API keys."} It's kept in Windows Credential Manager.</small>
          </div>}
          {s.provider === "claudeCLI" && <p><small>{status?.claudePath ? `Found Claude Code: ${status.claudePath}` : "Claude Code isn't installed. Install it and run `claude` once to sign in."}</small></p>}
          {s.provider === "codexCLI" && <p><small>{status?.codexPath ? `Found Codex: ${status.codexPath}` : "Codex isn't installed. Install it and run `codex login` once."}</small></p>}
          <button className="btn primary" disabled={busy} onClick={connect}>{busy ? "Checking…" : "Connect"}</button>
          {test && <p style={{ color: test.startsWith("✓") ? "var(--accent)" : "var(--danger)" }}>{test}</p>}
        </div>}

        {step === 2 && <div>
          <h2>Download the speech model</h2>
          <p style={{ color: "var(--muted)" }}>Hams turns speech into text right on this PC, offline. This is a one-time download (about 140 MB).</p>
          {status?.model ? <p style={{ color: "var(--accent)" }}>✓ Downloaded</p> : <>
            <button className="btn primary" disabled={progress !== null} onClick={download}>{progress !== null ? `Downloading ${Math.round(progress * 100)}%` : "Download"}</button>
            {progress !== null && <div className="progress"><i style={{ width: `${Math.round(progress * 100)}%` }} /></div>}
          </>}
          {test.startsWith("✗") && <p className="error">{test}</p>}
        </div>}

        {step === 3 && <div>
          <h2>You're ready</h2>
          <ul style={{ lineHeight: 1.8, paddingLeft: 20 }}>
            <li>Hams lives in the <b>tray</b> by the clock. Closing the window keeps it running.</li>
            <li><b>Alt+Shift+Space</b> answers the last question in Copilot, <b>Alt+Shift+H</b> shows or hides it, <b>Alt+Shift+B</b> marks a moment.</li>
            <li>The Copilot window is hidden when you share your screen.</li>
            <li>For Copilot, add your resume and the job description in Settings › Profile.</li>
          </ul>
          <label><input type="checkbox" checked={login} onChange={(e) => setLogin(e.target.checked)} /> Open Hams when I sign in to Windows, so it can offer to take notes when a call starts</label>
        </div>}

        <div className="row-btns">
          {step > 0 && <button className="btn" onClick={() => setStep(step - 1)}>Back</button>}
          <span className="spacer" />
          {step < 3 && <button className="btn" onClick={() => setStep(step + 1)}>{step === 0 ? "Get started" : "Next"}</button>}
          {step === 3 && <button className="btn primary" onClick={finish}>Start using Hams</button>}
        </div>
      </div>
    </div>
  );
}
