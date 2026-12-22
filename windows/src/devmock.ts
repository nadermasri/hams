// Dev-only: lets the window code run in a normal browser with sample data, to check layouts.
// Only loaded by `pnpm dev` outside Tauri; never part of the app.
import { mockIPC, mockWindows } from "@tauri-apps/api/mocks";
import { emit } from "@tauri-apps/api/event";

const now = Date.now() / 1000;
const base = { mode: "notes", exchanges: [], language: "en", userNotes: "", enhancedNotes: "", summary: "", keyPoints: [], actionItems: [], flashcards: [], segments: [], chat: [], processingError: "", deletedAt: null, duration: 3000 };
let sessions: any[] = [
  { ...base, id: "bio", title: "Cellular Respiration: Glycolysis to the Krebs Cycle", date: now - 4000, kind: "classroom", template: "lecture", folder: "BIO 201",
    summary: "How cells turn glucose into ATP. The professor flagged net ATP per glucose as an exam question.",
    keyPoints: ["Glycolysis: cytoplasm, 2 ATP", "Krebs: matrix", "ETC makes most ATP"], actionItems: ["Read chapter 9.2–9.4"],
    enhancedNotes: "## Overview\n- Cellular respiration converts **glucose + O₂ → CO₂ + H₂O + ATP**.\n\n## Glycolysis\n- In the **cytoplasm**.\n\n## ★ Exam focus\n> Net ATP per glucose is about **36–38 ATP**.",
    flashcards: [{ question: "Where does glycolysis happen?", answer: "In the cytoplasm." }, { question: "Final electron acceptor?", answer: "Oxygen." }],
    segments: [{ speaker: "Them", text: "Today we're following one glucose molecule.", time: 12 }], userNotes: "glycolysis - cytoplasm\n★ 14:05 exam" },
  { ...base, id: "int", mode: "copilot", title: "Practice interview · Mixed", date: now - 90000, kind: "interview", template: "interview", folder: "",
    exchanges: [{ question: "Tell me about a time you disagreed with a teammate.", answer: "- **Situation:** database choice\n- **Result:** shipped a week early", time: 95 }] },
  { ...base, id: "call", title: "Capstone Project Sync", date: now - 20000, kind: "call", template: "meeting", folder: "", summary: "Demo next Wednesday." },
];
const settings = { provider: "claudeCLI", anthropicModel: "claude-opus-5-5", openaiModel: "gpt-5", copilotApiModel: "claude-haiku-5-5", copilotOpenaiModel: "gpt-5",
  copilotCliModel: "haiku", claudeCliModel: "", claudePath: "", codexPath: "", useApiFallback: true, resumeText: "", jobDescription: "", extraContext: "",
  overlayOpacity: 0.95, hideFromScreenShare: true, autoAnswer: true, detectCalls: true, autoStopMinutes: 15, notifyWhenReady: true, checkUpdates: false, colorfulLabels: false,
  language: "en", captureMic: true, captureCallAudio: true, whisperModel: "base", appearance: "light",
  onboardingDone: !location.search.includes("welcome") };

mockWindows("main");
mockIPC(async (cmd, args: any) => {
  switch (cmd) {
    case "list_sessions": return sessions;
    case "get_settings": return settings;
    case "setup_status": return { claudePath: "C:\\Users\\me\\.local\\bin\\claude.exe", codexPath: null, anthropicKey: false, openAIKey: false, model: true, modelSize: "base", loopback: true, demo: true, version: "0.1.0" };
    case "recording_info": return null;
    case "copilot_state": return { question: "Why do you want to work here?", answer: "- I love building tools students use\n- Your team ships fast\n- I've used your API in two projects", error: "", busy: false, running: true, exchanges: sessions[1].exchanges };
    case "new_session": { const s = { ...base, id: String(Math.random()), title: "", date: Date.now() / 1000, kind: args.kind, template: "lecture", folder: args.folder }; sessions = [s, ...sessions]; return s; }
    case "update_session": { const s = sessions.find((x) => x.id === args.id); Object.assign(s, args.patch); setTimeout(() => emit("session-updated", s)); return s; }
    case "ask_notes": { const t = "The professor said **net ATP per glucose** will be on the exam (Cellular Respiration, BIO 201)."; emit("ai-ask", t); return t; }
    case "practice_question": return "Tell me about a project you're proud of.";
    case "plugin:autostart|is_enabled": return false;
    case "plugin:updater|check": return null;
    default: return null;
  }
}, { shouldMockEvents: true });
