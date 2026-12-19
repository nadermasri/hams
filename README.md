<div align="center">

<img src="docs/images/icon.png" width="128" alt="Hams icon">

# Hams

**Your quiet note-taker for classes and calls, with an interview copilot.**

Hams listens, you type a few keywords, and when you stop it writes the full notes, a summary and flashcards.
In interviews it can show short answers in a small overlay that's hidden from screen sharing.

*Hams (همس) means "whisper" in Arabic.*

[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)](#install)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-2dd4bf)](LICENSE)
[![Latest release](https://img.shields.io/github/v/release/nadermasri/hams?color=60a5fa)](https://github.com/nadermasri/hams/releases/latest)

</div>

## Features

### 📝 Notes that write themselves
Make a note, press **Record**, and type rough notes while Hams listens. When you stop, Hams combines your notes with the transcript into clean, structured notes. You choose the template: Lecture, Meeting, 1:1, Interview or Study guide. Notes appear as they're written.

- **Classes** in the room (microphone) or **online calls and classes** (Zoom, Meet, Teams audio).
- **Bookmarks**: press ★ or **⌥⇧B** when something matters, and the AI gives that moment extra weight.
- **Folders per course**, search, and **chat with any note** or with all of them.
- Transcription runs **on your Mac** in English or French.

### 🎓 Study tools
- **Flashcards** for every class, and **Quiz me** with a score.
- **Course study guide**: one guide built from every class in a folder, made for exams.
- Export to **PDF**, **Markdown** or **Anki**.

### 💬 Interview copilot
- Hears the interviewer's question and shows a short answer in a floating overlay.
- The overlay is **hidden from screen sharing**. **⌥⇧H** hides it, **⌥⇧Space** answers now.
- Uses your resume and the job description (Settings › Profile).
- **Practice mode** (⇧⌘P): Hams asks questions out loud, you answer by speaking, and it scores your answer and suggests a stronger one.

### 🔒 Private and free to run
- Uses **your own Claude or ChatGPT subscription** through Claude Code or Codex. No API key or extra cost (an API key also works).
- Everything is stored **on your Mac**. Only text goes to the AI.
- **Updates itself** when a new version comes out.

## Install

### Homebrew

```bash
brew install --cask nadermasri/hams/hams
```

### Or download

1. Download **Hams-x.y.z.zip** from the [latest release](https://github.com/nadermasri/hams/releases/latest).
2. Unzip it and drag **Hams** into your **Applications** folder.
3. Open it (see the next section the first time).

### First launch

Hams is free and open source and isn't notarized by Apple, so the first time you open it macOS says **"Apple could not verify Hams…"**. To open it:

1. Click **Done**.
2. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to Hams.

You only do this once. Updates install from inside the app.

<details>
<summary>Prefer the Terminal?</summary>

```bash
xattr -dr com.apple.quarantine /Applications/Hams.app
```

</details>

### Set up

A welcome guide walks you through everything on first launch (Help › Welcome Guide reopens it):

| Step | Why |
|---|---|
| **Connect your AI** | Install [Claude Code](https://claude.ai/code) and sign in once (`claude`, then `/login`), or Codex with `codex login` |
| **Microphone** | Hears you and in-person classes |
| **Screen & System Audio Recording** *(optional)* | Hears the other side of online calls. Hams never records your screen |
| **Speech model** | A one-time download from Apple, so transcription works offline |

The Home screen (⇧⌘H) shows a checklist until everything is ready.

## Using Hams

- **⌘N** new note · **⌘R** record / stop · **⌘E** enhance notes · **⇧⌘P** practice interview · **⇧⌘H** home
- **⌥⇧B** bookmark · **⌥⇧Space** copilot answer · **⌥⇧H** show / hide the copilot overlay (these work from any app)
- The **menu bar icon** starts call notes, class notes or the copilot without opening the window.
- When a call starts in Zoom, Meet, Teams or FaceTime, Hams offers to take notes.

Tip: wear headphones on calls so the mic doesn't pick up the other side too.

## Build from source

Requires an Apple Silicon Mac with macOS 26+ and Xcode.

```bash
git clone https://github.com/nadermasri/hams.git
cd hams
./build.sh --run
```

| Command | What it does |
|---|---|
| `./build.sh` | Build `build/Hams.app` (add `--run` to launch it) |
| `./release.sh` | Build the release zip, update feed (`appcast.xml`) and Homebrew cask |
| `swift Tools/make_icon.swift . && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns` | Redraw the app icon |

`build.sh` signs with a local **"Hams Local Signing"** certificate if you have one, so macOS keeps its permissions between builds. Without it the app is signed ad hoc and you need to allow the microphone and call audio again after each build.

### Releasing a new version

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`.
2. Run `./release.sh`. It needs the update key at `~/.hams/sparkle_private_key`.
3. Publish the zip and update feed: `gh release create vX.Y.Z build/release/Hams-X.Y.Z.zip build/release/appcast.xml --repo nadermasri/hams`
4. Copy `build/release/hams.rb` to `Casks/hams.rb` in the `homebrew-hams` repo and push it.

Installed copies find the update through `releases/latest/download/appcast.xml`.

## Code map

| Folder | What |
|---|---|
| `Sources/Hams/App` | App entry, session controller, settings, hotkeys, call detection, updater |
| `Sources/Hams/Audio` | Microphone + system audio capture (ScreenCaptureKit) |
| `Sources/Hams/Transcription` | On-device live transcription (SpeechAnalyzer) |
| `Sources/Hams/AI` | Claude Code CLI, Codex CLI, API-key providers, prompts |
| `Sources/Hams/Copilot` | Floating overlay (hidden from screen share), practice interviews |
| `Sources/Hams/Notes` | SwiftData models |
| `Sources/Hams/UI` | Notes window, home, welcome guide, study tools, settings, menu bar, theme |

## Acknowledgements

Hams uses [Sparkle](https://sparkle-project.org) for updates (MIT license). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## License

Hams is free software under the [GNU General Public License v3.0](LICENSE).

Made by **Nader Al Masri** · [github.com/nadermasri](https://github.com/nadermasri)
