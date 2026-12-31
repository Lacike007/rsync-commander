# Development

English · **[Slovensky](DEVELOPMENT.sk.md)** · [back to README](../README.md)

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

`-forceSystemRsync YES` (Apple's `openrsync`, for tests) works only for a binary outside an `.app` bundle, such as the
one in `.build`; the installed app ignores it. A server with `openrsync` is simulated by
`python3 -I scripts/testing/old_server_test.py .build/release/RsyncCommander` (macOS, no disk images).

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

## Licenses of bundled components and trademarks

The Linux engine (deb and tar.gz) is built with the Swift standard library, Foundation and ICU linked
in; their licenses (Apache-2.0 with Runtime Library Exception, Unicode License v3) are installed next to
the app (`/usr/share/doc/rsync-commander`, or `licenses` in the tar.gz).

The macOS app (`Rsync Commander.app`) contains GNU rsync (GPL-3.0-or-later, built with popt – MIT – and rsync's copy of
zlib) in `Contents/Helpers`, with the licence texts in `Contents/Resources/licenses` and the list in
`Contents/Resources/THIRD-PARTY-NOTICES.txt`. `scripts/mac-rsync.sh` builds it from the pinned source archive (version and
SHA-256 in the script, GPG signature checked when `gpg` is installed, key in `packaging/mac-rsync/`). **Every release
that contains the Mac app must publish that exact archive and the build script in
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases)** – `scripts/release/gpl-sources.sh`
puts both into `<release dir>/sources/`; run it from the tagged commit. The weekly check also looks up CVEs for this version.
To raise the version change `VERSION` and `SHA256` in `scripts/mac-rsync.sh` and run `./scripts/test.sh`.

The Windows installer and the portable Windows zip contain the same separate programs and libraries (the terminal-only portable zip only what `rscc` needs: no Qt, no cryptography; its `THIRD-PARTY-NOTICES.txt` lists only what is in it). They have their own licenses (the Windows ARM64 packages contain the same MSYS2 programs, which are x64 builds run emulated by Windows on ARM, because MSYS2 has no ARM64 build of them; the packages list of the ARM64 build is published as `rsync-commander-windows-arm64-packages.txt` and checked weekly together with the x64 one):
Python (PSF), Qt, PySide6 and Shiboken6 (LGPL-3.0), cryptography with OpenSSL (Apache-2.0), pypdf (BSD), truststore (MIT),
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
The same weekly check also looks up the pinned Python wheels (`packaging/*/requirements.txt`, via OSV.dev) and the pinned whisper.cpp build (GitHub security advisories); `python3 scripts/security/check_bundled.py --selftest` tests it without network.

Tools the app only starts when they are installed (Homebrew rsync, 7-Zip, LibreOffice, MKVToolNix – GPL, only called, never bundled – Ghostscript (AGPL; only called for reducing PDFs, never bundled), qpdf, heif-convert,
pdfunite, tesseract, diff tools such as VS Code, Meld, KDiff3 or WinMerge, the AI agents Claude Code, Gemini CLI and
Codex) are not part of the app and keep their own licenses (on Windows the app can download whisper.cpp, MIT, and in the x64 BLAS build also OpenBLAS, BSD-3-Clause, from the pinned GitHub release b5907 on demand after a click and checks the SHA-256; it is never bundled, and ffmpeg (with ffprobe) from winget is the user's own installation); **Help → Helper Tools** lists each with its
purpose. The AI features without a key only open the web pages of Claude, ChatGPT and Gemini, and the checksum
window only the VirusTotal page – the app sends nothing to them by itself. The Anthropic, OpenAI and Google
APIs are called only after you enter your own key in Settings → AI → AI in the App, and only when you click Send;
the service's terms apply.
Claude, Anthropic, ChatGPT, OpenAI, Gemini, Google, Ollama, LM Studio, VirusTotal, Total Commander, Norton Commander, FileZilla, PuTTY, macOS, Finder, Windows and other names are trademarks of their owners and are mentioned only to describe what the app works with or resembles; Rsync Commander is
not affiliated with them.
