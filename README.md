<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

A two-pane (Total Commander style) file manager for macOS built on top of `rsync`, with Finder
context-menu integration and progress in the menu bar.

English · **[Slovensky](README.sk.md)**

**❓ [How-to guide](docs/HOWTO.md)** – step-by-step recipes: copying to an external drive,
safe moves, mirror backups, verification, SSH, favorites, troubleshooting. The same guide
opens from the **?** button in the app window.

- copy, move, mirror (`--delete`) and checksum verification
- asks before overwriting: lists the files that already exist in the destination and differ, with sizes on both sides
- a speed limit you can change while a transfer is running
- pause, cancel, and resume of interrupted transfers
- progress in the window (status line and a collapsible rsync output pane), in a Transfers window, in the menu bar, on the Dock icon and optionally in Terminal
- create, rename and delete folders right in the panes; editable favorites
- folder comparison with a preview: for each file you choose whether and in which direction it is transferred
- saved jobs (e.g. a regular backup in one click), an optional transfer queue
- clipboard like in Finder (`⌘C`, `⌘V`, `⌥⌘V`), drag and drop between panes and from/to Finder
- tabs in panes, back/forward history, quick filter, folder sizes, file search, batch rename, Terminal or SSH in the open folder
- light and dark appearance, or follow the system; a Norton / Volkov Commander theme (blue panels, yellow headers, double frame) and custom colors
- open files in their default apps, preview with Space (Quick Look), edit in an editor with F4 – including files on a server
- servers over SSH: browse right in a pane, upload and download, key files, passwords in the macOS Keychain, import of FileZilla sites; SMB/AFP/NFS network shares
- optionally without the menu bar icon – as a regular Dock app
- English and Slovak interface, switchable at runtime

## Requirements

| What | Needed | Note |
|---|---|---|
| macOS | 13 or later, Apple Silicon or Intel | |
| rsync on your Mac | **nothing to install** – the app runs with the `openrsync` built into macOS | limited: progress is only an estimate, and server paths with spaces or special characters are refused |
| rsync 3.1 or newer | **recommended** (`brew install rsync`) | the app offers to install it on first launch, see [Installing rsync](#installing-rsync) |
| Homebrew | only to install the newer rsync | the *Install* button sets it up too if it is missing |
| For servers | SSH access to the server and `rsync` installed **on the server** | folder sizes, search and batch rename also use the server's standard `du`, `find`, `mv` and `stat` |
| To build from source | Command Line Tools (`xcode-select --install`) | full Xcode is not required |

Nothing else is needed – the app has no other dependencies and installs nothing by itself.

## Installation

### Prebuilt app

1. Download `RsyncCommander.zip` from the [latest release](https://github.com/Lacike007/rsync-commander/releases/latest)
   and unzip it. The app runs on Apple Silicon and Intel, macOS 13 or later.
   From version 2.4 on, each release lists the SHA-256 checksum of the zip in its notes
   (and as `RsyncCommander.zip.sha256`); compare it with `shasum -a 256 RsyncCommander.zip`.
2. Move `Rsync Commander.app` to your Applications folder. Up to version 2.2 the app was
   called `RsyncFinder.app`; delete that one when upgrading. Settings and favorites are
   taken over on first launch.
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

**Favorites:** right-click a folder → *Add to Favorites* or *Remove from Favorites*; if the
folder is already there, the menu says so. Right-clicking empty space applies to the folder
currently open in the pane. The folder button to the left of the path opens the list of
favorites, mounted volumes and recent destinations; you can also restore the default list
there and, under *Edit Favorites…*, change an item's name, path and, for a server, its
address, user, port and key file. The context menu also has Rename, Delete and New Folder.

**Language:** the interface is available in English and Slovak. It follows the system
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
- **Move** also deletes `.DS_Store` files in the source (when excluding them is on), so no
  seemingly empty folders are left behind.
- If the items don't show up in Finder's menu: System Settings → Keyboard → Keyboard
  Shortcuts → Services → Files and Folders, or run `killall Finder`.
- Logs are in `~/Library/Logs/RsyncCommander/`.

## Security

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
  runs under your account; this closes the practical ways.)
- **Only an ssh that the app itself started may ask for the password**: the app checks that
  the asking process is its own descendant, so a key copied from another process is useless.
  In Settings you can also require **Touch ID or your Mac password** before every use of a
  saved password. The safest way to log in is still an SSH key instead of a password.
- **The server's host key** is verified as with plain ssh; for an unknown server the app asks.
- **A server name must be an ordinary name**: letters, digits, dots, hyphens, optionally
  `user@`. An address starting with a hyphen is refused everywhere (path field, Connect
  window, favorites, FileZilla import, saved jobs), because ssh would read it as an option.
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
```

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

## License and contributing

[MIT](LICENSE) – use, modify and redistribute the code freely; just keep the license text.
Forks and pull requests are welcome.

Have an idea or found a problem?

- [Suggestion or bug](https://github.com/Lacike007/rsync-commander/issues/new/choose) – via Issues
- [Question or comment](https://github.com/Lacike007/rsync-commander/discussions) – via Discussions
