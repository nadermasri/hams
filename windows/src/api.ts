// Calls into the Rust side, plus the types it sends back.
import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";

export type Kind = "call" | "classroom" | "interview";
export type Template = "auto" | "lecture" | "meeting" | "oneOnOne" | "interview" | "studyGuide";

export interface Segment { speaker: string; text: string; time: number }
export interface Flashcard { question: string; answer: string }
export interface ChatMessage { fromUser: boolean; text: string }
export interface Exchange { question: string; answer: string; time: number }
export interface Session {
  id: string; mode: "notes" | "copilot" | ""; exchanges: Exchange[]; title: string; date: number; duration: number; kind: Kind; template: Template;
  language: string; folder: string; userNotes: string; enhancedNotes: string; summary: string;
  keyPoints: string[]; actionItems: string[]; flashcards: Flashcard[]; segments: Segment[];
  chat: ChatMessage[]; processingError: string; deletedAt: number | null;
}
export type Provider = "anthropicAPI" | "openAIAPI" | "claudeCLI" | "codexCLI";
export interface Settings {
  provider: Provider; anthropicModel: string; openaiModel: string;
  copilotApiModel: string; copilotOpenaiModel: string; copilotCliModel: string; claudeCliModel: string;
  claudePath: string; codexPath: string; useApiFallback: boolean;
  resumeText: string; jobDescription: string; extraContext: string;
  overlayOpacity: number; hideFromScreenShare: boolean; autoAnswer: boolean; detectCalls: boolean; autoStopMinutes: number;
  notifyWhenReady: boolean; checkUpdates: boolean; colorfulLabels: boolean;
  language: string; captureMic: boolean; captureCallAudio: boolean;
  whisperModel: "base" | "small"; appearance: "system" | "light" | "dark"; onboardingDone: boolean;
}
export interface SetupStatus {
  claudePath: string | null; codexPath: string | null; anthropicKey: boolean; openAIKey: boolean; model: boolean;
  modelSize: string; loopback: boolean; demo: boolean; version: string;
}
export interface CopilotState { question: string; answer: string; error: string; busy: boolean; running?: boolean; exchanges?: Exchange[] }
export interface Round { question: string; answer: string; feedback: string }

export const api = {
  list: () => invoke<Session[]>("list_sessions"),
  create: (kind: Kind, folder = "") => invoke<Session>("new_session", { kind, folder }),
  update: (id: string, patch: Partial<Pick<Session, "title" | "userNotes" | "enhancedNotes" | "folder" | "kind" | "template" | "language">> & { clearChat?: boolean }) =>
    invoke<Session>("update_session", { id, patch }),
  trash: (id: string) => invoke("trash_session", { id }),
  restore: (id: string) => invoke("restore_session", { id }),
  remove: (id: string) => invoke("delete_session", { id }),
  emptyTrash: () => invoke("empty_trash"),
  settings: () => invoke<Settings>("get_settings"),
  saveSettings: (settings: Settings) => invoke("save_settings", { settings }),
  setKey: (name: "anthropicKey" | "openAIKey", value: string) => invoke("set_api_key", { name, value }),
  setup: () => invoke<SetupStatus>("setup_status"),
  testAI: () => invoke<string>("test_ai"),
  enhance: (id: string) => invoke("enhance", { id }),
  chat: (id: string, text: string) => invoke("chat", { id, text }),
  downloadModel: () => invoke("download_model"),
  start: (id: string, mic?: boolean, call?: boolean) => invoke("start_recording", { id, mic, call }),
  stop: () => invoke("stop_recording"),
  keepRecording: () => invoke("keep_recording"),
  recording: () => invoke<{ id: string; mode: string; elapsed: number } | null>("recording_info"),
  bookmark: () => invoke("bookmark"),
  studyGuide: (folder: string) => invoke<string>("study_guide", { folder }),
  askNotes: (question: string) => invoke<string>("ask_notes", { question }),
  writeFile: (path: string, text: string) => invoke("write_text_file", { path, text }),
  startCopilot: () => invoke<Session>("start_copilot_cmd"),
  copilotState: () => invoke<CopilotState>("copilot_state"),
  answerNow: () => invoke("answer_now_cmd"),
  copilotAsk: (question: string) => invoke("copilot_ask", { question }),
  overlay: (show: boolean) => invoke("overlay_visibility", { show }),
  closePrompt: () => invoke("close_prompt"),
  recordDetectedCall: () => invoke("record_detected_call"),
  practiceQuestion: (style: string, asked: string[]) => invoke<string>("practice_question", { style, asked }),
  practiceListen: () => invoke("practice_listen_start"),
  practiceStop: () => invoke<string>("practice_listen_stop"),
  practiceFeedback: (question: string, answer: string) => invoke<string>("practice_feedback", { question, answer }),
  practiceSave: (style: string, rounds: Round[]) => invoke<Session | null>("practice_save", { style, rounds }),
};

