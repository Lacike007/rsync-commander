# Features and usage

English · **[Slovensky](FEATURES.sk.md)** · [back to README](../README.md)

- copy, move, mirror (`--delete`) and checksum verification
- asks before overwriting: lists the files that already exist in the destination and differ, with sizes on both sides
- a speed limit you can change while a transfer is running
- pause, cancel, and resume of interrupted transfers
- time left calculated by the app itself (pessimistic at first when part of the destination already exists); default start folders for the left and right pane, and a pane whose disk disappears (a pulled stick) goes to its default folder with a notice
- progress in the window (status line and a collapsible rsync output pane), in a Transfers window, in the menu bar, on the Dock icon and optionally in Terminal
- create, rename and delete folders right in the panes; editable favorites
- **Overwrite and Delete** (`F8`): files are overwritten before they are removed – reliable on USB sticks, memory cards and hard disks; on SSDs, copy-on-write file systems, network disks and cloud folders the app says honestly that it guarantees nothing. See [Overwrite and Delete](HOWTO.md#overwrite-and-delete)
- folder comparison with a preview: for each file you choose whether and in which direction it is transferred
- saved jobs (e.g. a regular backup in one click), an optional transfer queue. A transfer that would write to the same place as a running one waits in the queue, even with *Start Now*, so the two cannot overwrite each other’s files; different items going into one folder still run together
- clipboard like in Finder (`⌘C`, `⌘V`, `⌥⌘V`), drag and drop between panes and from/to Finder
- tabs in panes, back/forward history, quick filter, folder sizes, file search, batch rename, Terminal or SSH in the open folder
- interface in English, Slovak, Czech, French, Spanish and Polish, switchable at runtime
- light and dark appearance, or follow the system; a Norton / Volkov Commander theme (blue panels, yellow headers, double frame) and custom colors
- open files in their default apps, preview with Space (Quick Look), information about a file or folder with `⌘I`, edit in an editor with F4 – including files on a server
- servers over SSH: browse right in a pane, upload and download, key files, passwords in the macOS Keychain, import of FileZilla sites; SMB/AFP/NFS network shares
- **Free space on a server:** a pane showing a server over SSH shows "free …" in the footer like a local folder (`df -Pk` over the same ssh connection, in the background, cached for 30 s, refreshed after a transfer; nothing is shown when the server has no `df` or does not answer within 5 s – also in `rscc ui`). Before uploading more than `df` reports as free, you get a warning with *Continue anyway* – the figure is approximate (quotas, overwritten files), so it never refuses. On Windows every command has its own connection, so a server that only accepts a password (no key) shows no free space there. Free space is also shown for USB sticks, network volumes (also GVFS on Linux) and, for an open archive, the disk holding it; a list pane shows none
- **Does the server answer?** *Connect to Server* shows a coloured dot next to the server (answers / does not answer / checking…) – a plain TCP connection to its SSH port (2 s, no login, nothing sent), run in the background when the dialog opens, when you change the server or port, and with *Check again*. The address and port are the ones ssh would use (`ssh -G`, so aliases from `~/.ssh/config` work); servers behind ProxyJump/ProxyCommand are not probed
- **server to server:** server A in one pane, server B in the other, `F5` – rsync runs on A and sends straight to B (with B's host key pinned), or via this computer when A cannot reach B. See [Transfer from one server to another](HOWTO.md#transfer-from-one-server-to-another)
- **Cloud storage** (rclone, optional external tool): S3 and compatible services, OneDrive, Dropbox, Google Drive and Proton Drive (experimental) open in a pane as `cloud://name/folder` (Linux and Windows: File → Cloud Storage…, Mac: Panel → Cloud Storage…; also the **Cloud** tab of *Connect to Server* and the folder button menu). Google Drive through rclone may not work, Google and rclone decide about the sign-in ([three ways](HOWTO.md#google-drive-three-ways)). You sign in yourself in the browser; the app keeps its own encrypted rclone configuration, its password in the system keychain. `F5` copies both ways with progress in Transfers and an honest result line: *verified by checksum* only when checksums really were compared, otherwise *only the size was verified*. Move, mirror, scheduled jobs, editing, preview and AI do not work on the cloud and say so. `rscc cloud` in the terminal. See [Cloud storage](HOWTO.md#cloud-storage-rclone)
- optionally without the menu bar icon – as a regular Dock app
- **Tools:** compare folders and files, find files and duplicates, batch rename, change date and attributes,
  checksums (SHA-256, SHA-1, MD5, SHA-512, CRC32), folder sizes and what takes up space – also on servers over SSH
- **Scheduled transfers and backups:** in 10 minutes, at a time, daily, on chosen weekdays or every N hours;
  one current copy, old versions kept aside, or dated snapshots (hard links, keep the last N); retries when the
  server or disk is not there, keeps the computer awake (also during any running transfer or erase). See [Scheduled transfers](HOWTO.md#scheduled-transfers-and-backups)
- **Backups to a disk:** chosen folders are backed up when an external disk, USB stick or SD card is connected –
  automatically, after a question or by hand; ordinary files, older versions in `_verzie` (all or the last N), deleted
  files stay in the backup; not encrypted. See [Backups to a disk](HOWTO.md#backups-to-a-disk)
- **Send to a TV or projector** (no cable): videos, music, photos, PDF and presentations (PPTX/ODP through LibreOffice when installed; on the Mac save a Keynote file as PDF) go to DLNA/UPnP TVs and projectors and to Chromecast (also TVs and soundbars with Chromecast built in) on the same network; devices are found automatically. Panel menu (macOS) or Tools menu and context menu (Linux, Windows) → *Send to a TV or projector…*; in `rscc ui` the F9 menu; in the terminal `rscc cast [--to NAME|IP] [--transcode] FILE...` and `rscc cast --list`. Playback is controlled from the computer: pause/play, ±10 s, ±1 min, jump to a time, previous/next, volume, mute, stop (keys Space, ←/→, ↓/↑, +/-, m, n/p, Esc). Presentations go as slides. What the device cannot play is converted by ffmpeg (*Convert for TV* checkbox; one automatic retry after a DLNA error). The files are served only to that device, from a one-time random address, only the chosen ones; the small web server stops with Stop, nothing listens before you press Send. The system firewall may ask to allow incoming connections. For projectors that only do Miracast there is *Mirror the screen…* (Windows Cast pane = Win+K; AirPlay on the Mac; GNOME Network Displays on Linux). On the Mac casting needs Python 3, like the MCP feature. See [Present on a TV or projector](HOWTO.md#present-on-a-tv-or-projector-without-a-cable)
- **Audio tracks and subtitles in a video** (MKV, MKA, MKS, WebM): select one file (or several – see below) → right-click → **Quick Actions → Audio Tracks and Subtitles…** (Mac), or the same entry in the quick actions of the Linux and Windows window. The dialog lists every track (type, language, codec, name, default and forced flags); untick the dubs and subtitles you do not want and choose which audio and subtitle track is the default. *Save Edited File* writes a new "name (upravené).mkv" next to the original (never overwritten; a taken name gets "(upravené 2)"), *Save Subtitles Separately* extracts the ticked subtitles to "name.cs.srt" (".ass", ".sup" … by codec) next to the video. The work runs as a row in **Transfers** on every system (progress bar and Stop; the main window stays usable; quitting the app or ejecting the disk waits for it) and can be cancelled (the unfinished file is deleted). **Several videos at once:** select several MKV files and choose *Audio Tracks and Subtitles (n)…* – one dialog lists the languages found in all of them (with the number of videos), you tick the languages to keep for audio and for subtitles, pick the default audio language, decide whether to keep the video and whether to also save the subtitles separately; the videos are then processed one after another in a single Transfers row ("Video 2/5"), a video that would be left with no audio track is skipped and reported, Stop ends the current video and the rest (finished videos stay). Needs the free MKVToolNix (GPL; macOS `brew install mkvtoolnix`, Linux `sudo apt install mkvtoolnix`, Windows `winget install MoritzBunkus.MKVToolNix`), which the app only calls and does not bundle; without it the menu entry explains and offers the install. In the terminal: `rscc mkv info|keep|subs FILE...` (choose the audio and subtitle languages to keep, or save the subtitles; a new file next to the video), in `rscc ui` F9 → *Audio tracks and subtitles…*
- **PDF tools** (quick actions → **PDF**, for selected PDFs): split into one file per page, extract pages (`1-3,7`), rotate (90/180/270 °, all or chosen pages), reduce the size (small / medium / print quality; needs Ghostscript if installed), lock with an open password (asked twice) and unlock (you enter the current password). Results are new files next to the original (`contract (pages 1-3).pdf`, `contract – pages/contract 01.pdf`), nothing is overwritten; passwords never appear on a command line. In the terminal: `rscc pdf split|pages|rotate|compress|lock|unlock|info FILE...` (the password only at the prompt or with `--password-stdin`, never as an argument), in `rscc ui` F9 → *PDF…*. See [PDF tools](HOWTO.md#pdf-tools)
- **For network devices:** serial console over a USB cable and TFTP upload/download (firmware, configurations)
- **Erase a whole USB stick, memory card or external USB disk:** you choose the method. *Format only (quick)* creates a fresh empty exFAT/FAT32 file system; the old data can still be recovered with recovery tools. *Overwrite the whole device and format (slow, the default)* writes zeros over every sector first; this makes recovery as hard as possible, but on flash memory a complete erase cannot be guaranteed. External USB and SD devices are offered (USB sticks, cards, external hard disks and SSDs), never internal, system or backup disks; on all three systems up to 2 TiB (Tools menu; `rscc wipe-device`)
- **Rename a USB stick, memory card or external USB disk:** just the volume name, nothing else is touched – no formatting, your files stay as they are. Pick the volume, type the new name (the dialog checks it against the rules of the file system: FAT upper-cases it, at most 11 characters), done. Works on a mounted volume (on Linux FAT, exFAT, NTFS and XFS are unmounted for a moment and mounted again); the pane showing it follows the new name. Read-only (write-protected) or locked (encrypted) volumes and system partitions are refused with the reason, and on macOS NTFS volumes too (on Linux and Windows NTFS can be renamed) (Tools menu; `rscc label-device`)
- **Lists in a pane:** search results, duplicates, folder-comparison differences or a text list of paths (menu Pane on macOS, File on Linux and Windows → *Open File List…*) shown as a pane you can copy, move or delete from
- **Offline translation** (AI menu or right-click → *Translate…*): documents and subtitles (txt, md, srt, vtt, docx, odt, epub), subtitles inside an MKV video (you pick the track; the result is `Video.sk.srt`) and the text of PDFs and images (the result is a `.txt`) are translated by a model running locally in Ollama, into any of 51 languages; nothing leaves the computer and the original is never overwritten. Translation saves itself as it goes, can be paused, saved partially and resumed. A translation window shows the text live, with Stop, Continue and saving what is done so far. Ollama and the models can be installed from the app, never without your confirmation; models and defaults are in Settings → AI → Translation. `rscc translate`. See [Offline file translation](HOWTO.md#offline-file-translation) Each language can have its own glossary of names and technical terms.
- **AI** (own menu in the menu bar): ask Claude, ChatGPT or Gemini about selected files, open an AI agent (Claude Code, Gemini CLI, Codex)
  in the folder, or use your own API key for answers right in the app – incl. "what to do with the selected items" (the AI proposes
  safe steps such as ZIP, PDF, new folder; nothing runs before you review it); speech to text with a locally installed whisper (models are downloaded and managed in Settings → AI → Speech to Text); Claude Desktop and Claude Code can use
  Rsync Commander as a tool over MCP (`rscc mcp`: "back up Documents to the server and verify it", "which transfer
  failed today and why?")
- **Time Machine (Mac only):** a connected disk that is a Time Machine destination offers *Back Up Now*, *Stop Backing Up* and *Open Backups* in the disks menu; you can copy files out of the backups, never into them. **Eject** takes all volumes of one disk together and, when something holds the disk, names the program that uses it (Linux and Windows show the same ⏏ icon on the disk row, Ctrl+E from the keyboard). After an eject, a green strip in the panel says which volumes were successfully ejected
- **Features and add-ons** (Help menu): one window lists the optional features by what you want to do, shows whether each is ready or what is missing, installs missing programs only with the exact command shown first and your confirmation, and can hide the menus of groups you do not use; the Windows installer has a page for the same choice. **Helper Tools** show each tool's version, flag tools below the lowest safe version, offer *Update* with the package manager and *Check for Newer Versions* (a weekly check is optional and off by default), and let you choose an own path to any helper program (*Choose Path…*, `rscc tools path`) that is checked for safety. A short tour at the first start and *What's new* after an update can be reopened from the Help menu. See [Features and add-ons](HOWTO.md#features-and-add-ons)
- **In the terminal:** `rscc` (package `rsync-commander-cli` on Linux servers) – copy, move, mirror and verify from
  a script or cron, with the same engine, favorites and passwords as the window, e.g. `rscc copy ~/Photos +backup`;
  `rscc rm` deletes to the Trash, permanently or with overwriting; `rscc ui` opens two panes like mc (queue, archives as folders, compare, batch rename, duplicates).
  See [Terminal and scripts](HOWTO.md#terminal-and-scripts-rscc) and `man rscc`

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
| `Space` or `⌘Y` | Quick Look preview, as in Finder (for folders, MKV and files Quick Look cannot show, the info window opens instead) |
| `⌘I` | information about the selected file or folder: size, dates, permissions, disk; folder size and counts, video length and tracks (with ffmpeg), image dimensions; for a folder that is a git work tree, a Git section (branch, upstream ahead/behind as of the last fetch, changed/staged/untracked counts, last commit – it never fetches, never runs a repository's own filters or hooks, local folders only). On Linux and Windows `Alt+Enter` |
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
  [guide](HOWTO.md#connect-to-a-server-ssh--sftp).
- **Archives** open like folders (Enter or double-click on a zip, tar.gz, 7z, rar …). They are
  read-only: browse, open files, and copy items out with F5, drag and drop or ⌘C/⌘V. See the
  [guide](HOWTO.md#open-an-archive-like-a-folder).
- **Find Files** (`⇧⌘F`) searches by name and, optionally, for text inside files.
- **Languages**: Slovak, English, French, Spanish, Czech and Polish (the last four translated by AI).
- **AI** (`⌥⌘J`): selected files to Claude, ChatGPT or Gemini with a ready-made or your own question (no key,
  the app sends nothing by itself) and an AI agent (Claude Code, Gemini CLI, Codex) in Terminal in the folder; Settings → AI → Basics.
  With your own API key (Claude, OpenAI, Gemini) or your own server (Ollama, LM Studio) the AI answers right in the
  app and suggests file names by content in Batch Rename; off by default, Settings → AI → AI in the App.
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
