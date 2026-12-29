<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

A two-pane (Total Commander style) file manager built on top of `rsync`, for **macOS**, **Linux** and **Windows**, **with AI when you want it**.
Transfers with verification, servers over SSH, scheduled backups and secure delete – in a window and in the terminal.
AI is optional and off by default; if you turn it on, it suggests what to do with the selected files and answers questions about them. Website: **[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander/)**

English · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · **[Español](README.es.md)** · **[Polski](README.pl.md)**

**❓ [How-to guide](docs/HOWTO.md)** – step-by-step recipes; the same guide opens from the **?** button in the app window.

![Rsync Commander: two panes, five photos selected for backup](docs/screenshots/en/main.png)
<sub>Linux (KDE), dark appearance; the macOS and Windows windows have the same layout.</sub>

## Optional AI, on your terms

You don't need AI to use Rsync Commander: it is off by default and the app works fully without it. If you turn it on,
it helps with what you already do with files – and it never acts on its own.

- **What to do with the selected?** Say what you want ("get these ready to send to a customer") and the AI proposes
  steps from a fixed set the app can do – new folder, ZIP, PDF, convert images, recognise text, checksums, copy to the
  other pane. You review and untick; nothing is deleted or overwritten. Only names, kinds and sizes are sent.
- **Answers right in the app:** summarise, translate, describe photos, names by content in Batch Rename, sort a messy
  folder (with undo), sum up a folder comparison, explain a failed transfer; describe a search, exclusions or a
  schedule in words and the AI fills in the form.
- **Your key, your choice:** Claude, OpenAI or Gemini with your own API key, or a local model (Ollama, LM Studio) so
  nothing leaves the computer. Without a key: Claude, ChatGPT or Gemini in the browser, or Claude Code, Gemini CLI,
  Codex in the folder. Off until you turn it on; files go out only when you click Send.
- **Claude can use the app** over MCP (`rscc mcp`): back up, copy, verify, "which transfer failed today and why?"
- **Speech to text** with a local whisper – no audio is uploaded.
- **Offline translation** of documents, subtitles (also from MKV videos), PDFs and images through a local Ollama model – nothing leaves the computer.

| | |
|---|---|
| ![What to Do with the Selected? (AI)](docs/screenshots/en/ai-plan.png) | ![AI answer in the app](docs/screenshots/en/ai-answer.png) |
| **What to do with the selected?** – suggested steps, run only after you check them | **Answers right in the app** with your own key |

## What it does

