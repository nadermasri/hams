# Hams (همس) — Product Spec

> "Whisper." A quiet AI companion for your Mac that listens to calls and classes,
> takes notes, and whispers answers during interviews.

Personal use (owner + a friend). Not a commercial product.

## Platform
- Native macOS app, **macOS 26+ on Apple Silicon**, Swift / SwiftUI.
- **Both a full Dock app and a menu bar app.** The Dock app is the notes workspace;
  the menu bar is for quick start/stop and Copilot. ("Show in Dock" can be turned off.)
- Not sandboxed (it needs to launch the Claude Code / Codex CLIs).

## The notes app (classes, calls, interviews)
- Three columns: **library** (All notes, Ask all notes, Classes / Calls / Interviews, **Folders** e.g. per course)
  → **notes list** grouped by day, with search → **note editor**.
- Each note has:
  - **My notes**: a notepad you type rough notes into *while Hams records*.
  - **Enhanced**: AI notes that keep your notes as the skeleton and fill them in from the transcript,
    following a **template**: Auto, Lecture, Meeting, 1:1, Interview, Study guide. Editable afterwards.
  - **Transcript** (live while recording), **Flashcards** (classes), **Copilot** answers (interviews).
  - **Ask about this note**: a chat at the bottom of every note.
  - Record / Stop / **Resume** recording into the same note; mic-only (in-person class) or call audio.
- Enhanced notes are written automatically when recording stops; **Note › Enhance (⌘E)** regenerates.
- Enhanced notes **stream in** as they are written.
- **Bookmarks**: ★ button or ⌥⇧B during recording drops "★ 12:34" into My notes; the AI gives that moment extra weight.
- **Echo removal**: when the mic hears the call through speakers, the duplicate "Me" line is dropped.
- If call-audio permission is missing, recording continues with the microphone and shows how to fix it.
- Shortcuts: ⌘N new note, ⌘R record/stop, ⌘E enhance, ⇧⌘P practice interview.

## Study tools
- **Quiz me**: one flashcard at a time, Space to reveal, 1 = missed, 2 = got it, score at the end, retry missed.
- **Course study guide**: select a folder → one guide across all its classes, with 15-30 flashcards.
- **Export**: Markdown, **PDF** (paginated), flashcards for **Anki** (tab-separated .txt).

## Mode 1 — Notes (calls & classes)
- Sources: **system audio** (Zoom, Meet, Teams, etc. via ScreenCaptureKit) and/or **microphone** (classes, in-person).
- Live, timestamped **transcript** with speaker labels: **Me** (mic) / **Them** (system audio).
- At the end: **summary, key points, action items**, auto title.
- **Class mode**: study notes organized by topic, definitions, **flashcards / quiz questions**.
- **Ask your notes**: chat across all saved sessions ("what did the prof say about X?").
- Export to Markdown.

## Mode 2 — Copilot (interviews)
- Small **floating overlay**: translucent, adjustable opacity, draggable,
  **hidden from screen sharing** (`NSWindow.sharingType = .none`; verify with a test share).
- Triggers:
  - **Auto-detect** questions from the other side (question marks + EN/FR question patterns).
  - **Hotkey**: `⌥⇧Space` answers whatever was just said.
  - **Type** your own question in the overlay.
- Answers are **short bullets**, grounded in your **resume, job description and notes** (Profile in Settings).
- **Hide hotkey**: `⌥⇧H` toggles the overlay instantly.
- Uses a **faster model** for live answers (default `haiku` via the CLI, about 2× faster than Opus); set in Settings › AI.
- **Answer history**: ◀ ▶ in the overlay to look back at earlier answers.
- **Practice interview** (⇧⌘P): Hams asks tailored questions (optionally out loud), you answer by speaking,
  it scores the answer and suggests a stronger one. Saved as an Interview note.

## AI access
| Priority | Provider | How |
|---|---|---|
| 1 (default) | **Claude Code CLI** | `claude -p --output-format stream-json`, signed in with your Claude Pro/Max subscription |
| 1 (alt) | **Codex CLI** | `codex exec`, signed in with "Sign in with ChatGPT" (Plus/Pro) |
| Fallback | **API key** | Anthropic or OpenAI key stored in the macOS Keychain; used if the CLI is missing or fails |

Each user installs and signs in to the CLI on their own Mac. Subscriptions are never shared.

## Transcription
- **On-device** with Apple's `SpeechAnalyzer` / `SpeechTranscriber` (macOS 26). Free, private, offline.
- Languages: **English and French** (chosen per session; auto-detect is a later feature).

## Session start
- Hams watches for a call (Zoom/Teams/Webex/FaceTime running + microphone in use by another app)
  and shows a small prompt: **"Start Notes or Copilot?"**
- Can always be started manually from the menu bar.

## Storage
- **Local only** (SwiftData in `~/Library/Application Support/Hams`). Markdown export.

## Permissions
- Microphone, Screen & System Audio Recording (for call audio), Speech Recognition.

## Roadmap
- **v1 (this build)**: both modes end to end with Claude Code CLI; Codex CLI + API key fallback; history window; class notes and flashcards; ask-your-notes.
- **v1.1**: polish overlay, language auto-detect, PDF resume import, better speaker separation.
- **v2**: Notion/Obsidian export, iCloud sync (optional), meeting calendar integration.

## Etiquette
Some places require everyone's consent before a call is recorded or transcribed. Tell people when Hams is taking notes.
