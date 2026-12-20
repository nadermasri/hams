import { useEffect, useRef, useState } from "react";
import Markdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { save } from "@tauri-apps/plugin-dialog";
import { api, kindLabel, stamp, templateLabel, toAnki, toMarkdown, Kind, Session, Template } from "./api";
import type { Live } from "./App";
import { Icon } from "./icons";

interface Props {
  session: Session; folders: string[]; live: Live; recording: string | null;
  onRecording: (id: string | null) => void; onTrash: () => void; onRestore: () => void; onDelete: () => void;
}

export default function NoteView({ session: s, folders, live, recording, onRecording, onTrash, onRestore, onDelete }: Props) {
  const [title, setTitle] = useState(s.title);
  const [notes, setNotes] = useState(s.userNotes);
  const [pageTab, setPageTab] = useState<"notes" | "qa" | "cards" | "quiz">(s.enhancedNotes || !s.exchanges.length ? "notes" : "qa");
  const [menu, setMenu] = useState<"" | "record" | "more">("");
  const [copied, setCopied] = useState(false);
  const [panelTab, setPanelTab] = useState<"mine" | "transcript" | "assistant">(s.enhancedNotes ? "mine" : "transcript");
  const [showPanel, setShowPanel] = useState(true);
  const [localBusy, setBusy] = useState(false);
  const busy = localBusy || !!live.busy[s.id];
  const [error, setError] = useState("");
  const [editing, setEditing] = useState(false);
  const timer = useRef<number | undefined>(undefined);
  const isLive = recording === s.id;
  const trashed = s.deletedAt != null;

  // Take outside changes (e.g. the AI's title) unless the user is typing.
  useEffect(() => { if (!timer.current) { setTitle(s.title); setNotes(s.userNotes); } }, [s.title, s.userNotes]);
  // Ctrl+Alt+0 shows or hides the side panel.
  useEffect(() => {
    const k = (e: KeyboardEvent) => { if (e.ctrlKey && e.altKey && e.key === "0") { e.preventDefault(); setShowPanel((v) => !v); } };
    window.addEventListener("keydown", k);
    return () => window.removeEventListener("keydown", k);
  }, []);
  useEffect(() => { if (isLive) { setShowPanel(true); setPanelTab(s.enhancedNotes ? "mine" : "transcript"); } }, [isLive]);
  const hasAINotes = !!(s.enhancedNotes || (busy && live.notes[s.id]));
  useEffect(() => { if (!hasAINotes && panelTab === "mine") setPanelTab("transcript"); }, [hasAINotes]);

  function saveSoon(patch: { title?: string; userNotes?: string }) {
    clearTimeout(timer.current);
    timer.current = window.setTimeout(() => { timer.current = undefined; api.update(s.id, patch); }, 400);
  }

  async function run(fn: () => Promise<unknown>) {
    setError(""); setBusy(true);
    try { await fn(); } catch (e) { setError(String(e)); } finally { setBusy(false); }
  }

  async function record(mic?: boolean, call?: boolean) {
    setMenu("");
    if (isLive) { onRecording(null); await run(api.stop); return; }
    setError("");
    try { await api.start(s.id, mic, call); onRecording(s.id); } catch (e) { setError(String(e)); }
  }

  function bookmark() {
    // Save what's typed first, then let the app add the ★ line (same as Alt+Shift+B).
    clearTimeout(timer.current); timer.current = undefined;
    api.update(s.id, { userNotes: notes }).then(() => api.bookmark());
  }

  const fileName = (s.title || "Note").replace(/[\\/:*?"<>|]+/g, " ").trim();
  async function exportFile(ext: "md" | "txt", text: string, label: string) {
    setMenu("");
    const path = await save({ defaultPath: `${fileName}.${ext}`, filters: [{ name: label, extensions: [ext] }] });
    if (path) await api.writeFile(path, text).catch((e) => setError(String(e)));
  }
  function copy() {
    navigator.clipboard.writeText(toMarkdown(s)); setCopied(true); setMenu("");
    setTimeout(() => setCopied(false), 1500);
  }

  const streaming = busy ? live.notes[s.id] : undefined;
  const enhanced = streaming ?? s.enhancedNotes;
  const elapsed = isLive ? live.level.elapsed : s.duration;
  const notesEditor = (
    <textarea className="editor" value={notes} disabled={trashed}
      placeholder={isLive ? "Type rough notes as you listen. Hams fills in the rest." : "Type your rough notes here…"}
      onChange={(e) => { setNotes(e.target.value); saveSoon({ userNotes: e.target.value }); }} />
  );

  return (
    <div className="desk" onClick={() => menu && setMenu("")}>
      <div className="card page">
        {trashed && (
          <div className="trash-bar">
            <span className="spacer">This note is in the Trash.</span>
            <button className="btn" onClick={onRestore}>Restore</button>
            <button className="btn danger" onClick={onDelete}>Delete for good…</button>
          </div>
        )}
        <div className="page-head">
          <div className="head-row">
            <input className="title" value={title} placeholder="Untitled note" disabled={trashed}
              onChange={(e) => { setTitle(e.target.value); saveSoon({ title: e.target.value }); }} />
            {!trashed && <div className="actions">
              <span className="split">
                <button className={"btn" + (isLive ? " rec" : "")} onClick={() => record()} disabled={busy && !isLive}>
                  {isLive ? "Stop" : s.segments.length ? "Resume" : "Record"}
                </button>
                {!isLive && <button className="btn caret" disabled={busy} onClick={(e) => { e.stopPropagation(); setMenu(menu === "record" ? "" : "record"); }}>▾</button>}
                {menu === "record" && <div className="menu drop" onClick={(e) => e.stopPropagation()}>
                  <button onClick={() => record(true, false)}>Microphone only (in-person class)</button>
                  <button onClick={() => record(true, true)}>Call audio + microphone (online)</button>
                  <button onClick={() => record(false, true)}>Call audio only</button>
                </div>}
              </span>
              <button className="btn primary" disabled={busy || isLive} onClick={() => run(() => api.enhance(s.id))}>
                {busy ? "Writing…" : s.enhancedNotes ? "Rewrite" : "Write notes"}
              </button>
              <button className="btn icon-btn" title="Show or hide the side panel" onClick={() => setShowPanel(!showPanel)}><Icon name="panel" /></button>
              {s.mode === "copilot" && <button className="btn" title="Show the Copilot window" onClick={() => api.overlay(true)}>Copilot</button>}
              <span className="split">
                <button className="btn icon-btn" title="Share and export" onClick={(e) => { e.stopPropagation(); setMenu(menu === "more" ? "" : "more"); }}><Icon name="share" /></button>
                {menu === "more" && <div className="menu drop right" onClick={(e) => e.stopPropagation()}>
                  <button onClick={copy}>Copy as Markdown</button>
                  <button onClick={() => exportFile("md", toMarkdown(s), "Markdown")}>Export Markdown…</button>
                  <button onClick={() => { setMenu(""); setTimeout(() => window.print(), 50); }}>Export PDF / print…</button>
                  {s.flashcards.length > 0 && <button onClick={() => exportFile("txt", toAnki(s), "Anki flashcards")}>Export flashcards for Anki…</button>}
                  {s.flashcards.length > 0 && <button onClick={() => { setMenu(""); setPageTab("quiz"); }}>Quiz me</button>}
                  <hr />
                  <button className="danger" onClick={() => { setMenu(""); onTrash(); }}>Move to Trash</button>
                </div>}
              </span>
            </div>}
          </div>
          <div className="meta">
            <span>{new Date(s.date * 1000).toLocaleString([], { dateStyle: "medium", timeStyle: "short" })}</span>
            {elapsed > 0 && <span>· {stamp(elapsed)}</span>}
            <select className="chip" value={s.kind} disabled={trashed} onChange={(e) => api.update(s.id, { kind: e.target.value as Kind })}>
              {(Object.keys(kindLabel) as Kind[]).map((k) => <option key={k} value={k}>{kindLabel[k]}</option>)}
            </select>
            <select className="chip" value={s.template} disabled={trashed} title="How the notes are laid out"
              onChange={(e) => api.update(s.id, { template: e.target.value as Template })}>
              {(Object.keys(templateLabel) as Template[]).map((t) => <option key={t} value={t}>{templateLabel[t]}</option>)}
            </select>
            <select className="chip" value={s.folder} disabled={trashed} onChange={(e) => api.update(s.id, { folder: e.target.value })}>
              <option value="">No folder</option>
              {folders.map((f) => <option key={f} value={f}>{f}</option>)}
            </select>
            <select className="chip" value={s.language.startsWith("fr") ? "fr" : "en"} disabled={trashed || isLive}
              onChange={(e) => api.update(s.id, { language: e.target.value })}>
              <option value="en">English</option><option value="fr">Français</option>
            </select>
          </div>
          {isLive && (
            <div className="banner">
              <span className="live-dot" /> Recording {stamp(live.level.elapsed)}
              <Bars level={live.level.mic} label="Mic" /><Bars level={live.level.call} label="Call" />
              <span className="spacer" />
              <button className="btn" onClick={bookmark} title="Mark this moment so the notes give it extra attention">★ Mark</button>
            </div>
          )}
          {(error || s.processingError) && <div className="error">{error || s.processingError}</div>}
          {copied && <div style={{ fontSize: 12, color: "var(--accent)", marginTop: 6 }}>Copied</div>}
        </div>

        <div className="tabs">
          <button className={"tab" + (pageTab === "notes" ? " on" : "")} onClick={() => setPageTab("notes")}>Notes</button>
          {s.exchanges.length > 0 && <button className={"tab" + (pageTab === "qa" ? " on" : "")} onClick={() => setPageTab("qa")}>Questions ({s.exchanges.length})</button>}
          {s.flashcards.length > 0 && <>
            <button className={"tab" + (pageTab === "cards" ? " on" : "")} onClick={() => setPageTab("cards")}>Flashcards</button>
            <button className={"tab" + (pageTab === "quiz" ? " on" : "")} onClick={() => setPageTab("quiz")}>Quiz</button>
          </>}
          <span className="spacer" />
          {pageTab === "notes" && s.enhancedNotes && !busy && !trashed &&
            <button className="tab" onClick={() => setEditing(!editing)}>{editing ? "Done" : "Edit"}</button>}
        </div>

        {pageTab === "notes" && (
          enhanced ? (
            editing ? (
              <textarea className="editor" defaultValue={s.enhancedNotes} onChange={(e) => api.update(s.id, { enhancedNotes: e.target.value })} />
            ) : (
              <div className="scroll"><div className="body">
                {s.summary && !streaming && <Summary s={s} />}
                <div className="md"><Markdown remarkPlugins={[remarkGfm]}>{enhanced}</Markdown></div>
              </div></div>
            )
          ) : notesEditor
        )}
        {pageTab === "qa" && <div className="scroll"><div className="body">
          {s.exchanges.map((x, i) => (
            <div key={i} className="summary">
              <div className="summary-head">{x.time > 0 ? stamp(x.time) : `Question ${i + 1}`}</div>
              <b>{x.question}</b>
              <div className="md"><Markdown remarkPlugins={[remarkGfm]}>{x.answer}</Markdown></div>
            </div>
          ))}
        </div></div>}
        {pageTab === "cards" && <div className="scroll"><div className="body"><Flashcards s={s} /></div></div>}
        {pageTab === "quiz" && <div className="scroll"><div className="body"><Quiz s={s} /></div></div>}
      </div>

      {showPanel && (
        <div className="card panel">
          <div className="tabs">
            {hasAINotes && <button className={"tab" + (panelTab === "mine" ? " on" : "")} onClick={() => setPanelTab("mine")}>My notes</button>}
            <button className={"tab" + (panelTab === "transcript" ? " on" : "")} onClick={() => setPanelTab("transcript")}>Transcript</button>
            <button className={"tab" + (panelTab === "assistant" ? " on" : "")} onClick={() => setPanelTab("assistant")}>Assistant</button>
          </div>
          {panelTab === "mine" && hasAINotes && notesEditor}
          {panelTab === "transcript" && <Transcript s={s} live={isLive} />}
          {panelTab === "assistant" && <Assistant s={s} streaming={live.chat[s.id]} disabled={trashed} />}
        </div>
      )}
    </div>
  );
}

function Bars({ level, label }: { level: number; label: string }) {
  return (
    <span style={{ display: "inline-flex", gap: 5, alignItems: "center" }}>
      <span className="bars">{[0.5, 0.8, 1, 0.7, 0.4].map((k, i) => <i key={i} style={{ height: 3 + Math.min(1, level * k * 1.6) * 13 }} />)}</span>
      <span style={{ color: "var(--muted)" }}>{label}</span>
    </span>
  );
}

function Summary({ s }: { s: Session }) {
  return (
    <div className="summary">
      <div className="summary-head">Summary</div>
      <div>{s.summary}</div>
      {s.keyPoints.length > 0 && <div className="points">{s.keyPoints.map((p, i) => <span className="point" key={i}>{p}</span>)}</div>}
      {s.actionItems.length > 0 && <>
        <div className="summary-head" style={{ marginTop: 12 }}>Action items</div>
        <ul style={{ margin: 0, paddingLeft: 20 }}>{s.actionItems.map((a, i) => <li key={i}>{a}</li>)}</ul>
      </>}
    </div>
  );
}

function Transcript({ s, live }: { s: Session; live: boolean }) {
  const end = useRef<HTMLDivElement>(null);
  useEffect(() => { if (live) end.current?.scrollIntoView({ behavior: "smooth" }); }, [s.segments.length, live]);
  if (!s.segments.length) return <div className="empty">{live ? "Listening… the first lines show up after a few seconds." : "No transcript. Press Record to capture one."}</div>;
  return (
    <div className="scroll" style={{ padding: "4px 14px" }}>
      {s.segments.map((g, i) => (
        <div className="seg" key={i}><time>{stamp(g.time)}</time><div><span className="who">{g.speaker}</span>{g.text}</div></div>
      ))}
      <div ref={end} />
    </div>
  );
}

function Assistant({ s, streaming, disabled }: { s: Session; streaming?: string; disabled: boolean }) {
  const [text, setText] = useState("");
  const [sending, setSending] = useState(false);
  const end = useRef<HTMLDivElement>(null);
  useEffect(() => end.current?.scrollIntoView(), [s.chat.length, streaming]);

  async function send(q = text) {
    if (!q.trim() || sending) return;
    setText(""); setSending(true);
    try { await api.chat(s.id, q.trim()); } catch { /* shown in the reply */ } finally { setSending(false); }
  }

  const suggestions = s.kind === "classroom"
    ? ["Explain the hardest idea simply", "What will likely be on the exam?", "Give me 3 practice questions"]
    : ["What did we decide?", "What are my next steps?", "Write a follow-up email"];
  return (
    <>
      <div className="scroll" style={{ padding: 14 }}>
        {s.chat.length === 0 && <>
          <p style={{ color: "var(--muted)", marginTop: 0 }}>Ask anything about this note.</p>
          {suggestions.map((q) => <button key={q} className="suggest" style={{ marginLeft: 0 }} disabled={disabled} onClick={() => send(q)}>{q}</button>)}
        </>}
        {s.chat.map((m, i) => {
          const last = i === s.chat.length - 1;
          const body = !m.fromUser && last && sending ? (streaming ?? "") : m.text;
          return (
            <div className="msg" key={i}>
              <div className={"avatar" + (m.fromUser ? " me" : "")}>{m.fromUser ? "Me" : "H"}</div>
              <div style={{ minWidth: 0 }}>
                <div className="who">{m.fromUser ? "You" : "Hams"}</div>
                <div className="md">{body ? <Markdown remarkPlugins={[remarkGfm]}>{body}</Markdown> : <span style={{ color: "var(--muted)" }}>Thinking…</span>}</div>
              </div>
            </div>
          );
        })}
        {s.chat.length > 0 && !sending && <button className="suggest" style={{ marginLeft: 0 }} onClick={() => api.update(s.id, { clearChat: true })}>Clear chat</button>}
        <div ref={end} />
      </div>
      <div className="ask">
        <textarea rows={2} value={text} placeholder="Ask about this note" disabled={disabled}
          onChange={(e) => setText(e.target.value)}
          onKeyDown={(e) => { if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); send(); } }} />
        <button className="send" disabled={sending || disabled} onClick={() => send()}>↑</button>
      </div>
    </>
  );
}

