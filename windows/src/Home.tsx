import { useEffect, useState } from "react";
import { api, on, kindLabel, Kind, Session, Settings, SetupStatus } from "./api";

interface Props {
  sessions: Session[]; settings: Settings; onNew: (kind: Kind) => void; onRecord: (kind: Kind) => void; onOpen: (id: string) => void;
  onCopilot: () => void; onPractice: () => void; onAsk: () => void; onSettings: () => void;
}

export default function Home({ sessions, settings, onNew, onRecord, onOpen, onCopilot, onPractice, onAsk, onSettings }: Props) {
  const [status, setStatus] = useState<SetupStatus | null>(null);
  const [progress, setProgress] = useState<number | null>(null);
  const [error, setError] = useState("");

  const refresh = () => api.setup().then(setStatus);
  useEffect(() => { refresh(); }, [settings]);
  useEffect(() => {
    const sub = on<{ done: number; total: number }>("model-progress", (e) => setProgress(e.payload.total ? e.payload.done / e.payload.total : 0));
    return () => { sub.then((off) => off()); };
  }, []);

  async function download() {
    setError(""); setProgress(0);
    try { await api.downloadModel(); } catch (e) { setError(String(e)); }
    setProgress(null); refresh();
  }

  const aiReady = status && (settings.provider === "claudeCLI" ? !!status.claudePath
    : settings.provider === "openAIAPI" ? status.openAIKey : status.anthropicKey);
  const hour = new Date().getHours();
  const hello = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening";

  return (
    <div className="home">
      <div className="home-inner">
        <div className="hello">
          <img src="/logo.svg" alt="" />
          <div><h1>{hello}</h1><p>Record a class or a call. Hams writes the notes.</p></div>
        </div>

        {status && (!aiReady || !status.model) && (
          <div>
            <div className="section-title">Get set up</div>
            <div className="card">
              <div className="check">
                <span className={"dot" + (aiReady ? " ok" : "")}>{aiReady ? "✓" : ""}</span>
                <div><b>Connect an AI</b><small>Paste an Anthropic or OpenAI API key, or use Claude Code if it's installed on this PC.</small></div>
                {!aiReady && <button className="btn primary" onClick={onSettings}>Open Settings</button>}
              </div>
              <div className="check">
                <span className={"dot" + (status.model ? " ok" : "")}>{status.model ? "✓" : ""}</span>
                <div>
                  <b>Download the speech model</b>
                  <small>Turns speech into text on this PC, offline. One-time download ({status.modelSize === "small" ? "about 470 MB" : "about 140 MB"}).</small>
                  {progress !== null && <div className="progress"><i style={{ width: `${Math.round(progress * 100)}%` }} /></div>}
                  {error && <div className="error">{error}</div>}
                </div>
                {!status.model && <button className="btn primary" disabled={progress !== null} onClick={download}>
                  {progress !== null ? `${Math.round(progress * 100)}%` : "Download"}</button>}
              </div>
            </div>
          </div>
        )}

        <div>
          <div className="section-title">Start</div>
          <div className="grid">
            <Tile glyph="🎓" title="Record a class" text="Notes, flashcards and a quiz from a lecture." onClick={() => onRecord("classroom")} />
            <Tile glyph="📞" title="Record a call" text="Zoom, Teams, Meet: both sides of the call." onClick={() => onRecord("call")} />
            <Tile glyph="✍️" title="New note" text="Type first, record later if you want." onClick={() => onNew("classroom")} />
            <Tile glyph="✦" title="Interview Copilot" text="Quiet answer hints during a live interview, hidden from screen share." onClick={onCopilot} />
            <Tile glyph="🎤" title="Practice interview" text="Answer out loud, get a score and a stronger answer." onClick={onPractice} />
            <Tile glyph="💬" title="Ask your notes" text="Search every class and call by asking a question." onClick={onAsk} />
          </div>
        </div>

        {sessions.length > 0 && (
          <div>
            <div className="section-title">Recent</div>
            <div className="grid">
              {sessions.slice().sort((a, b) => b.date - a.date).slice(0, 6).map((s) => (
                <button key={s.id} className="tile" onClick={() => onOpen(s.id)}>
                  <span>{kindLabel[s.kind]} · {new Date(s.date * 1000).toLocaleDateString()}</span>
                  <b>{s.title || "Untitled note"}</b>
                  <span>{(s.summary || s.userNotes).slice(0, 110)}</span>
                </button>
              ))}
            </div>
          </div>
        )}

        <div>
          <div className="section-title">Tips</div>
          <ul style={{ color: "var(--muted)", margin: 0, paddingLeft: 20, lineHeight: 1.7 }}>
            <li>Type a few rough words while you listen. Hams keeps them and fills in the details.</li>
            <li>Press <b>★ Mark</b> during a recording to flag a moment the notes should cover well.</li>
            <li>Call audio records whatever the PC plays, so headphones are fine. Tell people you're recording.</li>
            <li><b>Alt+Shift+Space</b> answers the last question in Copilot; <b>Alt+Shift+H</b> shows or hides it. Both work in any app.</li>
            <li>Hams stays in the tray by the clock when you close the window.</li>
          </ul>
        </div>
      </div>
    </div>
  );
}

function Tile({ glyph, title, text, onClick }: { glyph: string; title: string; text: string; onClick: () => void }) {
  return (
    <button className="tile" onClick={onClick}>
      <div className="glyph">{glyph}</div><b>{title}</b><span>{text}</span>
    </button>
  );
}
