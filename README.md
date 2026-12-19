# همس Hams

A quiet AI companion for your Mac: takes notes on calls and classes, and whispers answers during interviews.
See [SPEC.md](SPEC.md) for the full feature list.

## Requirements
- Apple Silicon Mac, macOS 26 or later, Xcode installed
- One of:
  - **Claude Code CLI**, signed in with a Claude Pro/Max plan: run `claude`, then `/login`
  - **Codex CLI**, signed in with ChatGPT Plus/Pro: `codex login`
  - or an Anthropic / OpenAI API key (Settings › AI)

## Build & run
```bash
scripts/build-app.sh
open build/Hams.app
```
Optionally copy `build/Hams.app` to `/Applications`.

First launch: macOS asks for **Microphone** and **Screen & System Audio Recording** permission
(needed to hear the call). The first session in each language downloads Apple's on-device speech model.

## Use
- **Notes app (Dock):** ⌘N new note → pick a folder (course) and template → **Record** (⌘R).
  Type rough notes in *My notes* while it listens; when you stop, *Enhanced* notes, a summary and
  flashcards are written for you. Ask questions at the bottom of any note, or across all notes.
- **Menu bar icon:** quick **Call notes**, **Class notes** or **Copilot**.
- Copilot hotkeys: **⌥⇧Space** answer what was just said · **⌥⇧H** show/hide the overlay.
- Settings › Profile: paste or import your resume and the job description for tailored answers.
- Settings › AI › **Test connection** checks your CLI sign-in.

Tip: wear headphones on calls so the mic doesn't pick up the other side too.

## Code map
| Folder | What |
|---|---|
| `Sources/Hams/App` | App entry, session controller, settings, hotkeys, call detection |
| `Sources/Hams/Audio` | Microphone + system audio capture (ScreenCaptureKit) |
| `Sources/Hams/Transcription` | On-device live transcription (SpeechAnalyzer) |
| `Sources/Hams/AI` | Claude Code CLI, Codex CLI, API-key providers, prompts |
| `Sources/Hams/Copilot` | Floating overlay (hidden from screen share) |
| `Sources/Hams/Notes` | SwiftData models |
| `Sources/Hams/UI` | Menu bar, history window, settings |
