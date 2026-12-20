// Mock interview: Hams asks (out loud if you like), you answer by speaking, it scores the answer.
import { useEffect, useRef, useState } from "react";
import Markdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { api, on, Round, Settings } from "./api";

type Phase = "setup" | "loading" | "ready" | "answering" | "reviewing" | "finished";
type Style = "behavioral" | "technical" | "mixed";

export default function Practice({ settings, onOpen }: { settings: Settings; onOpen: (id: string) => void }) {
  const [style, setStyle] = useState<Style>("mixed");
  const [count, setCount] = useState(5);
  const [speak, setSpeak] = useState(true);
  const [phase, setPhase] = useState<Phase>("setup");
  const [rounds, setRounds] = useState<Round[]>([]);
  const [live, setLive] = useState("");
  const [error, setError] = useState("");
  const [savedId, setSavedId] = useState<string | null>(null);
  const roundsRef = useRef(rounds);
  roundsRef.current = rounds;

  useEffect(() => {
    const subs = [
      on<string>("practice-text", (e) => setLive(e.payload)),
      on<string>("ai-practice", (e) => setRounds((r) => r.map((x, i) => i === r.length - 1 ? { ...x, feedback: e.payload } : x))),
    ];
    return () => { subs.forEach((p) => p.then((off) => off())); speechSynthesis.cancel(); api.practiceStop(); };
  }, []);

  function say(text: string) {
    speechSynthesis.cancel();
    const u = new SpeechSynthesisUtterance(text);
    u.lang = settings.language.startsWith("fr") ? "fr-FR" : "en-US";
    speechSynthesis.speak(u);
  }

  async function next() {
    if (roundsRef.current.length >= count) return finish();
    setPhase("loading"); setError("");
    try {
      const q = await api.practiceQuestion(style, roundsRef.current.map((r) => r.question));
      setRounds((r) => [...r, { question: q, answer: "", feedback: "" }]);
      setPhase("ready");
      if (speak) say(q);
    } catch (e) { setError(String(e)); setPhase(roundsRef.current.length ? "ready" : "setup"); }
  }

  async function answer() {
    speechSynthesis.cancel(); setLive(""); setError("");
    try { await api.practiceListen(); setPhase("answering"); } catch (e) { setError(String(e)); }
  }

  async function done() {
    setPhase("reviewing");
    const text = (await api.practiceStop()).trim();
    const q = roundsRef.current[roundsRef.current.length - 1].question;
    setRounds((r) => r.map((x, i) => i === r.length - 1 ? { ...x, answer: text } : x));
    try {
      const fb = await api.practiceFeedback(q, text);
      setRounds((r) => r.map((x, i) => i === r.length - 1 ? { ...x, feedback: fb } : x));
    } catch (e) { setError(String(e)); }
  }

  function skip() { setRounds((r) => r.slice(0, -1)); setCount((c) => Math.max(1, c - 1)); next(); }

  async function finish() {
    speechSynthesis.cancel(); await api.practiceStop();
    setPhase("finished");
    const s = await api.practiceSave(style, roundsRef.current);
    if (s) setSavedId(s.id);
  }

  const current = rounds[rounds.length - 1];
  const scores = rounds.map((r) => /Score:\**\s*(\d+)/.exec(r.feedback)?.[1]).filter(Boolean).map(Number);
  return (
    <div className="home">
      <div className="home-inner">
        <div style={{ display: "flex", alignItems: "center", gap: 12 }}>
          <h1 style={{ margin: 0 }}>Practice interview</h1>
          <span className="spacer" />
          {phase !== "setup" && phase !== "finished" && <>
            <span style={{ color: "var(--muted)" }}>Question {Math.max(rounds.length, 1)} of {count}</span>
            <button className="btn" onClick={finish}>End</button>
          </>}
        </div>
        {error && <div className="error">{error}</div>}

        {phase === "setup" && (
          <div className="card" style={{ padding: 20, gap: 14 }}>
            <div className="field"><label>Questions</label>
              <div className="seg-ctl">{(["behavioral", "technical", "mixed"] as Style[]).map((s) => (
                <button key={s} className={style === s ? "on" : ""} onClick={() => setStyle(s)}>{s[0].toUpperCase() + s.slice(1)}</button>))}</div>
            </div>
            <div className="field"><label>Number of questions: {count}</label>
              <input type="range" min={1} max={15} value={count} onChange={(e) => setCount(Number(e.target.value))} />
            </div>
            <label><input type="checkbox" checked={speak} onChange={(e) => setSpeak(e.target.checked)} /> Read questions out loud</label>
            <small style={{ color: "var(--muted)" }}>{settings.jobDescription ? "Questions are tailored to your job description and resume."
              : "Tip: add the job description and your resume in Settings › Profile for tailored questions."}</small>
            <div><button className="btn primary" onClick={next}>Start practice</button></div>
          </div>
        )}

        {phase === "loading" && <p style={{ color: "var(--muted)" }}>Thinking of a question…</p>}

        {current && ["ready", "answering", "reviewing"].includes(phase) && (
          <>
            <div className="quiz-card" style={{ textAlign: "left", placeItems: "start", minHeight: 0, padding: 20 }}>{current.question}</div>
            {phase === "ready" && <div className="row-btns" style={{ justifyContent: "flex-start" }}>
              <button className="btn primary" onClick={answer}>🎤 Answer (speak)</button>
              <button className="btn" onClick={() => say(current.question)}>Repeat</button>
              <button className="btn" onClick={skip}>Skip</button>
            </div>}
            {phase === "answering" && <>
              <div className="card" style={{ padding: 14, minHeight: 80, color: live ? "var(--text)" : "var(--muted)" }}>{live || "Listening… answer out loud. Text appears every few seconds."}</div>
              <div className="row-btns" style={{ justifyContent: "flex-start" }}>
                <span className="live-dot" style={{ alignSelf: "center" }} /> <span className="spacer" />
                <button className="btn primary" onClick={done}>✓ Done answering</button>
              </div>
            </>}
            {phase === "reviewing" && <>
              {current.answer && <p style={{ color: "var(--muted)", margin: 0 }}>You said: {current.answer}</p>}
              <div className="card" style={{ padding: 16 }}>
                {current.feedback ? <div className="md"><Markdown remarkPlugins={[remarkGfm]}>{current.feedback}</Markdown></div>
                  : <span style={{ color: "var(--muted)" }}>Scoring your answer…</span>}
              </div>
              <div className="row-btns"><button className="btn primary" disabled={!current.feedback} onClick={next}>
                {rounds.length >= count ? "Finish" : "Next question →"}</button></div>
            </>}
          </>
        )}

        {phase === "finished" && (
          <>
            <h3 style={{ margin: 0 }}>{scores.length ? `Practice complete. Average score ${(scores.reduce((a, b) => a + b, 0) / scores.length).toFixed(1)}/10` : "Practice complete"}</h3>
            {savedId && <p style={{ margin: 0, color: "var(--muted)" }}>Saved to your notes under Interviews. <button className="btn" onClick={() => onOpen(savedId)}>Open it</button></p>}
            {rounds.map((r, i) => (
              <div key={i} className="card" style={{ padding: 16 }}>
                <b>{r.question}</b>
                <div className="md"><Markdown remarkPlugins={[remarkGfm]}>{r.feedback || "_Skipped_"}</Markdown></div>
              </div>
            ))}
            <div><button className="btn primary" onClick={() => { setRounds([]); setSavedId(null); setPhase("setup"); }}>Practice again</button></div>
          </>
        )}
      </div>
    </div>
  );
}
