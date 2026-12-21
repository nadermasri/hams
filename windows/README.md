# Hams for Windows

The Windows version of Hams: record a class or a call, and Hams writes the notes. It has the same features as the Mac app: enhanced notes, flashcards and a quiz, asking across all your notes, course study guides, and interview practice. Your notes are stored only on the PC.

Needs Windows 10 or 11 (64-bit).

## What it does

- **Notes:** type rough notes while you listen. Press **Write notes** and the AI expands them with the transcript into a summary, key points, action items, flashcards and a quiz. **★ Mark** flags a moment the notes should cover well.
- **Recording:** your microphone is "Me". Whatever the PC plays (Zoom, Teams, Meet, a lecture video) is "Them", recorded through Windows loopback, so no virtual audio driver is needed. Pick microphone only, call audio only, or both.
- **Transcription:** runs offline with Whisper. The speech model downloads once (140 MB, or 470 MB for the more accurate one).
- **Call detection:** when an app starts using the microphone (Zoom, Teams, Webex, Slack, Discord, or a browser for Meet), Hams offers to take notes.
- **Ask your notes:** ask a question across every class and call, and get the answer with the notes it came from.
- **Study guide:** one guide for a whole course folder.
- **Practice interview:** Hams asks questions out loud, you answer, and it scores the answer and shows a stronger one.
- **Interview Copilot:** a small window with talking points from your resume, for mock interviews or conversations where AI help is allowed. It's left out of screen shares by default; you can change that in Settings › Copilot. Don't use it in exams, or in interviews that don't allow AI help.
- **Export:** copy as Markdown, save as Markdown or PDF, or export flashcards for Anki.
- **Library:** types, folders, search over notes and transcripts, a right-click menu, and a Trash that empties itself after 30 days.
- **Tray and shortcuts:** Hams stays in the tray by the clock. **Alt+Shift+Space** shows talking points for what was just asked, **Alt+Shift+H** shows or hides the Copilot, **Alt+Shift+B** marks a moment. In the app, **Ctrl+N** makes a note, **Ctrl+F** searches, **Ctrl+Alt+0** shows or hides the side panel, and **Delete** moves the open note to the Trash.
- **AI:** an Anthropic or OpenAI API key (stored in Windows Credential Manager). Claude Code or Codex also work if they're installed and signed in; Hams runs them with no tools. Check that your plan's terms allow use in other apps; an API key is the safer choice.
- **Updates:** Hams checks for new versions and installs them when you agree.

## Install

Download `Hams_x.y.z_x64-setup.exe` from the [releases page](https://github.com/nadermasri/hams/releases), run it, then open Hams from the Start menu. The installer isn't signed yet, so Windows SmartScreen may warn you. Click **More info**, then **Run anyway**.

## Where things are stored

Everything lives in `%APPDATA%\app.hams.windows`: `Hams.sqlite` (your notes), `settings.json`, and `models\` (the speech model). API keys are in Windows Credential Manager under `app.hams.windows`.

## Build it yourself

You need Node 22+, pnpm, Rust, CMake, and LLVM (for whisper.cpp).

```
pnpm install
pnpm tauri dev      # run it
pnpm tauri build    # make the installer in src-tauri/target/release/bundle/nsis
```

On GitHub, the **Windows build** workflow (Actions tab → Run workflow) builds the installer on a Windows machine. Pushing a tag like `win-v0.1.0` publishes it as a release and updates the feed that installed copies check (`latest.json` in the `windows-latest` release). Updates are signed: the workflow needs the `TAURI_SIGNING_PRIVATE_KEY` secret, and the matching public key is in `tauri.conf.json`. Windows releases are never marked "latest", so the Mac app's updates keep working.

## Code map

- `src-tauri/src/lib.rs`: the commands the window calls (notes, recording, AI, settings).
- `audio.rs`: microphone and loopback capture, resampled to 16 kHz.
- `transcribe.rs`: Whisper, splitting speech at pauses.
- `ai.rs`: the Anthropic API (official Rust SDK), the OpenAI API, and the Claude Code and Codex CLIs (run with no tools).
- `system.rs`: the Copilot window, the call prompt, call detection, the tray and the global shortcuts.
- `prompts.rs`: the same instructions the Mac app uses.
- `store.rs`: SQLite storage and the Trash.
- `src/`: the React windows: `App.tsx`, `NoteView.tsx`, `Home.tsx`, `Ask.tsx`, `Practice.tsx`, `Welcome.tsx`, `SettingsDialog.tsx`, plus `Overlay.tsx` (Copilot) and `CallPrompt.tsx`. `devmock.ts` fills the window with sample data when you open `pnpm dev` in a normal browser.
