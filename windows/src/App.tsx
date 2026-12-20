import { useEffect, useMemo, useRef, useState } from "react";
import { check, Update } from "@tauri-apps/plugin-updater";
import { relaunch } from "@tauri-apps/plugin-process";
import { api, on, applyAppearance, dayLabel, folderColor, kindColor, kindLabel, Kind, Session, Settings } from "./api";
import { Icon } from "./icons";
import NoteView from "./NoteView";
import Home from "./Home";
import Ask from "./Ask";
import Practice from "./Practice";
import Welcome from "./Welcome";
import SettingsDialog from "./SettingsDialog";

export type View = { type: "home" } | { type: "ask" } | { type: "practice" } | { type: "all" } | { type: "kind"; kind: Kind } | { type: "folder"; name: string } | { type: "trash" };

export interface Live { notes: Record<string, string>; chat: Record<string, string>; busy: Record<string, boolean>; level: { mic: number; call: number; elapsed: number } }

export default function App() {
  const [sessions, setSessions] = useState<Session[]>([]);
  const [settings, setSettings] = useState<Settings | null>(null);
  const [view, setView] = useState<View>({ type: "home" });
  const [selected, setSelected] = useState<string | null>(null);
  const [recording, setRecording] = useState<string | null>(null);
  const [showSettings, setShowSettings] = useState(false);
  const [search, setSearch] = useState("");
  const [extraFolders, setExtraFolders] = useState<string[]>(() => JSON.parse(localStorage.getItem("folders") ?? "[]"));
  const [live, setLive] = useState<Live>({ notes: {}, chat: {}, busy: {}, level: { mic: 0, call: 0, elapsed: 0 } });
  const [confirm, setConfirm] = useState<{ text: string; action: () => void } | null>(null);
  const [menu, setMenu] = useState<{ x: number; y: number; s: Session } | null>(null);
  const [update, setUpdate] = useState<Update | null>(null);
  const [updating, setUpdating] = useState(false);
  const [error, setError] = useState("");
  const [folderPrompt, setFolderPrompt] = useState(false);
  const searchRef = useRef<HTMLInputElement>(null);
  const state = useRef({ sessions, selected, view });
  state.current = { sessions, selected, view };

  useEffect(() => {
    api.list().then(setSessions);
    api.settings().then((s) => {
      setSettings(s);
      api.setup().then((st) => { if (s.checkUpdates && !st.demo) checkUpdates(true); });
    });
    api.recording().then((r) => setRecording(r?.id ?? null));
    const subs = [
      on<Session>("session-updated", (e) => setSessions((all) => {
        const i = all.findIndex((s) => s.id === e.payload.id);
        if (i < 0) return [e.payload, ...all];
        const next = all.slice(); next[i] = e.payload; return next;
      })),
      on<{ id: string; text: string }>("ai-notes", (e) => setLive((l) => ({ ...l, notes: { ...l.notes, [e.payload.id]: e.payload.text } }))),
      on<{ id: string; busy: boolean }>("ai-busy", (e) => setLive((l) => ({ ...l, busy: { ...l.busy, [e.payload.id]: e.payload.busy } }))),
      on<{ id: string; text: string }>("ai-chat", (e) => setLive((l) => ({ ...l, chat: { ...l.chat, [e.payload.id]: e.payload.text } }))),
      on<{ id: string; mic: number; call: number; elapsed: number }>("levels", (e) => { if (e.payload.id !== "practice") setLive((l) => ({ ...l, level: e.payload })); }),
      on<{ id: string }>("recording-started", (e) => setRecording(e.payload.id)),
      on("recording-stopped", () => setRecording(null)),
      on<Settings>("settings-updated", (e) => setSettings(e.payload)),
      on<string>("tray", (e) => onTray(e.payload)),
    ];
    return () => { subs.forEach((p) => p.then((off) => off())); };
  }, []);

  useEffect(() => settings ? applyAppearance(settings.appearance) : undefined, [settings?.appearance]);

  // Ctrl+N new note, Ctrl+F search, Delete moves the open note to the Trash.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const typing = (e.target as HTMLElement).closest("input, textarea, select");
      if (e.ctrlKey && e.key.toLowerCase() === "n") { e.preventDefault(); newNote(); }
      else if (e.ctrlKey && e.key.toLowerCase() === "f") { e.preventDefault(); if (state.current.view.type === "home") setView({ type: "all" }); setTimeout(() => searchRef.current?.focus(), 0); }
      else if (e.key === "Delete" && !typing && state.current.selected) {
        const s = state.current.sessions.find((x) => x.id === state.current.selected);
        if (s) s.deletedAt == null ? trash(s) : askDelete(s);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  async function checkUpdates(quiet = false): Promise<string> {
    try {
      const u = await check();
      if (u) { setUpdate(u); return `Version ${u.version} is available.`; }
      return "You have the latest version.";
    } catch (e) { return quiet ? "" : "Couldn't check for updates: " + String(e); }
  }

  async function installUpdate() {
    if (!update) return;
    setUpdating(true);
    try { await update.downloadAndInstall(); await relaunch(); } catch (e) { setError(String(e)); setUpdating(false); }
  }

  function onTray(action: string) {
    if (action === "new_note") newNote();
    else if (action === "record_class") recordNew("classroom");
    else if (action === "record_call") recordNew("call");
    else if (action === "practice") setView({ type: "practice" });
    else if (action === "stop") api.stop().catch((e) => setError(String(e)));
  }

  const active = sessions.filter((s) => s.deletedAt == null);
  const trashed = sessions.filter((s) => s.deletedAt != null);
  const folders = useMemo(() => [...new Set([...active.map((s) => s.folder).filter(Boolean), ...extraFolders])].sort(), [sessions, extraFolders]);

  const shown = useMemo(() => {
    let list = view.type === "trash" ? trashed : active;
    if (view.type === "kind") list = list.filter((s) => s.kind === view.kind);
    if (view.type === "folder") list = list.filter((s) => s.folder === view.name);
    const q = search.trim().toLowerCase();
    if (q) list = list.filter((s) => [s.title, s.userNotes, s.enhancedNotes, s.summary, s.folder].some((t) => t.toLowerCase().includes(q))
      || s.segments.some((g) => g.text.toLowerCase().includes(q)));
    return list.sort((a, b) => b.date - a.date);
  }, [sessions, view, search]);

  const current = sessions.find((s) => s.id === selected) ?? null;

  async function newNote(kind: Kind = "call", folder = state.current.view.type === "folder" ? state.current.view.name : "") {
    const s = await api.create(kind, folder);
    setSessions((all) => [s, ...all.filter((x) => x.id !== s.id)]);
    open(s.id);
    return s;
  }

  async function recordNew(kind: Kind) {
    const s = await newNote(kind);
    try { await api.start(s.id); setRecording(s.id); } catch (e) { setError(String(e)); }
  }

  async function startCopilot() {
    try { const s = await api.startCopilot(); setSessions((all) => [s, ...all.filter((x) => x.id !== s.id)]); open(s.id); }
    catch (e) { setError(String(e)); }
  }

  function open(id: string) {
    const v = state.current.view.type;
    if (v === "home" || v === "trash" || v === "ask" || v === "practice") setView({ type: "all" });
    setSelected(id);
  }

  function trash(s: Session) { api.trash(s.id); if (state.current.selected === s.id) setSelected(null); }
  function askDelete(s: Session) {
    setConfirm({ text: "Delete this note for good? This can't be undone.",
      action: async () => { await api.remove(s.id); setSessions((all) => all.filter((x) => x.id !== s.id)); setSelected(null); } });
  }

  function addFolder(name: string) {
    name = name.trim();
    if (!name) return;
    const next = [...new Set([...extraFolders, name])];
    setExtraFolders(next);
    localStorage.setItem("folders", JSON.stringify(next));
    setView({ type: "folder", name });
  }

  async function studyGuide(folder: string) {
    try { const id = await api.studyGuide(folder); setSelected(id); } catch (e) { setError(String(e)); }
  }

  function go(v: View) { setView(v); setSearch(""); }
  const is = (v: View) => JSON.stringify(v) === JSON.stringify(view);

  if (!settings) return null;

  const list = !["home", "ask", "practice"].includes(view.type);
  return (
    <div className={list ? "app" : "app no-list"} onClick={() => setMenu(null)}>
      <nav className="sidebar">
        <button className="new-note" onClick={() => newNote()}>New note</button>
        <SideItem icon="home" label="Home" on={is({ type: "home" })} onClick={() => go({ type: "home" })} />
        <SideItem icon="notes" label="All notes" count={active.length} on={is({ type: "all" })} onClick={() => go({ type: "all" })} />
        <SideItem icon="ask" label="Ask your notes" on={is({ type: "ask" })} onClick={() => go({ type: "ask" })} />
        <div className="side-head">Types</div>
        {(["classroom", "call", "interview"] as Kind[]).map((k) => (
          <SideItem key={k} icon={k} label={kindLabel[k] + (k === "classroom" ? "es" : "s")} count={active.filter((s) => s.kind === k).length}
            color={settings.colorfulLabels ? kindColor[k] : undefined}
            on={is({ type: "kind", kind: k })} onClick={() => go({ type: "kind", kind: k })} />
        ))}
        <div className="side-head">Folders</div>
        {folders.map((f) => (
          <SideItem key={f} icon="folder" label={f} count={active.filter((s) => s.folder === f).length}
            color={settings.colorfulLabels ? folderColor(f) : undefined}
            on={is({ type: "folder", name: f })} onClick={() => go({ type: "folder", name: f })} />
        ))}
        <SideItem icon="plus" label="New folder" dim onClick={() => setFolderPrompt(true)} />
        <div className="side-head">Interviews</div>
        <SideItem icon="spark" label="Start Copilot" onClick={startCopilot} />
        <SideItem icon="interview" label="Practice interview" on={is({ type: "practice" })} onClick={() => go({ type: "practice" })} />
        <div className="spacer" />
        <SideItem icon="trash" label="Trash" count={trashed.length} on={is({ type: "trash" })} onClick={() => go({ type: "trash" })} />
        <SideItem icon="gear" label="Settings" onClick={() => setShowSettings(true)} />
      </nav>

      {list && (
        <section className="list">
          <div className="list-top">
            <input ref={searchRef} className="search" placeholder="Search notes and transcripts (Ctrl+F)" value={search} onChange={(e) => setSearch(e.target.value)} />
          </div>
          {view.type === "folder" && shown.some((s) => s.template !== "studyGuide") && (
            <div className="trash-bar">
              <span className="spacer">One study guide for the whole course.</span>
              <button className="btn" onClick={() => studyGuide(view.name)}>Study guide</button>
            </div>
          )}
          {view.type === "trash" && trashed.length > 0 && (
            <div className="trash-bar">
              <span className="spacer">Notes are deleted after 30 days.</span>
              <button className="btn danger" onClick={() => setConfirm({ text: `Delete all ${trashed.length} notes in the Trash for good? This can't be undone.`,
                action: async () => { await api.emptyTrash(); setSessions(active); setSelected(null); } })}>Empty</button>
            </div>
          )}
          {shown.length === 0 && (
            <div className="empty">
              <h3>{view.type === "trash" ? "Trash is empty" : search ? "No matches" : "No notes yet"}</h3>
              {view.type !== "trash" && !search && <p>Press <b>New note</b> to start.</p>}
            </div>
          )}
          {shown.map((s, i) => (
            <div key={s.id}>
              {(i === 0 || dayLabel(shown[i - 1].date) !== dayLabel(s.date)) && <div className="day">{dayLabel(s.date)}</div>}
              <button className={"row" + (s.id === selected ? " on" : "")} onClick={() => setSelected(s.id)}
                onContextMenu={(e) => { e.preventDefault(); e.stopPropagation(); setSelected(s.id); setMenu({ x: e.clientX, y: e.clientY, s }); }}>
                <b>{recording === s.id && <span className="live-dot" />}{s.title || "Untitled note"}</b>
                {(s.summary || s.userNotes) && <p>{s.summary || s.userNotes}</p>}
                <small>
                  <span>{new Date(s.date * 1000).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })}</span>
                  <span className="tag" style={settings.colorfulLabels ? { background: kindColor[s.kind] + "22", color: kindColor[s.kind] } : undefined}>{s.mode === "copilot" ? "Copilot" : kindLabel[s.kind]}</span>
                  {s.folder && <span style={settings.colorfulLabels ? { color: folderColor(s.folder) } : undefined}>{s.folder}</span>}
                </small>
              </button>
            </div>
          ))}
        </section>
      )}

      <div className="main">
        {update && (
          <div className="update-bar">
            <span className="spacer">Hams {update.version} is available.</span>
            <button className="btn primary" disabled={updating} onClick={installUpdate}>{updating ? "Installing…" : "Install and restart"}</button>
            <button className="btn" onClick={() => setUpdate(null)}>Later</button>
          </div>
        )}
        {error && <div className="update-bar error-bar"><span className="spacer">{error}</span><button className="btn" onClick={() => setError("")}>OK</button></div>}
        {view.type === "home" ? (
          <Home sessions={active} settings={settings} onNew={newNote} onRecord={recordNew} onOpen={open}
            onCopilot={startCopilot} onPractice={() => go({ type: "practice" })} onAsk={() => go({ type: "ask" })}
            onSettings={() => setShowSettings(true)} />
        ) : view.type === "ask" ? <Ask count={active.length} />
        : view.type === "practice" ? <Practice settings={settings} onOpen={open} />
        : current && shown.some((s) => s.id === current.id) ? (
          <NoteView key={current.id} session={current} folders={folders} live={live} recording={recording}
            onRecording={setRecording} onTrash={() => trash(current)} onRestore={() => api.restore(current.id)} onDelete={() => askDelete(current)} />
        ) : (
          <div className="desk"><div className="empty" style={{ margin: "auto" }}><h3>Pick a note</h3><p>or press New note.</p></div></div>
        )}
      </div>

      {menu && (
        <div className="menu" style={{ left: menu.x, top: menu.y }} onClick={(e) => e.stopPropagation()}>
          {menu.s.deletedAt == null ? <>
            <div className="menu-head">Move to folder</div>
            <button onClick={() => { api.update(menu.s.id, { folder: "" }); setMenu(null); }}>None</button>
            {folders.map((f) => <button key={f} onClick={() => { api.update(menu.s.id, { folder: f }); setMenu(null); }}>{f}</button>)}
            <hr />
            <button className="danger" onClick={() => { trash(menu.s); setMenu(null); }}>Move to Trash</button>
          </> : <>
            <button onClick={() => { api.restore(menu.s.id); setMenu(null); }}>Restore</button>
            <button className="danger" onClick={() => { askDelete(menu.s); setMenu(null); }}>Delete for good…</button>
          </>}
        </div>
      )}

      {folderPrompt && <FolderPrompt onDone={(n) => { setFolderPrompt(false); if (n) addFolder(n); }} />}
      {!settings.onboardingDone && <Welcome settings={settings} onDone={setSettings} />}
      {showSettings && <SettingsDialog settings={settings} onClose={() => setShowSettings(false)} onChange={setSettings} onCheckUpdates={() => checkUpdates()} />}
      {confirm && (
        <div className="overlay" onClick={() => setConfirm(null)}>
          <div className="dialog" onClick={(e) => e.stopPropagation()}>
            <p>{confirm.text}</p>
            <div className="row-btns">
              <button className="btn" onClick={() => setConfirm(null)}>Cancel</button>
              <button className="btn primary" onClick={() => { confirm.action(); setConfirm(null); }}>Delete</button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

function FolderPrompt({ onDone }: { onDone: (name: string | null) => void }) {
  const [name, setName] = useState("");
  return (
    <div className="overlay" onClick={() => onDone(null)}>
      <div className="dialog" style={{ width: 380 }} onClick={(e) => e.stopPropagation()}>
        <h3 style={{ marginTop: 0 }}>New folder</h3>
        <div className="field"><input type="text" autoFocus value={name} placeholder="For example a course: BIO 201"
          onChange={(e) => setName(e.target.value)} onKeyDown={(e) => { if (e.key === "Enter") onDone(name); }} /></div>
        <div className="row-btns">
          <button className="btn" onClick={() => onDone(null)}>Cancel</button>
          <button className="btn primary" onClick={() => onDone(name)}>Create</button>
        </div>
      </div>
    </div>
  );
}

function SideItem({ icon, label, count, on, dim, color, onClick }: { icon: string; label: string; count?: number; on?: boolean; dim?: boolean; color?: string; onClick: () => void }) {
  return (
    <button className={"side-item" + (on ? " on" : "") + (dim ? " dim" : "")} onClick={onClick} style={color ? { color } : undefined}>
      <Icon name={icon} /> <span style={color ? { color: "var(--text)" } : undefined}>{label}</span>
      {count !== undefined && count > 0 && <span className="count">{count}</span>}
    </button>
  );
}
