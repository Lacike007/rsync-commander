<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

A two-pane (Total Commander style) file manager built on top of `rsync`, for **macOS**
(with Finder context-menu integration and progress in the menu bar), **[Linux](#linux-kde-and-other-desktops)**
and **[Windows](#windows)**.

English · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · **[Español](README.es.md)** · **[Polski](README.pl.md)**

**❓ [How-to guide](docs/HOWTO.md)** – step-by-step recipes: copying to an external drive,
safe moves, mirror backups, verification, SSH, favorites, troubleshooting. The same guide
opens from the **?** button in the app window.

![Rsync Commander: two panes, five photos selected for backup](docs/screenshots/en/main.png)
<sub>Linux (KDE), dark appearance; the macOS and Windows windows have the same layout.</sub>

**New in 3.1:** **Overwrite and Delete** (with honest advice per disk), a full two-pane terminal version
(`rscc ui`), **scheduled transfers and backups**, **network-disk safety** (nothing lands on the local disk when a
share disappears), more **AI** (Copilot, sort a folder, MCP) and Settings in six tabs.
[Release notes](https://github.com/Lacike007/rsync-commander/releases/latest)

**Coming in the next version:** **server to server** transfer, **erasing a whole USB stick or memory card**, an
**AI menu** with "what to do with the selected items", **speech to text** with a local whisper (model manager in
Settings → AI) and **lists in a pane** (Open File List).

- copy, move, mirror (`--delete`) and checksum verification
- asks before overwriting: lists the files that already exist in the destination and differ, with sizes on both sides
- a speed limit you can change while a transfer is running
- pause, cancel, and resume of interrupted transfers
- progress in the window (status line and a collapsible rsync output pane), in a Transfers window, in the menu bar, on the Dock icon and optionally in Terminal
- create, rename and delete folders right in the panes; editable favorites
- **Overwrite and Delete** (`F8`): files are overwritten before they are removed – reliable on USB sticks, memory cards and hard disks; on SSDs, copy-on-write file systems, network disks and cloud folders the app says honestly that it guarantees nothing. See [Overwrite and Delete](docs/HOWTO.md#overwrite-and-delete)
- folder comparison with a preview: for each file you choose whether and in which direction it is transferred
- saved jobs (e.g. a regular backup in one click), an optional transfer queue
- clipboard like in Finder (`⌘C`, `⌘V`, `⌥⌘V`), drag and drop between panes and from/to Finder
- tabs in panes, back/forward history, quick filter, folder sizes, file search, batch rename, Terminal or SSH in the open folder
- interface in English, Slovak, Czech, French, Spanish and Polish, switchable at runtime
- light and dark appearance, or follow the system; a Norton / Volkov Commander theme (blue panels, yellow headers, double frame) and custom colors
- open files in their default apps, preview with Space (Quick Look), edit in an editor with F4 – including files on a server
- servers over SSH: browse right in a pane, upload and download, key files, passwords in the macOS Keychain, import of FileZilla sites; SMB/AFP/NFS network shares
- **server to server:** server A in one pane, server B in the other, `F5` – rsync runs on A and sends straight to B (with B's host key pinned), or via this computer when A cannot reach B. See [Transfer from one server to another](docs/HOWTO.md#transfer-from-one-server-to-another)
- optionally without the menu bar icon – as a regular Dock app
- **Tools:** compare folders and files, find files and duplicates, batch rename, change date and attributes,
  checksums (SHA-256, SHA-1, MD5, SHA-512, CRC32), folder sizes and what takes up space – also on servers over SSH
- **Scheduled transfers and backups:** in 10 minutes, at a time, daily, on chosen weekdays or every N hours;
  one current copy, old versions kept aside, or dated snapshots (hard links, keep the last N); retries when the
  server or disk is not there, keeps the computer awake. See [Scheduled transfers](docs/HOWTO.md#scheduled-transfers-and-backups)
- **For network devices:** serial console over a USB cable and TFTP upload/download (firmware, configurations)
- **Erase a whole USB stick or memory card:** every sector overwritten with zeros, then a fresh exFAT/FAT32 partition; only USB sticks and cards are offered, never internal or backup disks (Tools menu; `rscc wipe-device`)
- **Lists in a pane:** search results, duplicates, folder-comparison differences or a text list of paths (menu Pane on macOS, File on Linux and Windows → *Open File List…*) shown as a pane you can copy, move or delete from
- **AI** (own menu in the menu bar): ask Claude, ChatGPT or Gemini about selected files, open an AI agent (Claude Code, Gemini CLI, Codex)
  in the folder, or use your own API key for answers right in the app – incl. "what to do with the selected items" (the AI proposes
  safe steps such as ZIP, PDF, new folder; nothing runs before you review it); speech to text with a locally installed whisper (models are downloaded and managed in Settings → AI → Speech to Text); Claude Desktop and Claude Code can use
  Rsync Commander as a tool over MCP (`rscc mcp`: "back up Documents to the server and verify it", "which transfer
  failed today and why?")
- **In the terminal:** `rscc` (package `rsync-commander-cli` on Linux servers) – copy, move, mirror and verify from
  a script or cron, with the same engine, favorites and passwords as the window, e.g. `rscc copy ~/Photos +backup`;
  `rscc rm` deletes to the Trash, permanently or with overwriting; `rscc ui` opens two panes like mc (queue, archives as folders, compare, batch rename, duplicates).
  See [Terminal and scripts](docs/HOWTO.md#terminal-and-scripts-rscc) and `man rscc`

| | |
|---|---|
| ![Tools menu](docs/screenshots/en/tools.png) | ![Folder comparison](docs/screenshots/en/compare.png) |
| **Tools menu** | **Folder comparison** – choose the direction for each file |
| ![What takes up space](docs/screenshots/en/space.png) | ![Find duplicates](docs/screenshots/en/duplicates.png) |
| **What takes up space** | **Find duplicates** by content |
| ![rscc ui – two panes in the terminal](docs/screenshots/en/terminal-panes.png) | ![rscc commands in the terminal](docs/screenshots/en/terminal-commands.png) |
| **`rscc ui`** – two panes in the terminal, also over ssh | **`rscc`** in scripts and cron – copy and verify with checksums |

![Serial console](docs/screenshots/en/serial.png)

## Requirements

| What | Needed | Note |
|---|---|---|
| macOS | 13 or later, Apple Silicon or Intel | |
| rsync on your Mac | **nothing to install** – the app runs with the `openrsync` built into macOS | limited: progress is only an estimate, and server paths with spaces or special characters are refused |
| rsync 3.1 or newer | **recommended** (`brew install rsync`) | the app offers to install it on first launch, see [Installing rsync](#installing-rsync) |
| Homebrew | only to install the newer rsync | the *Install* button sets it up too if it is missing |
| Archives | **nothing to install** – the `tar` built into macOS reads zip, tar (gz, bz2, xz, zst), 7z, rar, cab, lha, cpio, xar, deb, rpm | `arj`, and the 7z / rar files tar cannot read, need 7-Zip (`brew install sevenzip`) |
| Optional tools | whisper.cpp and ffmpeg (speech to text), LibreOffice (documents to PDF), 7-Zip | used only when installed; **Helper Tools…** lists them with the install command |
| For servers | SSH access to the server and `rsync` installed **on the server** | folder sizes, search and batch rename also use the server's standard `du`, `find`, `mv` and `stat` |
| To build from source | Command Line Tools (`xcode-select --install`) | full Xcode is not required |

Nothing else is needed – the app installs nothing by itself. **Helper Tools…** in the app menu
(and in Settings) shows which of these tools are installed and how to add the missing ones; it
opens by itself on first launch if something recommended is missing.

## Installation

### One command (macOS and Linux)

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

On the Mac it downloads the app from the latest release, verifies its SHA-256 and puts it into
Applications (fetched by curl it carries no quarantine flag, so it opens without being blocked). On
Linux with apt (Ubuntu, Debian, KDE neon, Mint) it adds the signed repository and installs the package
– later versions come with system updates. On Fedora, RHEL (dnf/yum), openSUSE (zypper) and Arch Linux
(pacman) it installs the dependencies with the package manager and the app from the tar.gz into
`~/.local` (run it as a normal user; sudo asks for the password). Downloads are checked against the
release's signed manifest (Ed25519; the public key is inside the script, not in the release). This needs
OpenSSL 3 (on the Mac `brew install openssl@3`) or python3; if neither is found the installer stops
instead of continuing silently – re-run it with `RSC_GET_UNVERIFIED=1` to accept the SHA-256 from the
release alone. Read the script first if you like:
[`scripts/get.sh`](scripts/get.sh).

### Prebuilt app

1. Download `RsyncCommander.zip` from the [latest release](https://github.com/Lacike007/rsync-commander/releases/latest)
   and unzip it. The app runs on Apple Silicon and Intel, macOS 13 or later.
   From version 2.4 on, each release lists the SHA-256 checksum of the zip in its notes
   (and as `RsyncCommander.zip.sha256`); compare it with `shasum -a 256 RsyncCommander.zip`.
2. Move `Rsync Commander.app` to your Applications folder. Some earlier versions were
   installed under a different app name; delete that older copy when upgrading.
   Settings, favorites, logs and saved passwords are taken over on first launch.
3. The app is not signed with an Apple certificate, so macOS blocks it on first launch.
   Allow it in System Settings → Privacy & Security → *Open Anyway*, or run:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/Rsync Commander.app"
   ```
4. Launch it. The Finder context-menu items register themselves (possibly only after
   `killall Finder`).

### From source

You need macOS 13 or later and the Command Line Tools (`xcode-select --install`). Full Xcode
is not required.

```sh
git clone https://github.com/Lacike007/rsync-commander.git
cd rsync-commander
./scripts/build.sh install
```

The script builds the app, installs it to `~/Applications/Rsync Commander.app`, registers the
Finder context-menu items and launches it. macOS asks for permission the first time the app
touches protected folders (Documents, external drives).

## Installing rsync

macOS only ships `openrsync`, which cannot report overall progress (`--info=progress2`). The
app works with it, but the percentage is only an estimate based on file count and there is no
time remaining. rsync 3.1 or newer is recommended.

**One click:** if the app does not find a modern rsync, it offers an *Install* button when the
window opens. The same is in the menu bar icon's menu (*Install a Newer rsync…*). A Terminal
window opens and runs the installation – if Homebrew is missing too, it is installed first
(it asks for your Mac password).

**Manually:**

1. Install [Homebrew](https://brew.sh) if you don't have it:
   ```sh
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```
2. Install rsync:
   ```sh
   brew install rsync
   ```
3. Go back to the app – it finds the new rsync by itself (it looks in `/opt/homebrew/bin` and
   `/usr/local/bin`).

To use an rsync in a custom location:

```sh
defaults write local.rsynccommander rsyncPath /path/to/rsync
```

## Usage

The window opens as soon as you launch the app; after closing it, reopen it from the menu bar icon. Or from Finder: select files or folders → right-click
→ **Services** → *Rsync: Copy to… / Move to… / Mirror to… / Verify against…*. The folder with
the selected items opens in the left pane.

The **active pane** (the one you clicked last; its path is bold) is the source, the **other pane** is the destination. The
arrow on the buttons shows the direction.

| Action | What it does |
| --- | --- |
| Copy | copies the selected items to the other pane; deletes nothing in the destination |
| Move | copies, then deletes from the source (with verification on, only after it succeeds) |
| Mirror | makes the destination an exact copy of the source – **deletes** extra files there |
| Verify | copies nothing; compares checksums and lists the differences |
| New Folder | creates a folder in the active pane (`a/b/c` creates nested folders) |
| Rename | renames the selected item in the active pane |
| Delete | moves the selected items to the Trash or deletes them permanently, folders included |

Without a selection, Mirror and Verify work on whole folders: the contents of the active pane
against the contents of the other one. With a selection, only on the selected items.

| Key | |
| --- | --- |
| `Tab` | switch pane |
| `Enter`, double-click, `⌘O` | open folder; open a file in its default app |
| `Space` or `⌘Y` | Quick Look preview, as in Finder |
| `⌫`, or `Enter` on the `..` row | one level up |
| `⌘[` / `⌘]` | previous / next folder (history) |
| `⌘C`, `⌘V`, `⌥⌘V` | copy to the clipboard, paste, move here |
| `⌘F` | filter names in the pane (`Esc` clears the filter) |
| `⌥⌘I` | calculate folder sizes |
| `⇧⌘.` | show or hide hidden files (also the *Hidden files* checkbox) |
| `⌘T`, `⌘W`, `⌃Tab` | new tab, close tab, next tab |
| `⌘D` | compare the folders in the panes |
| `⇧⌘F` | find files |
| `⇧⌘R` | batch rename the selection |
| `⌥⌘T` | Terminal (SSH on a server) in the open folder |
| `⌘S` | save the transfer as a job |
| `F5` / `F6` | copy / move |
| `F4` | edit the file in an editor (also directly on a server) |
| `F2` or `⇧F6` | rename |
| `F7` or `⇧⌘N` | new folder |
| `F8` or `⌘⌫` | delete |
| `⌘R` | refresh |
| typing | jump to a name |

A pane refreshes by itself when another app saves, renames or deletes something in the folder it
shows (for example a finished download); the selection and the scroll position stay. This works
for local folders; panes showing a server or an archive are refreshed with `⌘R`.

**Favorites:** right-click a folder → *Add to Favorites* or *Remove from Favorites*; if the
folder is already there, the menu says so. Right-clicking empty space applies to the folder
currently open in the pane. The folder button to the left of the path opens the list of
favorites, mounted volumes and recent destinations; you can also restore the default list
there and, under *Edit Favorites…*, change an item's name, path and, for a server, its
address, user, port and key file. The context menu also has Rename, Delete and New Folder.

**Language:** the interface is available in English, Slovak, Czech, French, Spanish and Polish. It follows the system
language by default; switch it in the menu bar icon's menu or in the app menu →
*Jazyk / Language*.

Below the panes are the rsync options: verify after transfer, dry run, speed limit, archive
mode, compression, exclude patterns, custom arguments, and a preview of the command.

During a transfer the menu bar icon shows the percentage and speed. Its menu lets you pause
or cancel each job, change its speed limit, or open a Terminal window with the progress.

### Good to know

- **Changing the speed limit during a transfer** interrupts it and resumes right away with the
  new limit (rsync cannot do it otherwise). Thanks to `--partial` it continues the file in
  progress.
- **The Terminal window is only a log preview.** Closing it does not stop the transfer.
- **Verification** reports what is missing or different in the destination. Files that are
  extra in the destination are only shown when mirroring.
- **Servers:** the network button above a pane connects to a server over SSH (or mounts an
  SMB/AFP/NFS share). You can browse the server, upload to it, download from it and keep it
  in Favorites. It must have rsync installed and allow SSH access – hosting with only
  SFTP/FTP and no shell does not work. Steps are in the
  [guide](docs/HOWTO.md#connect-to-a-server-ssh--sftp).
- **Archives** open like folders (Enter or double-click on a zip, tar.gz, 7z, rar …). They are
  read-only: browse, open files, and copy items out with F5, drag and drop or ⌘C/⌘V. See the
  [guide](docs/HOWTO.md#open-an-archive-like-a-folder).
- **Find Files** (`⇧⌘F`) searches by name and, optionally, for text inside files.
- **Languages**: Slovak, English, French, Spanish, Czech and Polish (the last four translated by AI).
- **AI** (`⌥⌘J`): selected files to Claude, ChatGPT or Gemini with a ready-made or your own question (no key,
  the app sends nothing by itself) and an AI agent (Claude Code, Gemini CLI, Codex) in Terminal in the folder; Settings → AI → Basics.
  With your own API key (Claude, OpenAI, Gemini) or your own server (Ollama, LM Studio) the AI answers right in the
  app and suggests file names by content in Batch Rename; off by default, Settings → AI → AI with Key.
- **TFTP** (Tools): send firmware or a configuration to a switch, router etc., or get a file from it.
- **Serial console** (Tools): finds the USB console cable and the line speed by itself and opens the console of a switch or router in your terminal (PuTTY on Windows).
- **Date and Attributes** (`⌥⌘A`): date modified (also from a photo's EXIF), read-only, hidden, executable – in bulk.
- **What Takes Up Space** (`⌥⌘U`): the largest items of a folder, also on a server; go deeper, show in the pane, move to the Trash.
- **Find Duplicates** (`⌥⇧⌘F`): files with identical content (SHA-256), mark the copies and move them to the Trash.
- **Compare Files** (`⌥⌘D`): two text files line by line in colour, binary files byte by byte.
- **Checksums** (`⌥⌘K`): SHA-256, SHA-1, MD5, SHA-512, CRC32, comparison with a checksum on the clipboard,
  verification from `SHA256SUMS`, on servers too; look a file up on VirusTotal by its checksum (the file is not uploaded).
- **Move** also deletes `.DS_Store` files in the source (when excluding them is on), so no
  seemingly empty folders are left behind.
- If the items don't show up in Finder's menu: System Settings → Keyboard → Keyboard
  Shortcuts → Services → Files and Folders, or run `killall Finder`.
- Logs are in `~/Library/Logs/RsyncCommander/`.

## Security

- **Terminal version (`rscc`, `rscc ui`):** file names, paths and messages from a server, an archive or the engine
  are shown as plain text – control characters and characters that reverse the text direction (which could make
  `invoice\u202Efdp.exe` look like `invoiceexe.pdf`) are written as `\xNN` / `\uNNNN`, never passed to the terminal,
  and never interpreted as Rich/Textual markup. In the panes the ssh password is asked in a dialog: `rscc --askpass`
  connects to the panes over 127.0.0.1 with a random one-time token that only the processes started by the panes
  know; nothing goes to disk or to the terminal. Run as root, `rscc` does not read or write compiled Python files.
- **Overwrite and Delete:** the delete dialog can overwrite a file with random data before deleting it, so
  ordinary recovery tools cannot restore it. It works on USB sticks, memory cards and HDDs (reading the chips
  in a lab cannot be fully excluded on flash). It guarantees nothing on SSDs, copy-on-write file systems
  (APFS, btrfs, ZFS), snapshots, network disks and cloud-synced folders, and the app says so before it
  starts. For such disks use disk encryption (FileVault, LUKS, BitLocker) from the start instead. Symlinks are
  never followed and files on servers are never touched. It can be turned off in Settings; `rscc rm --overwrite` does the same in the terminal.
- **Erasing a whole USB stick or card:** only external USB sticks and memory cards up to 2 TB are offered – never an
  internal, system or backup disk, a partition, live media or a spinning disk. Right before writing the app checks
  the device again (serial number, size, model, partitions); you confirm with a small sum after seeing the whole
  device line, and the command line (`--yes`) must name exactly which device is erased.
- **Server to server:** when server A cannot log in to B, the app creates a key on A and adds its public part to
  B's `authorized_keys` with the `restrict` option (no terminal, no forwarding). It does not limit what can be run on
  B, so use it only when you trust A as much as B – otherwise transfer via this computer. B's host key is never
  accepted blindly (A gets the key your computer already knows) and *Remove access between servers…* removes the key.
- **Speech to text:** audio never leaves the computer. Model downloads come only from the official whisper.cpp
  source and are verified by size and SHA-256 before use; only models in the app's own folder can be deleted.
- **Saved passwords on servers:** `rscc` uses the system wallet only at a computer with a desktop. Over ssh and on a
  server without a desktop a password is never read from or saved to a wallet – it is asked each time and forgotten.
  In **Settings** each user can turn saved passwords off for themselves; **for the whole computer** they can be
  forbidden or allowed again only with the administrator password (macOS asks in its own window, Linux through
  polkit, Windows through UAC; on a server `sudo rscc policy saved-passwords off`). This writes
  `/etc/rsync-commander/policy.conf` (Windows `C:\ProgramData\Rsync Commander\policy.conf`, readable by everyone,
  writable only by administrators) and applies to `rscc`, the app window and its engine. When turning it off the
  app offers to delete the passwords already saved – only from your own wallet; other users of the computer have
  their own wallets and delete theirs themselves (while forbidden they are not used). API keys for AI are not
  affected. Use ssh keys on servers.
- **Scheduled backups:** the snapshot cleanup deletes only folders named like the ones the app creates
  (`2026-12-12_1500`) and only those it has recorded itself; the versions folder (`_verzie`) and the snapshot link
  accept only safe relative names, checked again by the engine. Duplicates are deleted only after each file is
  checked again (same file, unchanged content, a copy remains). Renaming several items never overwrites another
  file, also when only the letter case changes.
- **Use rsync 3.1 or newer** (`brew install rsync`). The rsync built into macOS passes the
  path on the server to a shell, so a file name with special characters could be executed
  as a command on the server. With a newer rsync the app therefore sends names protected
  (`-s`), and with the built-in rsync it refuses to work with server paths that contain
  spaces or special characters.
- **Passwords** for servers are stored only in the macOS Keychain, and only if you tick the
  box. A saved password is used only for the exact prompt ssh builds for that server; for
  any other question from the server the app always asks you. Key passphrases are never
  stored by the app.
- **A saved password is handed out only to an ssh the app started itself.** For every
  connection the running app creates a one-time key that is valid for two minutes and
  yields the password once. Running the app's binary with `--askpass` from elsewhere gets
  nothing from the Keychain. (No app can fully protect against another program that already
  runs under your account: such a program can, for example, give the app its own ssh through
  `-e` in Extra options or a `ProxyCommand` in `~/.ssh/config`, and that ssh is then the
  app's own. If that worries you, turn on the Touch ID confirmation below or use a key.)
- **Only an ssh that the app itself started may ask for the password**: the app checks that
  the asking process is its own descendant, so a key copied from another process is useless.
  In Settings you can also require **Touch ID or your Mac password** before every use of a
  saved password. The safest way to log in is still an SSH key instead of a password.
- **The server's host key** is verified as with plain ssh; for an unknown server the app asks.
- **AI API keys** (Settings → AI → AI with Key) are stored in the Keychain (Linux: system keyring via
  `secret-tool`, Windows: Credential Manager), never in the settings file. Files go to an AI service
  only after you click Send, and the window shows which files go where first. A custom AI server must
  be `https://`; plain `http://` is accepted only for this computer and private network addresses, so
  neither the key nor the files travel unencrypted over the internet. Names suggested by the AI are only
  shown in the Batch Rename table and pass its usual checks (no slash, no clash with existing names).
- **A server name must be an ordinary name**: letters, digits, dots, hyphens, optionally
  `user@`. An address starting with a hyphen is refused everywhere (path field, Connect
  window, favorites, FileZilla import, saved jobs), because ssh would read it as an option.
- **A key file path may not contain quotes, apostrophes or backslashes.** Such a path is
  never stored or used, wherever it came from (the form, a favorites import, FileZilla),
  because inside the ssh command it could turn into another ssh option.
- **Shared SSH connections** the app opened are closed when it quits. Temporary scripts and
  lists in your private temporary folder are removed after use.
- **The app is built with the hardened runtime**, so another program cannot load its own
  library into it to read its Keychain items.
- **Paths from the clipboard and from drag and drop** are accepted only if they are proper
  file paths or `user@server:path` addresses, and they are handed to rsync after a `--`
  separator. Another application therefore cannot slip in a "path" through the clipboard
  that rsync would read as an option.
- **Folder sizes, search and batch rename on a server** run the commands `du`, `find` and
  `mv` on the server over SSH under your account. Batch rename changes names as soon as you
  confirm and cannot be undone.
- **Editing a file on a server (F4)** overwrites the file right after you save in the
  editor, without asking.
- **Archives are only read.** Listing and extracting run the system `tar` (or 7-Zip if
  installed); nothing is written into an archive. Items you open or copy out are extracted
  to your private temporary folder first and removed when the app quits. Entries whose path
  contains `..` are not shown and cannot be extracted. Files extracted from a downloaded
  archive keep its quarantine mark, so macOS warns before opening them just as it would
  after unpacking in Finder; if the mark cannot be set, the extraction fails. Copies made
  with F5 keep the mark too when a newer rsync is installed (the rsync built into macOS
  cannot carry it). A symbolic link inside an archive is never opened, only copied as a link.
- **The favorites export file** is encrypted with the password you choose (AES-256-GCM,
  key derived with scrypt, N = 2^17, r = 8, p = 1, which needs 128 MB of memory for every guess;
  files from older versions, made with PBKDF2-HMAC-SHA256, can still be imported, but older
  versions cannot read new files); without it nothing inside can be read, and a changed file is
  rejected. Server passwords are included only if you tick the box. Its strength is the strength
  of the password: a 6-digit code stops a casual reader, not someone who tries all codes, so the
  app warns when the password looks weak (you can still use it). On import every item is checked like any outside input
  (server names, paths, ports, key paths) and nothing you already have is overwritten.
- **Searching file contents on a server** runs `grep` there over SSH under your account.
- **Create PDF from documents** runs LibreOffice with settings that block the document from
  reaching the network: no pictures or linked files from the web or a network share, no link
  updates, no macros. Such a request would tell the author that and from where you opened the
  document. The PDF uses the copies saved inside the document. With Microsoft Office on Windows,
  macros and link updates are off, but Word may still load a template the document points to on
  a network share; convert documents from unknown senders with LibreOffice there.
- **Downloading from a server without rsync** (over SSH and `tar`) unpacks into a hidden folder
  inside the destination first and moves only the items you asked for into place. A server
  cannot slip in other files (for example `.zshrc` when you download into your home folder),
  and it cannot change the permissions of the destination folder.
- **Batch rename on a server** never overwrites an existing item, not even a hidden one that is
  not shown in the list; it stops at the first name that is already taken.
- **A file name with a line break on a server** is shown with `\#012` in place of the break; it
  can never turn into a second, made-up entry in the list.
- **The only connection to anything but your servers is the update check.** At launch, at
  most once a day, the app asks the public GitHub API for the number of the latest release
  (`api.github.com`, no account, no identifiers; GitHub sees your IP address as with any
  page visit). On macOS and Linux it downloads and installs nothing – it only offers to open the
  release page (Windows can install the update on request, see [Windows](#windows)).
  Turn it off in Settings ("Check once a day whether a new version is out"); **Check for
  Updates…** in the menu then still works on request.
- **Compress to ZIP / 7z / tar.gz** does not store your account or group name in the archive,
  nor macOS extended attributes (such as the address a file was downloaded from). The archive
  is written into a hidden folder first and then gets a free name without overwriting
  anything, so a link planted under that name in a shared folder cannot redirect it.
- **The app is not signed** with an Apple certificate. If you would rather not run a
  downloaded binary, build it from source.

Please report security problems through
[Issues](https://github.com/Lacike007/rsync-commander/issues/new/choose).

## Development

```sh
./scripts/build.sh            # builds build/Rsync Commander.app
./scripts/build.sh install    # + installs, registers the services and launches
./scripts/build.sh package    # universal app (arm64 + x86_64) zipped to build/RsyncCommander.zip
swift scripts/make_icon.swift # regenerates Resources/AppIcon.icns
./scripts/test.sh             # headless tests: self-tests and real local transfers with each rsync found
```

The same tests run on GitHub Actions for every push and pull request (`.github/workflows/test.yml`).

The core can be exercised without the UI:

```sh
.build/release/RsyncCommander --headless copy /destination /source --bw 10
.build/release/RsyncCommander -forceSystemRsync YES --headless verify /destination /source
.build/release/RsyncCommander -language en --headless copy /destination /source
```

| File | Contents |
| --- | --- |
| `RsyncCommand.swift` | finding rsync and building its arguments |
| `RsyncJob.swift` | running a job in phases (transfer, verify, remove source), reading progress |
| `CommanderWindow.swift`, `FilePane.swift` | the two-pane window |
| `OptionsView.swift` | options below the panes (SwiftUI) |
| `AppDelegate.swift` | menu bar icon, Dock, Finder services, notifications |
| `Remote.swift` | SSH: shared connection, key files, listing folders on a server |
| `Keychain.swift`, `FileZillaImport.swift` | Keychain passwords and the password dialog, FileZilla import |
| `LogPane.swift`, `TransfersWindow.swift`, `SettingsWindow.swift` | rsync output in the window, transfers window, settings |
| `RsyncInstaller.swift` | the rsync installation helper |
| `Localization.swift`, `Translations.swift` | language switching and the English translations |

Source strings are Slovak; `L("…")` looks up the English text in `Translations.swift`, which is
generated. After adding or changing UI text, run `python3 scripts/l10n/wrap.py`: it wraps new
Slovak strings in `L()` and lists the ones still missing English; add those to
`scripts/l10n/en.py` and run it again.

The code deliberately avoids SwiftUI macros (`@State` etc.), which are unavailable without
full Xcode.

## Linux (KDE and other desktops)

On Linux Rsync Commander is a **Qt window** (`linux/rsync_commander.py`, PySide6) over the same
engine as on macOS: the Swift sources build there without a window and do the listing,
archives, transfers and the overwrite check; the window drives them. Tested on KDE neon
24.04 (Plasma).

### Install from the apt repository (Ubuntu, Debian, KDE neon, Mint)

The easiest way is to add the Rsync Commander repository
[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander) – four commands in a terminal:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update
sudo apt install rsync-commander
```

The first two commands download the public key the packages are signed with and add the source to
`/etc/apt/sources.list.d`. Rsync Commander then appears in the application menu and in Discover, and new
versions arrive with the regular system updates (Discover, `sudo apt upgrade`). When the app finds a new
version (Help → Check for Updates), **Update Now** installs it through apt right from the window (the system
asks for the password; only Rsync Commander is updated) and restarts the app. With the tar.gz install the
app only opens the release page.
The recommended tools come along (archives, passwords in the wallet, network shares, HEIC photos –
`libheif-examples`, combining PDFs – `poppler-utils`). If one is missing, the app offers to install
it the first time it is needed (the system asks for the password), and Help → Helper Tools… has an
**Install Missing** button.
Key fingerprint: `7F31 5B66 7CEB C34F 2885  D116 7FFC 8235 A573 62CD`.

**Without a terminal:** download `rsync-commander-cli_<version>_amd64.deb` and `rsync-commander_<version>_all.deb`
from the [releases page](https://github.com/Lacike007/rsync-commander/releases/latest) and open them in this order
(Discover, or both at once: `sudo apt install ./rsync-commander*.deb`). The first one is the engine with the
terminal command `rscc`, the second the window. The packages add the same repository by themselves
(as Chrome does), so later updates come through Discover.

**Uninstall:** `sudo apt remove rsync-commander rsync-commander-cli`; remove the repository with
`sudo rm /etc/apt/sources.list.d/rsync-commander.sources /usr/share/keyrings/rsync-commander.gpg`.

It needs glibc 2.38 or newer (Ubuntu 24.04+, Debian 13+, Mint 22+) and an x86_64 CPU.
For other distributions (Fedora, Arch…) the releases page has `rsync-commander-<version>-linux-x86_64.tar.gz`:
unpack it and run `./install.sh` (no sudo; `./install.sh --venv` if the distribution has no PySide6).

### Building from source

```sh
git clone https://github.com/Lacike007/rsync-commander.git && cd rsync-commander
./scripts/linux/install-deps.sh --all     # apt packages for running, the window and building (asks first)
./scripts/linux/install-swift.sh          # Swift into your home folder, no sudo
./scripts/linux/build.sh                  # builds build/linux/rsynccommander
./scripts/linux/install.sh                # ~/.local/bin/rsync-commander + an entry in the application menu
./scripts/test.sh                         # the tests, including a click-through of the window
```

`./scripts/linux/install-deps.sh --check` only lists what is missing,
`./scripts/linux/build.sh --docker` builds without Swift on the host, and
`./scripts/linux/install.sh --uninstall` removes it again. Every test run on GitHub Actions
also uploads the built engine as the `rsynccommander-linux` artifact.

The window is laid out like the macOS one:

- two panes with tabs, history, favorites, servers, disks and a filter; quick look with Space
- copy, move, mirror, verify and folder compare, the overwrite question, transfer options with a
  preview of the rsync command
- transfers in parallel or queued, the Transfers window with a per-job speed limit, saved jobs
- archives as folders, dragging between panes and to Dolphin, the clipboard, the trash with emptying
- editing files on a server, file search, batch rename, folder sizes
- quick actions: compress to ZIP, 7z or tar.gz, convert images with quality and size, PDF, rotate, recognize text (OCR, on this computer), transfers over SSH to a server without rsync
- the connect dialog (SSH with port and key; SMB, AFP and NFS through `gio`), import from FileZilla
- server to server transfer, lists in a pane, the AI menu and speech to text (whisper.cpp)
- favorites with colors and icons, export and import of `.rscfav` (the same file as on macOS)
- server passwords in the system wallet (KWallet, GNOME Keyring through `secret-tool`)
- settings: language, light and dark appearance, pane themes, editor, update check
- a tray icon with transfer progress; on first launch the app asks whether it keeps running after the window is closed (the tray icon is often hidden or missing)

Erasing a whole stick needs `udisks2`, `exfatprogs` and `dosfstools` (the deb recommends them; the app offers to install them when missing), speech to text needs `whisper.cpp` and `ffmpeg` (optional, not bundled).

Compared with macOS, only confirming a stored password with a fingerprint is missing. The update
check works as on macOS: at most once a day, one anonymous request to GitHub; it can be turned off
in Settings. Settings are in `~/.config/rsync-commander`, logs in `~/.local/state/rsynccommander/logs`.

**For the maintainer:** `./scripts/linux/package.sh` builds the `.deb` and `.tar.gz` into `dist/`
(GitHub Actions also uploads them as the `rsync-commander-linux-packages` artifact), and
`./scripts/linux/apt-repo.sh --publish` builds and publishes the apt repository (the signing key is in
`~/.config/rsync-commander-release/gnupg`).

## Windows

On Windows Rsync Commander is the same Qt window as on Linux, over the same engine. rsync, ssh
and bsdtar are bundled (from [MSYS2](https://www.msys2.org); their licenses are installed in
`engine\tools\share\licenses`), so nothing else has to be installed. Windows 10 or 11, 64-bit.

**Install:** download `rsync-commander-<version>-windows-x64-setup.exe` from the
[releases page](https://github.com/Lacike007/rsync-commander/releases/latest) and run it. It installs
for the current user, without administrator rights, and adds Rsync Commander to the Start menu.
Uninstall it in Settings → Apps.

The installer is not code-signed, so Windows SmartScreen shows *"Windows protected your PC"*
the first time: click **More info → Run anyway**. You can compare the file with the SHA-256
checksum in the release notes first (`certutil -hashfile <file> SHA256`).

Good to know on Windows:

- Server passwords are kept in Windows Credential Manager.
- Every command on a server opens its own SSH connection (the bundled ssh cannot share one).
  With a password that is not stored, it is asked for each time – storing it or using a key avoids that.
- Cancelling a transfer may leave a temporary file (`.name.XXXXXX`) in the destination folder.
- HEIC photos are read by Windows itself, with **HEIF Image Extensions** (free) and **HEVC Video
  Extensions** (may be paid) from the Microsoft Store; the installer offers them on its last page when
  they are missing. Converting HEIC to JPEG, PNG or PDF works; Windows cannot save HEIC, so rotating
  a HEIC photo or saving as HEIC is not available there.
- Erasing a whole USB stick or card asks for administrator rights (UAC) once, before writing starts.
- Speech to text and `ffmpeg` are optional and not bundled; **Help → Helper Tools…** shows how to add them.
- Updates: **Help → Check for Updates… → Update Now** downloads the new installer, checks its signature, installs it and
  restarts the app (from version 2.7.2 on; earlier versions are updated by running the new installer by hand).

## License and contributing

[MIT](LICENSE) – use, modify and redistribute the code freely; just keep the license text.
Forks and pull requests are welcome.

The favorite icons in `Resources/Emoji` are [Fluent Emoji](https://github.com/microsoft/fluentui-emoji)
by Microsoft, used under the MIT license (text in `Resources/Emoji/LICENSE`);
`scripts/fetch_emoji.py` downloads them again.

The Linux engine (deb and tar.gz) is built with the Swift standard library, Foundation and ICU linked
in; their licenses (Apache-2.0 with Runtime Library Exception, Unicode License v3) are installed next to
the app (`/usr/share/doc/rsync-commander`, or `licenses` in the tar.gz).

The Windows installer also contains separate programs and libraries under their own licenses:
Python (PSF), Qt, PySide6 and Shiboken6 (LGPL-3.0), cryptography with OpenSSL (Apache-2.0), pypdf (BSD),
the PyInstaller bootloader (GPL-2.0 with the bootloader exception), the Swift runtime and Foundation
(Apache-2.0) with ICU (Unicode License v3), libxml2 (MIT), libcurl (curl license) and zlib, the
Microsoft Visual C++ runtime, and from [MSYS2](https://www.msys2.org) rsync, OpenSSH (ssh, ssh-keygen),
bsdtar, bash (`sh.exe`), coreutils (`rm.exe`) and the msys2-runtime with their libraries (rsync, bash,
coreutils and msys2-runtime are GPL-3.0; libiconv, libintl, libidn2 and gcc-libs are (L)GPL). The
installed folder lists each of them with its version, license text and the address of its source code
(`THIRD-PARTY-NOTICES.txt`, `licenses`, `engine\tools\VERSIONS.txt`). The exact MSYS2 source archives
of the bundled packages are published for each version in
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases), linked from every
release (and published at [repo.msys2.org](https://repo.msys2.org/msys/sources/)); for at
least three years after a version was last distributed, the complete corresponding source code of these
GPL/LGPL components is also available on request through an issue, for no more than the cost of
providing it. It contains no HEVC codec: HEIC photos are read by Windows' own extensions. Every build takes the latest rsync and
OpenSSH from MSYS2, and a weekly check on GitHub looks up new CVEs for the versions in the latest
release and opens an issue when one applies; a fix reaches Windows users with the next release
through the one-click update.

Tools the app only starts when they are installed (Homebrew rsync, 7-Zip, LibreOffice, heif-convert,
pdfunite, tesseract, diff tools such as VS Code, Meld, KDiff3 or WinMerge, the AI agents Claude Code, Gemini CLI and
Codex) are not part of the app and keep their own licenses; **Help → Helper Tools** lists each with its
purpose. The AI features without a key only open the web pages of Claude, ChatGPT and Gemini, and the checksum
window only the VirusTotal page – the app sends nothing to them by itself. The Anthropic, OpenAI and Google
APIs are called only after you enter your own key in Settings → AI → AI with Key, and only when you click Send;
the service's terms apply.
Claude, Anthropic, ChatGPT, OpenAI, Gemini, Google, Ollama, LM Studio, VirusTotal, Total Commander, Norton Commander, FileZilla, PuTTY, macOS, Finder, Windows and other names are trademarks of their owners and are mentioned only to describe what the app works with or resembles; Rsync Commander is
not affiliated with them.

Have an idea or found a problem?

- [Suggestion or bug](https://github.com/Lacike007/rsync-commander/issues/new/choose) – via Issues
- [Question or comment](https://github.com/Lacike007/rsync-commander/discussions) – via Discussions
