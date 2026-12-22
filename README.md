<div align="center">

<img src="docs/images/icon.png" width="128" alt="Hams icon">

# Hams

**The quiet AI note-taker for classes and calls.**

Hams listens while you type a few keywords. When you stop, it writes clean notes,<br>
a summary and flashcards. It also helps you practice for interviews, out loud.

[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)](#-mac)
[![Windows 10/11](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4)](#-windows)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%2B-555)](#-requirements)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-2dd4bf)](LICENSE)
[![Latest release](https://img.shields.io/github/v/release/nadermasri/hams?color=60a5fa&label=download)](https://github.com/nadermasri/hams/releases/latest)

[**Download for Mac**](https://github.com/nadermasri/hams/releases/latest) · [**Download for Windows**](https://github.com/nadermasri/hams/releases/download/windows-latest/Hams-Windows-setup.exe) · [Install](#-install) · [Features](#-features) · [How to use](#-how-to-use) · [FAQ](#-faq)

<img src="docs/images/notes.png" width="880" alt="Hams showing enhanced lecture notes">

</div>

---

## ✨ Features

### 📝 Notes that write themselves
Press **Record** and type rough notes while Hams listens. When you stop, it turns your notes and the transcript into clean, structured notes, with a summary, key points and action items.

- Works for **classes in the room** (your microphone) and **online calls or classes** (Zoom, Meet, Teams, Webex).
- Pick a template: **Lecture**, **Meeting**, **1:1**, **Interview** or **Study guide**.
- **Bookmark** important moments with ★ or **⌥⇧B**, and they get extra weight in the notes.
- Your notes sit on a clean page, with **My notes**, the **Transcript** and an **Assistant** chat in a side panel next to them.
- Organize with **folders per course**, search everything, and **ask questions** about one note or all of them.
- A calm look based on the logo's green and cream, in light or dark. Prefer more colour? Pick another accent or colour-coded folders in **Settings → General**.
- Deleted notes go to the **Trash**, where you can restore them for 30 days.
- Transcription runs **on your computer** in **English and French**.

<img src="docs/images/home.png" width="880" alt="Hams home screen with quick start actions">

### 🎓 Study tools
- **Flashcards** are made for every class automatically.
- **Quiz me** shows one card at a time and gives you a score at the end.
- **Course study guide**: select a course folder and get one guide built from every class, ready for exam week.
- Export to **PDF**, **Markdown** or **Anki**.

<p align="center">
  <img src="docs/images/flashcards.png" width="560" alt="Flashcards">
  <img src="docs/images/quiz.png" width="300" alt="Quiz mode">
</p>

### 💬 Interview practice
- **Practice interview**: Hams asks you questions out loud, you answer by speaking, and it scores your answer and suggests a stronger one.
- Questions and feedback are based on **your resume and the job description**.
- Every practice session is saved as a note, so you can see what to work on.
- **Copilot** shows short talking points from your own resume during a mock interview or a conversation where AI help is allowed.

### 🔒 Private
- Works with **Claude or ChatGPT**, using your own Anthropic or OpenAI account.
- Your notes and recordings **stay on your computer**. Only text is sent to the AI you choose.
- **Updates itself** when a new version is released.

---

## 📋 Requirements

Hams runs on **Mac** and **Windows**, with the same features on both.

| | Mac | Windows |
|---|---|---|
| **Computer** | Apple Silicon (M1 or newer) | Any 64-bit PC |
| **System** | macOS 26 Tahoe or newer | Windows 10 or 11 |
| **AI** | An **Anthropic or OpenAI API key**, or Claude Code / Codex CLI signed in with your own account | Same |

---

## 📥 Install

### 🍎 Mac

#### Option 1: Homebrew (recommended)

If you have [Homebrew](https://brew.sh), run:

```bash
brew tap nadermasri/hams
```

```bash
brew trust nadermasri/hams
```

```bash
brew install --cask hams
```

Newer Homebrew versions ask you to trust a tap before installing from it; that's what the second command does.

#### Option 2: Download

1. Go to the [**latest release**](https://github.com/nadermasri/hams/releases/latest).
2. Download **`Hams-x.y.z.zip`** under *Assets*.
3. Double-click the zip to unzip it.
4. Drag **Hams** into your **Applications** folder.

#### Opening Hams for the first time

Hams is free and open source, but it isn't notarized by Apple, so the first time you open it macOS shows **"Apple could not verify Hams is free of malware"**. That's expected. To open it:

1. Click **Done** on the warning.
2. Open **System Settings → Privacy & Security**.
3. Scroll down and click **Open Anyway** next to Hams, then confirm.

You only do this once. Later updates open normally.

<details>
<summary>Prefer the Terminal?</summary>

```bash
xattr -dr com.apple.quarantine /Applications/Hams.app
```

</details>

### 🪟 Windows

1. Download [**Hams-Windows-setup.exe**](https://github.com/nadermasri/hams/releases/download/windows-latest/Hams-Windows-setup.exe). It's also listed under each **Hams for Windows** release on the [releases page](https://github.com/nadermasri/hams/releases).
2. Double-click it. Hams installs for your account only, so it doesn't need an administrator password.
3. Open **Hams** from the Start menu.

The installer isn't signed yet, so Windows may show **"Windows protected your PC"**. That's expected. Click **More info**, then **Run anyway**. You only do this once.

Hams lives in the **tray** next to the clock. Closing the window keeps it running so it can offer to take notes when a call starts; right-click the tray icon and choose **Quit** to close it completely.

---

## 🚀 Setup (about 2 minutes)

A welcome guide walks you through these steps the first time you open Hams. You can reopen it any time from **Help → Welcome Guide** on Mac, or **Settings → General → Welcome guide** on Windows.

### 1. Connect your AI

Pick one of these. Whichever you use, it's your own account, so follow your provider's terms and don't share logins.

**API key (recommended)**: create a key in the [Anthropic Console](https://console.anthropic.com) or on the [OpenAI platform](https://platform.openai.com/api-keys), then paste it in **Settings → AI**. It's stored in the Mac's Keychain or Windows Credential Manager, and you pay the provider for what you use.

**Claude Code**: if you already use Claude Code yourself, Hams can run it on your computer. Install it and sign in once. On Mac, in Terminal:

```bash
curl -fsSL https://claude.ai/install.sh | bash
```

On Windows, in PowerShell:

```powershell
irm https://claude.ai/install.ps1 | iex
```

Then, on either:

```bash
claude
```

Inside Claude, type `/login` and sign in with your Claude account. Then close it.

**Codex CLI**: if you already use Codex, install the [Codex CLI](https://github.com/openai/codex) and run `codex login`.

Claude Code and Codex are governed by Anthropic's and OpenAI's own terms for those tools, including any usage limits on your plan. Hams doesn't see or store your login.

Press **Test connection** in the welcome guide (or Settings → AI) to make sure it works.

### 2. Allow permissions

On **Mac**:

| Permission | Why Hams needs it |
|---|---|
| **Microphone** | To hear you and in-person classes |
| **Screen & System Audio Recording** *(optional)* | To hear the other side of online calls. Hams never records your screen |

On **Windows**, there's nothing to allow for call audio: Hams records whatever the PC plays. If it can't hear your microphone, turn on **Settings → Privacy & security → Microphone → Let desktop apps access your microphone**.

### 3. Download the speech model

Pick your language (English or French) and Hams downloads the speech model once: Apple's on-device model on Mac, or Whisper on Windows (about 140 MB). After that, transcription works offline.

The **Home** screen shows a checklist until everything is ready.

---

## 🎯 How to use

### Take notes in class
1. Press **⌘N** (**Ctrl+N** on Windows) for a new note, or click **Class notes** on the Home screen.
2. Choose a folder for the course (e.g. *BIO 201*).
3. Press **Record** and type keywords in **My notes** (the side panel) as the class goes.
4. Press **Stop**. Your full notes, summary and flashcards appear in a few seconds. If you forget, Hams asks after 15 minutes with hardly any talking, then stops by itself (change it in Settings).
5. Ask the **Assistant** in the side panel anything about the class. Press **⌥⌘0** (**Ctrl+Alt+0** on Windows) to hide or show the panel.

### Take notes on a call
Click **Online call or class**. Hams hears both you and the other people. When a Zoom, Meet or Teams call starts, Hams can also offer to start for you.

### Study for an exam
Open the **Flashcards** tab and press **Quiz me**, or select a course folder and press **Course study guide**.

### Prepare for an interview
Add your resume and the job description in **Settings → Profile**, then start **Practice interview** (**⇧⌘P** on Mac). Answer out loud, read the feedback, and try again.

To rehearse with a friend, start **Interview copilot** from the Home screen, the menu bar on Mac, or the tray on Windows. Talking points appear in a small window as they ask questions.

> **Use it fairly.** Only use Copilot in a real interview if the interviewer allows AI help, and never in an exam or graded test. Tell people when you're recording them.

### Keyboard shortcuts

| Mac | Windows | Action |
|---|---|---|
| **⌘N** | **Ctrl+N** | New note |
| **⌘R** | | Record / stop |
| **⌘E** | | Enhance notes again |
| **⇧⌘H** | | Home |
| | **Ctrl+F** | Search |
| **⌥⌘0** | **Ctrl+Alt+0** | Show / hide the side panel |
| **⇧⌘P** | | Practice interview |
| | **Delete** | Move the open note to the Trash |
| **⌥⇧B** | **Alt+Shift+B** | Bookmark this moment *(works in any app)* |
| **⌥⇧Space** | **Alt+Shift+Space** | Copilot: show talking points *(works in any app)* |
| **⌥⇧H** | **Alt+Shift+H** | Copilot: show / hide its window *(works in any app)* |

> 💡 **Tip:** on calls, wear headphones so your microphone doesn't pick up the other side twice.

---

## 🔄 Updates

Hams checks for new versions automatically and asks before installing.

- **Mac:** choose **Hams → Check for Updates…**, or run `brew upgrade --cask hams` with Homebrew.
- **Windows:** a bar appears at the top of the window when an update is ready. Click **Install and restart**. You can also check in **Settings → General**.

---

## ❓ FAQ

<details>
<summary><b>Does it cost anything?</b></summary>

Hams itself is free. The AI is billed by your provider: with an API key you pay Anthropic or OpenAI for what you use (a class's notes usually cost a few cents). If you use Claude Code or Codex, it counts against that account under its own terms.
</details>

<details>
<summary><b>Where are my notes stored?</b></summary>

Only on your computer: in `~/Library/Application Support/Hams` on Mac, or `%APPDATA%\app.hams.windows` on Windows. Audio is transcribed on your computer and is not saved. Only the text of your notes and transcript is sent to the AI to write the notes.
</details>

<details>
<summary><b>Is it secure?</b></summary>

- Your notes folder can only be opened by your Mac account, and API keys are kept in the macOS Keychain (Windows Credential Manager on Windows).
- The AI only reads text and writes an answer. It can't run commands, and on Mac, Codex runs in a macOS sandbox that blocks your documents, SSH keys and other private folders, so nothing said on a call can make it read your files.
- Updates are signed, and Hams refuses any update that isn't.
- There's no Hams server or account: nothing is collected about you.
</details>

<details>
<summary><b>It says "not signed in" or the AI test fails.</b></summary>

Open Terminal (PowerShell on Windows), run `claude`, type `/login` and sign in again. Then press **Test connection** in Settings → AI.
</details>

<details>
<summary><b>It doesn't hear the other side of my call.</b></summary>

**Mac:** turn on Hams in **System Settings → Privacy & Security → Screen & System Audio Recording**, then quit and reopen Hams. If Hams is already on there but still doesn't work, remove it with the **−** button and allow it again.

**Windows:** Hams records the default speaker or headphones. If your call plays through a different device, make that device the default in **Settings → System → Sound**, or choose it in the call app.
</details>

<details>
<summary><b>Can I use Copilot in a real interview or exam?</b></summary>

Only if the people running it allow AI help. Many companies and schools don't, so ask first. If they agree, you can make the Copilot window visible when you share your screen: it's left out by default, and you can change that in Settings (General on Mac, Copilot on Windows).
</details>

<details>
<summary><b>Windows says "Windows protected your PC".</b></summary>

The installer isn't signed with a paid certificate yet. Click **More info**, then **Run anyway**. Updates install without this warning.
</details>

<details>
<summary><b>How do I uninstall it?</b></summary>

**Mac:** drag Hams to the Trash, or run `brew uninstall --cask hams`. To delete your notes too, use `brew uninstall --zap --cask hams` or delete `~/Library/Application Support/Hams`.

**Windows:** open **Settings → Apps → Installed apps**, find Hams and choose **Uninstall**. To delete your notes too, delete the `%APPDATA%\app.hams.windows` folder.
</details>

---

## 🛠 Build from source

The Mac app is a Swift package at the top of the repo. The Windows app is in [`windows/`](windows), built with Tauri (Rust and React); see [windows/README.md](windows/README.md) for how to build it and its code map. The **Windows build** GitHub workflow builds the installer on a Windows machine.

The Mac app requires an Apple Silicon Mac with macOS 26+ and Xcode.

```bash
git clone https://github.com/nadermasri/hams.git
cd hams
./build.sh --run
```

| Command | What it does |
|---|---|
| `./build.sh` | Build `build/Hams.app` (add `--run` to launch it) |
| `./release.sh` | Build the release zip, update feed (`appcast.xml`) and Homebrew cask |
| `build/Hams.app/Contents/MacOS/Hams --demo` | Open Hams with sample notes (used for the screenshots) |
| `swift Tools/make_icon.swift . && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns` | Redraw the app icon |

`build.sh` signs with a local **"Hams Local Signing"** certificate when you have one, so macOS keeps its permissions between builds.

<details>
<summary>Releasing a new version</summary>

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`.
2. Run `./release.sh` (needs the update key at `~/.hams/sparkle_private_key`).
3. `gh release create vX.Y.Z build/release/Hams-X.Y.Z.zip build/release/appcast.xml --repo nadermasri/hams`
4. Copy `build/release/hams.rb` to `Casks/hams.rb` in [homebrew-hams](https://github.com/nadermasri/homebrew-hams) and push.

For Windows: bump `version` in `windows/src-tauri/tauri.conf.json` and `windows/package.json`, then push a tag like `win-v0.1.1`. The workflow builds the installer, publishes a **Hams for Windows** release (never marked "latest", so the Mac feed keeps working), and updates the Windows feed and download link in the `windows-latest` release.
</details>

<details>
<summary>Code map</summary>

| Folder | What |
|---|---|
| `Sources/Hams/App` | App entry, session controller, settings, hotkeys, call detection, updater |
| `Sources/Hams/Audio` | Microphone and system audio capture |
| `Sources/Hams/Transcription` | On-device live transcription |
| `Sources/Hams/AI` | Claude Code, Codex and API providers, prompts |
| `Sources/Hams/Copilot` | Interview practice and Copilot window |
| `Sources/Hams/Notes` | Data models and demo notes |
| `Sources/Hams/UI` | Notes window, home, welcome guide, study tools, settings, menu bar |
</details>

---

## 🙏 Acknowledgements

The Mac app uses [Sparkle](https://sparkle-project.org) for updates (MIT license). The Windows app uses [Tauri](https://tauri.app) (MIT / Apache-2.0) and [whisper.cpp](https://github.com/ggml-org/whisper.cpp) (MIT) for transcription. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## 📄 License

Hams is free software, released under the [GNU General Public License v3.0](LICENSE). You're free to use, study, change and share it. If you share a changed version, it has to stay open source under the same license.

<div align="center">

Made with care by **Nader Al Masri** · [github.com/nadermasri](https://github.com/nadermasri)

</div>
