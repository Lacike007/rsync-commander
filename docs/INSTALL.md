# Installation

English · **[Slovensky](INSTALL.sk.md)** · [back to README](../README.md)

## Requirements

| What | Needed | Note |
|---|---|---|
| macOS | 13 or later, Apple Silicon or Intel | |
| rsync on your Mac | **nothing to install** – the app runs with the `openrsync` built into macOS | limited: progress is only an estimate, and server paths with spaces or special characters are refused |
| rsync 3.1 or newer | **recommended** (`brew install rsync`) | the app offers to install it on first launch, see [Installing rsync](#installing-rsync) |
| Homebrew | only to install the newer rsync | the *Install* button sets it up too if it is missing |
| Archives | **nothing to install** – the `tar` built into macOS reads zip, tar (gz, bz2, xz, zst), 7z, rar, cab, lha, cpio, xar, deb, rpm | `arj`, and the 7z / rar files tar cannot read, need 7-Zip (`brew install sevenzip`) |
| Optional tools | whisper.cpp and ffmpeg (speech to text; its `ffprobe` also shows video and audio details in the info window; ffmpeg also converts videos a TV or projector cannot play), LibreOffice (documents to PDF), MKVToolNix (audio tracks and subtitles in MKV; GPL, only called), Ghostscript (reducing PDFs; AGPL, only called, not bundled), qpdf (PDF tools on Linux when pypdf is missing), 7-Zip, rclone (cloud storage), Ollama (offline translation) | used only when installed; **Helper Tools…** lists them with the install command |
| Python 3 | only for *Send to a TV or projector* and the MCP feature | `brew install python` or `xcode-select --install` |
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
Linux with apt on a system that ships PySide6 (Debian 13+, Ubuntu 25.04+, KDE neon) it adds the signed repository and installs the package
– later versions come with system updates. On Ubuntu 24.04 and Linux Mint 22 (same base as Ubuntu 24.04) there are no PySide6
packages, so it installs the few packages it needs with apt (python3, python3-venv, libraries for Qt) and the app from the
signed tar.gz into `~/.local` with its own Python environment (`./install.sh --venv`; run it as a normal user, not root);
there new versions are not delivered by apt: the app tells you about them and opens the release page, or run the command
again. On Fedora, RHEL (dnf/yum), openSUSE (zypper) and Arch Linux
(pacman) it installs the dependencies with the package manager and the app from the tar.gz into
`~/.local` (run it as a normal user; sudo asks for the password). Downloads are checked against the
release's signed manifest (Ed25519; the public key is inside the script, not in the release). This needs
OpenSSL 3 (on the Mac `brew install openssl@3`) or python3; if neither is found the installer stops
instead of continuing silently – re-run it with `RSC_GET_UNVERIFIED=1` to accept the SHA-256 from the
release alone. Read the script first if you like:
[`scripts/get.sh`](../scripts/get.sh).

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
app works with it, but the percentage is only an estimate based on file count and the time
remaining is only a rough guess from the elapsed time (shown from 2 %). rsync 3.1 or newer is recommended.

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

## Linux (KDE and other desktops)

On Linux Rsync Commander is a **Qt window** (`linux/rsync_commander.py`, PySide6) over the same
engine as on macOS: the Swift sources build there without a window and do the listing,
archives, transfers and the overwrite check; the window drives them. Tested on KDE neon
24.04 (Plasma).

### Install from the apt repository (Debian 13+, Ubuntu 25.04+, KDE neon)

These manual steps are for systems that ship the PySide6 packages (checked: Debian 13 and Ubuntu 25.04, 25.10 and 26.04
have them; Ubuntu 24.04 does not, and Linux Mint 22 has the same base – there use the one-line command above,
which installs from the tar.gz instead). You can also add the Rsync Commander repository
[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander) – five commands in a terminal:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
gpg --show-keys /usr/share/keyrings/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update
sudo apt install rsync-commander
```

The first command downloads the public key the packages are signed with, the second prints its fingerprint
(`gpg` prints it in groups of four: compare it with the fingerprint below ignoring spaces, on the first line, the primary
key `pub`; it is also on the [project website](https://lacike007.github.io/rsync-commander). If it differs, delete the
downloaded file with `sudo rm /usr/share/keyrings/rsync-commander.gpg` and do not continue)
and the third adds the source to `/etc/apt/sources.list.d`. Rsync Commander then appears in the application menu and in Discover, and new
versions arrive with the regular system updates (Discover, `sudo apt upgrade`). When the app finds a new
version (Help → Check for Updates), **Update Now** installs it through apt right from the window (the system
asks for the password; only Rsync Commander is updated) and restarts the app. With the tar.gz install the
app only opens the release page.
The recommended tools come along (archives, passwords in the wallet, network shares, HEIC photos –
`libheif-examples`, combining PDFs – `poppler-utils`). If one is missing, the app offers to install
it the first time it is needed (the system asks for the password), and Help → Helper Tools… has an
**Install Missing** button.
Key fingerprint (published here in the repository as a second place, independent of the website): `7F31 5B66 7CEB C34F 2885  D116 7FFC 8235 A573 62CD`.

**Without a terminal** (the same limit applies: the packages need PySide6 from the system, so not on Ubuntu 24.04 or Mint 22): download `rsync-commander-cli_<version>_amd64.deb` and `rsync-commander_<version>_all.deb`
from the [releases page](https://github.com/Lacike007/rsync-commander/releases/latest) and open them in this order
(Discover, or both at once: `sudo apt install ./rsync-commander*.deb`). The first one is the engine with the
terminal command `rscc`, the second the window. The packages add the same repository by themselves
(as Chrome does), so later updates come through Discover.

**Uninstall:** `sudo apt remove rsync-commander rsync-commander-cli`; remove the repository with
`sudo rm /etc/apt/sources.list.d/rsync-commander.sources /usr/share/keyrings/rsync-commander.gpg`.

It needs glibc 2.38 or newer (Ubuntu 24.04+, Debian 13+, Mint 22) and an x86_64 CPU.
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

- two panes with tabs, history, favorites, servers, disks and a filter; quick look with Space, an info window with Alt+Enter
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

Erasing or renaming a stick, card or external disk needs `udisks2`, `exfatprogs` and `dosfstools` (plus `ntfs-3g` to rename NTFS volumes, `btrfs-progs` and `xfsprogs` for btrfs and XFS names; the deb recommends them; the app offers to install them when missing), speech to text needs `whisper.cpp` and `ffmpeg` (optional, not bundled).

Compared with macOS, only confirming a stored password with a fingerprint is missing. The update
check works as on macOS: at most once a day, one anonymous request to GitHub; it can be turned off
in Settings. Settings are in `~/.config/rsync-commander`, logs in `~/.local/state/rsynccommander/logs`.

**For the maintainer:** `./scripts/linux/package.sh` builds the `.deb` and `.tar.gz` into `dist/`
(GitHub Actions also uploads them as the `rsync-commander-linux-packages` artifact), and
`./scripts/linux/appimage.sh` builds the AppImage (needs squashfs-tools, zsync, the pinned type-2 runtime and a relocatable Python, see the header of the script; GitHub Actions builds it too), and
`./scripts/linux/apt-repo.sh --publish` builds and publishes the apt repository (the signing key is in
`~/.config/rsync-commander-release/gnupg`).

## AppImage (Linux x86_64)

One file that brings its own Python and Qt (PySide6), so it does not depend on the Python or Qt packages of your
distribution. Download `rsync-commander-<version>-linux-x86_64.AppImage` from the
[releases page](https://github.com/Lacike007/rsync-commander/releases/latest), then:

```sh
chmod +x rsync-commander-<version>-linux-x86_64.AppImage
./rsync-commander-<version>-linux-x86_64.AppImage
```

The terminal command is in the same file: `./rsync-commander-<version>-linux-x86_64.AppImage --rscc --help`
(or make a symlink named `rscc` to it).

**What it takes from your system** (it is not inside the file):

- `rsync` and `ssh` (`openssh-client`), and the other helper tools of the app (bsdtar, 7z, pdfunite, …) from the `PATH`,
  exactly as in the other packages;
- glibc 2.38 or newer (Ubuntu 24.04+, Debian 13+, Fedora 39+) and libcurl – the same baseline as the engine in the `.deb`;
- **FUSE** to mount the image: `libfuse2` (Ubuntu 22.04+: `sudo apt install libfuse2t64`) or FUSE 3 – the current runtime
  works with both. Without FUSE start it with `--appimage-extract-and-run` (the file unpacks itself to a temporary
  folder, needs ~400 MB there and does not work if that folder is mounted `noexec`; FUSE is preferred, because
  nothing is unpacked and nothing is left behind);
- the system libraries the Qt platform plugins need (all present on a normal desktop; the image does not carry them):
  OpenGL/EGL (`libgl1`, `libegl1`), `libfontconfig1`, `libfreetype6`, `libdbus-1-3`, `libglib2.0-0`, `libxkbcommon0`; on
  X11 also `libxkbcommon-x11-0`, `libx11-xcb1` and the xcb helper libraries `libxcb-cursor0`, `libxcb-icccm4`,
  `libxcb-image0`, `libxcb-keysyms1`, `libxcb-render-util0`, `libxcb-shape0`, `libxcb-xkb1` (plus the basic `libxcb-*`
  ones: randr, render, shm, sync, xfixes); on Wayland `libwayland-client0` and `libwayland-cursor0`. On a minimal system
  install the missing ones with `sudo apt install libxcb-cursor0 libxcb-icccm4 libxcb-image0 libxcb-keysyms1
  libxcb-render-util0 libxcb-shape0 libxcb-xkb1 libxkbcommon-x11-0`.
  After unpacking with `--appimage-extract`, `squashfs-root/AppRun --check-libs` lists missing libraries.

**Settings** stay in the usual places (`~/.config/rsync-commander`, logs in `~/.local/state/rsynccommander`), so you can
switch between the AppImage, the `.deb` and the tar.gz without losing anything. The file does not install itself:
there is no menu entry until a tool such as AppImageLauncher or your file manager's "Integrate" adds one.

**Updating:** Help → Check for Updates… tells you about a new version and opens the release page; download the new file
and replace the old one (the app does not replace itself). From the version after 3.5.0 the file also carries update
information and every release has a `.zsync` file next to it, so tools such as
[AppImageUpdate](https://github.com/AppImage/AppImageUpdate) or [AppManager](https://github.com/kem-a/AppManager) can
find the new version and download only the parts that changed. AppImageUpdate also checks that the new file is signed with
the same key as the one you have; other tools may trust the GitHub release alone. **Removing:** delete the file (settings can stay or be
removed from the two folders above).

Only the x86_64 build exists. From the version after 3.5.0 the image carries a GPG signature made with the key of the
apt repository (fingerprint above); the runtime does not check it when the app starts. You can also compare the SHA-256 in
the release notes. What is inside is listed
in `usr/share/doc/rsync-commander/THIRD-PARTY-NOTICES.txt` (`--appimage-extract` unpacks it).

## Portable version (Windows and Linux)

Nothing is installed: unpack the archive and start the program, also from a USB stick. There is no portable
version for macOS (the Mac zip runs from any folder anyway).

**What to download** from the [releases page](https://github.com/Lacike007/rsync-commander/releases/latest):

| File | What it is |
|---|---|
| `rsync-commander-<version>-windows-x64-portable.zip` | the window and `rscc`, Windows 10 or 11, 64-bit |
| `rsync-commander-<version>-windows-x64-cli-portable.zip` | terminal only: `rscc` with its two-pane interface, no window, smaller |
| `rsync-commander-<version>-windows-arm64-portable.zip` | the same for Windows on ARM (ARM64), native |
| `rsync-commander-<version>-windows-arm64-cli-portable.zip` | terminal only, Windows on ARM (ARM64), native |
| `rsync-commander-<version>-linux-x86_64-portable.tar.gz` | the window and `rscc`; needs python3 with PySide6 and cryptography, rsync and ssh from your distribution |
| `rsync-commander-<version>-linux-x86_64-cli-portable.tar.gz` | terminal only; needs just python3, rsync and ssh |

**How to run:** unpack the archive anywhere and start `Rsync Commander.exe` (Windows) or `./rsync-commander` (Linux);
in the terminal-only packages start `rscc.exe` or `./rscc` (`rscc ui` opens the two panes). On a stick formatted as
FAT32, which cannot mark files as executable, use `sh ./rsync-commander` or `sh ./rscc`. The Windows zip is not
code-signed, so SmartScreen warns the first time: **More info → Run anyway**. The archive's `README.txt` lists the
Linux packages to install.

**Where the data goes:** the file `portable.txt` next to the program switches on portable mode. Settings, favorites,
transfer logs, temporary copies made while editing and speech models are kept in the `data` folder next to the
program; nothing is written to the user profile or, on Windows, to the registry. Only a tiny helper for SSH
passwords (and, when the stick cannot run programs, a copy of the engine) goes to the private temporary folder of your
session. When you translate files with Ollama, an empty lock file (no data) is also created in your profile, so that a
portable and an installed copy do not stop each other's Ollama. Delete `portable.txt` and the program behaves like a normal installation. **Settings → Security** shows the
data folder and can delete the logs of finished transfers whenever the app closes (they contain file and server names).

**Limits:**

- Saved server passwords are **off by default**, so the password wallet of the computer you plug the stick into stays
  untouched; you can turn them on in Settings, but then the password stays on that computer. SSH keys and known hosts
  still come from that computer's `~/.ssh`.
- Favorites on the stick are saved relative to it, so they still work when the stick gets another drive letter or
  mount point.
- Updates are only announced (the app tells you a new version is out): download the new archive and unpack it over
  the folder; `data` stays.

## Windows

On Windows Rsync Commander is the same Qt window as on Linux, over the same engine. rsync, ssh
and bsdtar are bundled (from [MSYS2](https://www.msys2.org); their licenses are installed in
`engine\tools\share\licenses`), so nothing else has to be installed. Windows 10 or 11, 64-bit.

**Windows on ARM (ARM64)** has its own native build: `rsync-commander-<version>-windows-arm64-setup.exe` (the window, `rscc` and the engine are ARM64; the installer refuses to run on x64 Windows). The bundled rsync, ssh and bsdtar are x64 programs from MSYS2 (there is no ARM64 build of them), which Windows on ARM runs emulated; transfers work, but they are not as fast as native programs. The x64 installer also runs on ARM (all emulated). One-click updates (Help → Check for Updates…) follow the build you run: an ARM64 app updates to ARM64, an x64 app to x64; to switch, install the other setup file over it.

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
- Speech to text and `ffmpeg` (its `ffprobe` fills in video and audio details in the info window) are optional and not bundled; **Help → Helper Tools…** shows how to add them.
- Updates: **Help → Check for Updates… → Update Now** downloads the new installer, checks its signature, installs it and
  restarts the app (from version 2.7.2 on; earlier versions are updated by running the new installer by hand).
