// Ask a question across all your notes.
import { useEffect, useState } from "react";
import Markdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { api, on } from "./api";

export default function Ask({ count }: { count: number }) {
  const [q, setQ] = useState("");
  const [asked, setAsked] = useState("");
  const [answer, setAnswer] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    const sub = on<string>("ai-ask", (e) => setAnswer(e.payload));
    return () => { sub.then((off) => off()); };
  }, []);

  async function ask(question = q) {
    if (!question.trim() || busy) return;
    setAsked(question); setAnswer(""); setError(""); setBusy(true); setQ("");
    try { setAnswer(await api.askNotes(question)); } catch (e) { setError(String(e)); }
    setBusy(false);
  }

  const examples = ["What did the professor say will be on the exam?", "What are all my open action items?", "Summarize everything about the capstone project"];
  return (
    <div className="home">
      <div className="home-inner">
        <div>
          <h1 style={{ margin: 0 }}>Ask your notes</h1>
          <p style={{ color: "var(--muted)", margin: "4px 0 0" }}>Questions are answered from your {count} notes, with the note they came from.</p>
        </div>
        <div className="ask" style={{ margin: 0 }}>
          <textarea rows={2} value={q} placeholder="Ask anything about your classes and calls" autoFocus
            onChange={(e) => setQ(e.target.value)} onKeyDown={(e) => { if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); ask(); } }} />
          <button className="send" disabled={busy} onClick={() => ask()}>↑</button>
        </div>
        {!asked && <div>{examples.map((x) => <button key={x} className="suggest" style={{ marginLeft: 0 }} onClick={() => ask(x)}>{x}</button>)}</div>}
        {asked && (
          <div className="card" style={{ padding: 18 }}>
            <div style={{ color: "var(--muted)", fontSize: 12, marginBottom: 8 }}>{asked}</div>
            {error ? <div className="error">{error}</div>
              : answer ? <div className="md"><Markdown remarkPlugins={[remarkGfm]}>{answer}</Markdown></div>
              : <span style={{ color: "var(--muted)" }}>Reading your notes…</span>}
          </div>
        )}
      </div>
    </div>
  );
}