- **Transfers:** copy, move, mirror (`--delete`), checksum verification, pause, cancel and resume, a speed limit you can change on the fly
- **Servers over SSH:** browse, upload and download right in a pane, **server to server** transfer, SMB/AFP/NFS network shares; the free space of a server is shown
- **Cloud storage** through rclone: S3, OneDrive, Dropbox, Google Drive and Proton Drive (experimental) open in a pane; copy both ways, and the result says honestly whether checksums or only sizes were verified (Google Drive through rclone may not work, [details](docs/HOWTO.md#google-drive-three-ways))
- **Tools:** compare folders and files, find files and duplicates, checksums, space usage, batch rename
- **Scheduled backups:** at a time, daily or on chosen weekdays, with old versions kept or dated snapshots
- **Overwrite and Delete** (`F8`) and **erasing or renaming a whole USB stick, memory card or external disk**
- **AI:** own menu, your own API key or a local model, MCP for Claude Desktop and Claude Code, speech to text (see above)
- **Terminal:** `rscc` for scripts and cron, and `rscc ui` – two panes like mc
- **Send to a TV or projector:** videos, music, photos and slides without a cable (DLNA and Chromecast), controlled from the computer
- **PDF and video tools:** split, extract pages, rotate, reduce, lock and unlock PDFs; keep chosen audio tracks and subtitles of MKV videos, also of several videos at once (the free Ghostscript and MKVToolNix are only called, not bundled)
- **Network devices:** serial console and TFTP upload/download
- Tabs, favorites, Finder-style clipboard, drag and drop, preview, file information (Get Info) and editing
- Six interface languages (English, Slovak, Czech, French, Spanish, Polish), light and dark themes, a Norton / Volkov Commander theme

Every feature in detail: **[All features](docs/FEATURES.md)**. On the website: [everything it can do](https://lacike007.github.io/rsync-commander/features.html) and [how it is tested](https://lacike007.github.io/rsync-commander/features.html#testing).

**New in 3.5:** **offline translation** of documents, subtitles (also from MKV videos), PDFs and images through a local
Ollama model, **speech to text** that saves every sentence and can continue, **cloud storage** through rclone (S3,
OneDrive, Dropbox, Google Drive, Proton Drive – experimental) with honest verification, a **Features and add-ons**
window, versions and updates of helper tools, a short tour at the first start, **Time Machine** on the Mac, ejecting
all volumes of a disk, 4K videos on Chromecast converted to 1080p, a native **Windows ARM64** build and an **AppImage**
for Linux.
[Release notes](https://github.com/Lacike007/rsync-commander/releases/latest)

**Coming in the next version (Mac):** the app comes with its own **GNU rsync** and no longer uses the `openrsync` built
into macOS. With `openrsync` a move can hang forever, and a mirror that keeps older versions can delete files without
saving them while reporting success.

| | |
|---|---|
| ![Right-click menu of a document with Quick actions: compress, create PDF, translate](docs/screenshots/en/context-menu.png) | ![Quick actions for three photos: compress, convert, PDF, recognise text, rotate, translate](docs/screenshots/en/context-image.png) |
| **Right-click a document** | **Right-click photos** |
| ![Quick actions for a lecture recording: speech to text, audio tracks and subtitles, translate](docs/screenshots/en/context-media.png) | ![Right-click menu with the AI submenu: ask about the selected files or open an AI agent in the folder](docs/screenshots/en/context-ai.png) |
| **Right-click a video** | **AI from the right-click menu** |
| ![Helper Tools for audio and video: one is missing, with the command to install it, and one uses your own path](docs/screenshots/en/helper-media.png) | ![Proposal to sort eight files into four folders, each row can be unticked](docs/screenshots/en/ai-tidy.png) |
| **It checks its helper tools** | **Sort a folder** |
| ![AI menu](docs/screenshots/en/ai-menu.png) | ![Settings – AI with Key](docs/screenshots/en/settings-ai.png) |
| **AI menu** next to Tools | **Settings → AI** – Claude, OpenAI, Gemini or a local model |
| ![Tools menu](docs/screenshots/en/tools.png) | ![Folder comparison](docs/screenshots/en/compare.png) |
| **Tools menu** | **Folder comparison** – choose the direction for each file |
| ![What takes up space](docs/screenshots/en/space.png) | ![Find duplicates](docs/screenshots/en/duplicates.png) |
| **What takes up space** | **Find duplicates** by content |
| ![Information about a video file: length, resolution, audio tracks, subtitles](docs/screenshots/en/info.png) | ![Send to a TV or projector: list of devices](docs/screenshots/en/send-tv.png) |
| **Information** about a file (Alt+Enter), here a video | **Send to a TV or projector** without a cable |
| ![Translate a subtitle file: target language, tone and local model](docs/screenshots/en/translate.png) | ![Finished speech to text window with the text, the saved file and Show in Pane](docs/screenshots/en/transcribe.png) |
| **Offline translation** of subtitles and documents | **Speech to text** on your own computer |
| ![A cloud folder open in the left pane next to a local backup](docs/screenshots/en/cloud-pane.png) | ![Features and Add-ons window with the state of each group of features](docs/screenshots/en/features.png) |
| **A cloud folder in a pane,** copy it both ways | **Features and add-ons:** what is ready and what is missing |
| ![rscc ui – two panes in the terminal](docs/screenshots/en/terminal-panes.png) | ![rscc commands in the terminal](docs/screenshots/en/terminal-commands.png) |
| **`rscc ui`** – two panes in the terminal, also over ssh | **`rscc`** in scripts and cron – copy and verify with checksums |

![Serial console](docs/screenshots/en/serial.png)

## Install

**macOS** (13 or later) and **Linux** – one command:

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

On Ubuntu 24.04 and Linux Mint 22 (same base) the one command works too: those systems have no PySide6 packages, so it installs from the tar.gz with its own Python environment. New versions then do not come through apt: the app tells you about them and opens the release page, or run the command again.

On the Mac you can also download `RsyncCommander.zip` from the [latest release](https://github.com/Lacike007/rsync-commander/releases/latest).

**Linux** (Debian 13+, Ubuntu 25.04+, KDE neon – systems that ship PySide6), apt repository, manual steps:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update && sudo apt install rsync-commander
```

**Windows** (10 or 11, 64-bit): download `rsync-commander-<version>-windows-x64-setup.exe` from the
[releases page](https://github.com/Lacike007/rsync-commander/releases/latest) and run it (no administrator rights needed).

**Windows on ARM** (ARM64, e.g. Snapdragon laptops): download `rsync-commander-<version>-windows-arm64-setup.exe` instead – a native build (portable: `…-windows-arm64-portable.zip`, `…-windows-arm64-cli-portable.zip`). The bundled rsync, ssh and bsdtar are x64 programs that Windows runs emulated. The x64 installer also works on ARM.

**Portable** (Windows and Linux, nothing to install – also from a USB stick): unpack
`rsync-commander-<version>-windows-x64-portable.zip` or `rsync-commander-<version>-linux-x86_64-portable.tar.gz` and
start `Rsync Commander.exe` or `./rsync-commander`. Settings, favorites and logs stay in the `data` folder next to it,
saved server passwords are off by default, and favorites on the stick still work when it gets another drive letter.
Windows SmartScreen warns about the unsigned program the first time (More info → Run anyway). The Mac zip runs from
anywhere already. For the terminal only (rscc with its two panes, no window), smaller: `…-windows-x64-cli-portable.zip` and `…-linux-x86_64-cli-portable.tar.gz`. Details: `portable.txt` in the archive.

**AppImage** (Linux x86_64, one file, brings its own Python and Qt): `chmod +x rsync-commander-<version>-linux-x86_64.AppImage && ./rsync-commander-<version>-linux-x86_64.AppImage` – needs rsync and ssh from your system and FUSE (or `--appimage-extract-and-run`); see [docs/INSTALL.md](docs/INSTALL.md#appimage-linux-x86_64).

More: **[docs/INSTALL.md](docs/INSTALL.md)** – requirements, other Linux distributions, building from source.

## Documentation

- [How-to guide](docs/HOWTO.md) – step-by-step recipes
- [All features](docs/FEATURES.md) – features, usage, good to know
- [Installation details](docs/INSTALL.md) – requirements, rsync, Linux, Windows
- [Security](SECURITY.md) – how the app protects your data; reporting a vulnerability
- [Development](docs/DEVELOPMENT.md) – building, tests, licenses of bundled components
- `man rscc` – the terminal command

## License and contributing

[MIT](LICENSE) – use, modify and redistribute the code freely; just keep the license text.
Forks and pull requests are welcome.

The macOS app bundles GNU rsync (GPL-3.0-or-later, with popt and zlib).
The Windows installer bundles rsync, OpenSSH and other GPL/LGPL programs from [MSYS2](https://www.msys2.org).
Their exact source archives are published for each version in
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases), and the complete
corresponding source code is also available on request through an issue. Licenses of all bundled components and
trademark notes: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#licenses-of-bundled-components-and-trademarks).

Have an idea or found a problem?

- [Suggestion or bug](https://github.com/Lacike007/rsync-commander/issues/new/choose) – via Issues
- [Question or comment](https://github.com/Lacike007/rsync-commander/discussions) – via Discussions
- E-mail (no GitHub account needed): <rsynccommander.relapse181@passmail.net>
