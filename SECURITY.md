# Security

English · **[Slovensky](SECURITY.sk.md)** · [back to README](README.md)

## Reporting a vulnerability

Please do not open a public issue for a security vulnerability. Use GitHub's private vulnerability reporting instead: open the **Security** tab of the repository and choose **Report a vulnerability**.
The report stays private until a fix is released.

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
- **Erasing a whole USB stick, card or external disk:** only USB sticks, memory cards and external USB disks up to
  2 TiB are offered – never an internal or system disk, a partition or live media. You choose between a quick format
  (old data can still be recovered) and overwriting everything. The device identity (serial number, size, model,
  partitions) is re-checked right before every destructive step; you confirm with a small sum after seeing the whole
  device line, and the command line (`--yes`) must name exactly which device is erased. Renaming a volume
  (`rscc label-device`) changes only the label, never the data, and offers exactly the same devices.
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
- **The app transfers with GNU rsync, never with `openrsync`** (on a Mac it carries its own, or uses a newer one
  from Homebrew). With GNU rsync names on the server are sent protected (`-s`).
- **A server with `openrsync` or an old rsync** (another Mac, for example) passes the path to a shell, so the app
  refuses server paths that contain spaces or special characters; such a name is never executed. Browsing those
  folders still works (properly quoted `ls` over SSH). With `openrsync` on either side only a **plain copy** runs:
  move, mirroring (and any `--delete…`), older versions, “skip existing” and “newer only” are refused before anything
  starts, because `openrsync` can lose files with them. Copies go without extended attributes and say so. Use GNU
  rsync 3.1 or newer on the server to lift these limits.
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
- **AI API keys** (Settings → AI → AI in the App) are stored in the Keychain (Linux: system keyring via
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
  with F5 keep the mark too (not to a server whose rsync does not accept extended attributes). A symbolic link inside an archive is never opened, only copied as a link.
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
- **Without a request from you the app connects only for the update check.** At launch, at most once a day, it asks
  the public GitHub API for the latest release (`api.github.com`, no account, no identifiers; GitHub sees your IP
  address as with any page visit) and downloads the small signed update manifest of that release. On macOS and Linux
  it downloads and installs no update by itself – it only offers to open the release page (on Linux installed from
  the apt repository, and on Windows, it can install the update on request, see [Installation](docs/INSTALL.md)).
  Turn it off in Settings ("Check once a day whether a new version is out"); **Check for Updates…** in the menu then
  still works on request. A weekly check for newer helper programs is off by default.
- **Other connections happen only when you use a feature:** your servers, AI services (when you click Send), cloud
  storage, a TV or projector on your network, and downloads you confirm (speech and translation models, helper
  programs).
- **Offline translation:** text goes only to Ollama on this computer (`127.0.0.1`); models marked as cloud models are
  refused. The app installs Ollama or downloads a model only after you confirm. On a computer shared with other users,
  another user's program could occupy the Ollama port and receive the text – there, start your own Ollama first.
- **Cloud storage (rclone):** you sign in yourself in the browser; the app keeps its own encrypted rclone
  configuration with the password in the system keychain, checks that the rclone program could not have been
  swapped by another user, and gives AI applications (`rscc mcp`) no access to the cloud.
- **Helper programs** are installed or updated only after you confirm the shown command. An own path to a program is
  accepted only if nobody but you or an administrator can change it (see
  [How-to](docs/HOWTO.md#own-path-to-a-helper-program)).
- **Compress to ZIP / 7z / tar.gz** does not store your account or group name in the archive,
  nor macOS extended attributes (such as the address a file was downloaded from). The archive
  is written into a hidden folder first and then gets a free name without overwriting
  anything, so a link planted under that name in a shared folder cannot redirect it.
- **The app is not signed** with an Apple certificate. If you would rather not run a
  downloaded binary, build it from source.

Please report security problems privately, as described in [Reporting a vulnerability](#reporting-a-vulnerability).
