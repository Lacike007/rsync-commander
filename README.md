<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

A two-pane (Total Commander style) file manager built on top of `rsync`, for **macOS**, **Linux** and **Windows**.
Transfers with verification, servers over SSH, scheduled backups, secure delete and optional AI help – in a window and in the terminal.

English · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · **[Español](README.es.md)** · **[Polski](README.pl.md)**

**❓ [How-to guide](docs/HOWTO.md)** – step-by-step recipes; the same guide opens from the **?** button in the app window.

![Rsync Commander: two panes, five photos selected for backup](docs/screenshots/en/main.png)
<sub>Linux (KDE), dark appearance; the macOS and Windows windows have the same layout.</sub>

## What it does

- **Transfers:** copy, move, mirror (`--delete`), checksum verification, pause, cancel and resume, a speed limit you can change on the fly
- **Servers over SSH:** browse, upload and download right in a pane, **server to server** transfer, SMB/AFP/NFS network shares
- **Tools:** compare folders and files, find files and duplicates, checksums, space usage, batch rename
- **Scheduled backups:** at a time, daily or on chosen weekdays, with old versions kept or dated snapshots
- **Overwrite and Delete** (`F8`) and **erasing a whole USB stick or memory card**
- **AI:** own menu, your own API key, MCP for Claude Desktop and Claude Code, speech to text with a local whisper
- **Terminal:** `rscc` for scripts and cron, and `rscc ui` – two panes like mc
- **Network devices:** serial console and TFTP upload/download
- Tabs, favorites, Finder-style clipboard, drag and drop, preview and editing
- Six interface languages (English, Slovak, Czech, French, Spanish, Polish), light and dark themes, a Norton / Volkov Commander theme

Every feature in detail: **[All features](docs/FEATURES.md)**.

**New in 3.1:** **Overwrite and Delete** (with honest advice per disk), a full two-pane terminal version
(`rscc ui`), **scheduled transfers and backups**, **network-disk safety** (nothing lands on the local disk when a
share disappears), more **AI** (Copilot, sort a folder, MCP) and Settings in six tabs.
[Release notes](https://github.com/Lacike007/rsync-commander/releases/latest)

**Coming in the next version:** **server to server** transfer, **erasing a whole USB stick or memory card**, an
**AI menu** with "what to do with the selected items", **speech to text** with a local whisper (model manager in
Settings → AI) and **lists in a pane** (Open File List).

| | |
|---|---|
| ![Tools menu](docs/screenshots/en/tools.png) | ![Folder comparison](docs/screenshots/en/compare.png) |
| **Tools menu** | **Folder comparison** – choose the direction for each file |
| ![What takes up space](docs/screenshots/en/space.png) | ![Find duplicates](docs/screenshots/en/duplicates.png) |
| **What takes up space** | **Find duplicates** by content |
| ![rscc ui – two panes in the terminal](docs/screenshots/en/terminal-panes.png) | ![rscc commands in the terminal](docs/screenshots/en/terminal-commands.png) |
| **`rscc ui`** – two panes in the terminal, also over ssh | **`rscc`** in scripts and cron – copy and verify with checksums |

![Serial console](docs/screenshots/en/serial.png)

## Install

**macOS** (13 or later) and **Linux** – one command:

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

On the Mac you can also download `RsyncCommander.zip` from the [latest release](https://github.com/Lacike007/rsync-commander/releases/latest).

**Linux** (Ubuntu, Debian, KDE neon, Mint), apt repository:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update && sudo apt install rsync-commander
```

**Windows** (10 or 11, 64-bit): download `rsync-commander-<version>-windows-x64-setup.exe` from the
[releases page](https://github.com/Lacike007/rsync-commander/releases/latest) and run it (no administrator rights needed).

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

The Windows installer bundles rsync, OpenSSH and other GPL/LGPL programs from [MSYS2](https://www.msys2.org).
Their exact source archives are published for each version in
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases), and the complete
corresponding source code is also available on request through an issue. Licenses of all bundled components and
trademark notes: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#licenses-of-bundled-components-and-trademarks).

Have an idea or found a problem?

- [Suggestion or bug](https://github.com/Lacike007/rsync-commander/issues/new/choose) – via Issues
- [Question or comment](https://github.com/Lacike007/rsync-commander/discussions) – via Discussions