/// The note as Markdown, for copying and exporting.
export function toMarkdown(s: Session) {
  let md = `# ${s.title || "Untitled note"}\n\n_${new Date(s.date * 1000).toLocaleString()} · ${kindLabel[s.kind]}${s.folder ? " · " + s.folder : ""}_\n\n`;
  if (s.summary) md += `## Summary\n\n${s.summary}\n\n`;
  if (s.keyPoints.length) md += `## Key points\n\n${s.keyPoints.map((k) => "- " + k).join("\n")}\n\n`;
  if (s.actionItems.length) md += `## Action items\n\n${s.actionItems.map((k) => "- [ ] " + k).join("\n")}\n\n`;
  md += s.enhancedNotes ? s.enhancedNotes + "\n\n" : s.userNotes ? `## My notes\n\n${s.userNotes}\n\n` : "";
  if (s.exchanges.length) md += `## Questions answered\n\n${s.exchanges.map((e) => `### ${e.question}\n\n${e.answer}`).join("\n\n")}\n\n`;
  if (s.flashcards.length) md += `## Flashcards\n\n${s.flashcards.map((c) => `- **${c.question}** ${c.answer}`).join("\n")}\n\n`;
  if (s.segments.length) md += `## Transcript\n\n${s.segments.map((g) => `[${stamp(g.time)}] **${g.speaker}:** ${g.text}`).join("\n\n")}\n`;
  return md;
}

/// Anki imports tab-separated "front<TAB>back" lines.
export function toAnki(s: Session) {
  const clean = (t: string) => t.replace(/[\t\n]+/g, " ");
  return s.flashcards.map((c) => `${clean(c.question)}\t${clean(c.answer)}`).join("\n");
}

export const kindColor: Record<Kind, string> = { classroom: "#4A7FB5", call: "#2F8F6B", interview: "#B5764A" };
export function folderColor(name: string) {
  const hues = [150, 210, 30, 280, 0, 190, 45, 330];
  let h = 0; for (const ch of name) h = (h * 31 + ch.charCodeAt(0)) >>> 0;
  return `hsl(${hues[h % hues.length]} 38% 45%)`;
}

export const on = listen;

export const kindLabel: Record<Kind, string> = { call: "Call", classroom: "Class", interview: "Interview" };
export const templateLabel: Record<Template, string> = {
  auto: "Auto", lecture: "Lecture", meeting: "Meeting", oneOnOne: "1:1", interview: "Interview", studyGuide: "Study guide",
};

export function stamp(t: number) {
  t = Math.max(0, Math.floor(t));
  const h = Math.floor(t / 3600), m = Math.floor(t / 60) % 60, s = t % 60;
  return h ? `${h}:${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}` : `${m}:${String(s).padStart(2, "0")}`;
}

export function dayLabel(date: number) {
  const d = new Date(date * 1000), today = new Date();
  const days = Math.round((new Date(today.toDateString()).getTime() - new Date(d.toDateString()).getTime()) / 86400000);
  if (days === 0) return "Today";
  if (days === 1) return "Yesterday";
  return d.toLocaleDateString(undefined, { weekday: "long", day: "numeric", month: "short" });
}

/// Light or dark, following Windows unless the user picked one. Returns a cleanup function.
export function applyAppearance(mode: Settings["appearance"]) {
  const mq = window.matchMedia("(prefers-color-scheme: dark)");
  const apply = () => document.documentElement.classList.toggle("dark", mode === "dark" || (mode === "system" && mq.matches));
  apply();
  mq.addEventListener("change", apply);
  return () => mq.removeEventListener("change", apply);
}