function Flashcards({ s }: { s: Session }) {
  const [open, setOpen] = useState<Set<number>>(new Set());
  return (
    <div className="cards">
      {s.flashcards.map((c, i) => (
        <button key={i} className="flash" onClick={() => setOpen((o) => { const n = new Set(o); n.has(i) ? n.delete(i) : n.add(i); return n; })}>
          <b>{c.question}</b>
          <span style={{ color: open.has(i) ? "var(--text)" : "var(--faint)" }}>{open.has(i) ? c.answer : "Click to see the answer"}</span>
        </button>
      ))}
    </div>
  );
}

function Quiz({ s }: { s: Session }) {
  const [order] = useState(() => s.flashcards.map((_, i) => i).sort(() => Math.random() - 0.5));
  const [i, setI] = useState(0);
  const [shown, setShown] = useState(false);
  const [score, setScore] = useState(0);
  if (i >= order.length) return (
    <div className="quiz-card" style={{ flexDirection: "column" }}>
      <div>You knew {score} of {order.length}.</div>
      <button className="btn" onClick={() => { setI(0); setScore(0); setShown(false); }}>Try again</button>
    </div>
  );
  const c = s.flashcards[order[i]];
  const next = (knew: boolean) => { if (knew) setScore(score + 1); setI(i + 1); setShown(false); };
  return (
    <div>
      <div style={{ color: "var(--muted)", marginBottom: 8 }}>Card {i + 1} of {order.length}</div>
      <div className="quiz-card">{shown ? c.answer : c.question}</div>
      <div className="row-btns" style={{ justifyContent: "center" }}>
        {shown ? <>
          <button className="btn" onClick={() => next(false)}>Didn't know</button>
          <button className="btn primary" onClick={() => next(true)}>Knew it</button>
        </> : <button className="btn primary" onClick={() => setShown(true)}>Show answer</button>}
      </div>
    </div>
  );
}
