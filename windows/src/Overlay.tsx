// The Copilot overlay: a small always-on-top window, hidden from screen sharing.
import { useEffect, useState } from "react";
import Markdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { api, on, applyAppearance, CopilotState, Exchange, Settings } from "./api";

export default function Overlay() {
  const [c, setC] = useState<CopilotState>({ question: "", answer: "", error: "", busy: false });
  const [running, setRunning] = useState(false);
  const [exchanges, setExchanges] = useState<Exchange[]>([]);
  const [heard, setHeard] = useState("");
  const [typed, setTyped] = useState("");
  const [index, setIndex] = useState<number | null>(null); // null = live answer
  const [opacity, setOpacity] = useState(0.95);

  useEffect(() => {
    document.documentElement.classList.add("overlay-root");
    const load = () => api.copilotState().then((s) => { setC(s); setRunning(!!s.running); setExchanges(s.exchanges ?? []); });
    load();
    api.settings().then((s) => { setOpacity(s.overlayOpacity); applyAppearance(s.appearance); });
    const subs = [
      on<CopilotState>("copilot", (e) => { setC(e.payload); setIndex(null); }),
      on<string>("copilot-heard", (e) => setHeard(e.payload)),
      on("recording-started", load),
      on("recording-stopped", () => setRunning(false)),
      on<{ exchanges: Exchange[]; mode: string }>("session-updated", (e) => { if (e.payload.mode === "copilot") setExchanges(e.payload.exchanges); }),
      on<Settings>("settings-updated", (e) => setOpacity(e.payload.overlayOpacity)),
    ];
    return () => { subs.forEach((p) => p.then((off) => off())); };
  }, []);

  const shown = index !== null && exchanges[index] ? exchanges[index] : { question: c.question, answer: c.answer };
  const step = (d: number) => {
    if (!exchanges.length) return;
    const cur = index ?? exchanges.length;
    const next = cur + d;
    setIndex(next >= exchanges.length ? null : Math.max(0, next));
  };
  const placeholder = running ? "Listening… answers appear here when a question is asked." : "Not listening. Type a question below.";

  return (
    <div className="ov" style={{ ["--ov-alpha" as string]: String(opacity) }}>
      <div className="ov-head" data-tauri-drag-region>
        <span className={"ov-dot" + (running ? " on" : "")} data-tauri-drag-region />
        <b data-tauri-drag-region>همس Hams</b>
        {c.busy && <span className="ov-spin" />}
        <span className="spacer" data-tauri-drag-region />
        {exchanges.length > 0 && <>
          <button onClick={() => step(-1)} disabled={index === 0} title="Earlier answer">‹</button>
          <small>{index === null ? "Live" : `${index + 1}/${exchanges.length}`}</small>
          <button onClick={() => step(1)} disabled={index === null} title="Later answer">›</button>
        </>}
        <small className="ov-hint">Alt+Shift+H hide</small>
        <button onClick={() => getCurrentWindow().hide()} title="Hide">×</button>
      </div>
      <div className="ov-body">
        {shown.question && <div className="ov-q">{shown.question}</div>}
        {index === null && c.error ? <div className="ov-err">⚠️ {c.error}</div>
          : shown.answer ? <div className="md"><Markdown remarkPlugins={[remarkGfm]}>{shown.answer}</Markdown></div>
          : <div className="ov-muted">{c.busy ? "Thinking…" : placeholder}</div>}
      </div>
      {heard && running && <div className="ov-heard">“{heard}”</div>}
      <div className="ov-ask">
        <input value={typed} placeholder="Ask anything…" onChange={(e) => setTyped(e.target.value)}
          onKeyDown={(e) => { if (e.key === "Enter" && typed.trim()) { api.copilotAsk(typed); setTyped(""); } }} />
        <button onClick={() => api.answerNow()} disabled={!running} title="Answer what was just said (Alt+Shift+Space)">✦</button>
      </div>
    </div>
  );
}
