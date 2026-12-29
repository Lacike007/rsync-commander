# Vývoj

**[English](DEVELOPMENT.md)** · Slovensky · [späť na README](../README.sk.md)

```sh
./scripts/build.sh            # zostaví build/Rsync Commander.app
./scripts/build.sh install    # + nainštaluje, zaregistruje služby a spustí
./scripts/build.sh package    # univerzálna appka (arm64 + x86_64) zabalená do build/RsyncCommander.zip
swift scripts/make_icon.swift # pregeneruje Resources/AppIcon.icns
./scripts/test.sh             # testy bez UI: self-testy a skutočné lokálne prenosy s každým nájdeným rsyncom
```

Tie isté testy bežia na GitHub Actions pri každom pushi a pull requeste (`.github/workflows/test.yml`).

Jadro sa dá vyskúšať bez UI:

```sh
.build/release/RsyncCommander --headless copy /cieľ /zdroj --bw 10
.build/release/RsyncCommander -forceSystemRsync YES --headless verify /cieľ /zdroj
```

`-forceSystemRsync YES` (`openrsync` od Applu, na skúšky) platí len pre program mimo balíka `.app`, napríklad z
`.build`; nainštalovaná appka ho ignoruje. Server s `openrsync` napodobní
`python3 -I scripts/testing/old_server_test.py .build/release/RsyncCommander` (macOS, bez obrazov diskov).

| Súbor | Obsah |
| --- | --- |
| `RsyncCommand.swift` | hľadanie rsyncu a skladanie parametrov |
| `RsyncJob.swift` | beh úlohy po fázach (prenos, overenie, mazanie zdroja), čítanie priebehu |
| `CommanderWindow.swift`, `FilePane.swift` | dvojpanelové okno |
| `OptionsView.swift` | voľby pod panelmi (SwiftUI) |
| `AppDelegate.swift` | ikona v menu lište, Dock, služby Findera, upozornenia |
| `Remote.swift` | SSH: zdieľané spojenie, kľúčové súbory, výpis priečinkov na serveri |
| `Keychain.swift`, `FileZillaImport.swift` | heslá v Kľúčenke a dialóg na heslo, import z FileZilly |
| `LogPane.swift`, `TransfersWindow.swift`, `SettingsWindow.swift` | výpis rsyncu v okne, okno prenosov, nastavenia |
| `RsyncInstaller.swift` | ponuka inštalácie rsyncu |
| `Localization.swift`, `Translations.swift` | prepínanie jazyka a anglické preklady |

Texty v zdrojákoch sú po slovensky; anglické preklady sú v `scripts/l10n/en.py` a súbor
`Translations.swift` sa z nich generuje. Po pridaní alebo zmene textu spustite
`python3 scripts/l10n/wrap.py` – obalí nové texty do `L()` a vypíše tie, ktorým chýba
angličtina.

Kód sa zámerne vyhýba makrám SwiftUI (`@State` a pod.), ktoré bez plného Xcode nie sú dostupné.

## Licencie pribalených súčastí a ochranné známky

Jadro pre Linux (deb aj tar.gz) má v sebe zabudovanú knižnicu Swiftu, Foundation a ICU; ich licencie
(Apache-2.0 s Runtime Library Exception, Unicode License v3) sa inštalujú spolu s appkou
(`/usr/share/doc/rsync-commander`, v tar.gz priečinok `licenses`).

Appka pre macOS (`Rsync Commander.app`) obsahuje GNU rsync (GPL-3.0 alebo novšia, zostavený s popt – MIT – a s kópiou
zlib dodávanou s rsyncom) v `Contents/Helpers`, texty licencií v `Contents/Resources/licenses` a zoznam
v `Contents/Resources/THIRD-PARTY-NOTICES.txt`. Zostavuje ho `scripts/mac-rsync.sh` z pripnutého zdrojového archívu
(verzia a SHA-256 v skripte, GPG podpis sa overí, keď je nainštalované `gpg`, kľúč je v `packaging/mac-rsync/`).
**Pri každom vydaní s Mac appkou treba presne tento archív a zostavovací skript zverejniť v
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases)** – `scripts/release/gpl-sources.sh`
dá oboje do `<priečinok vydania>/sources/`; spúšťať z commitu s tagom. Týždenná kontrola hľadá CVE aj pre túto verziu.
Novšia verzia: zmeniť `VERSION` a `SHA256` v `scripts/mac-rsync.sh` a spustiť `./scripts/test.sh`.

Inštalátor pre Windows a prenosný zip pre Windows obsahujú aj samostatné programy a knižnice (zip len pre terminál len to, čo `rscc` potrebuje: bez Qt a bez cryptography; jeho `THIRD-PARTY-NOTICES.txt` uvádza len to, čo v ňom je) s vlastnými licenciami (balíky Windows ARM64 obsahujú tie isté programy MSYS2; sú to zostavy x64, ktoré Windows na ARM spúšťa emulovane, lebo MSYS2 ARM64 verziu nemá; zoznam balíkov zo zostavy ARM64 sa zverejňuje ako `rsync-commander-windows-arm64-packages.txt` a týždenná kontrola ho berie spolu s x64): Python (PSF),
Qt, PySide6 a Shiboken6 (LGPL-3.0), cryptography s OpenSSL (Apache-2.0), pypdf (BSD), truststore (MIT), zavádzač
PyInstalleru (GPL-2.0 s výnimkou pre zavádzač), runtime Swiftu a Foundation (Apache-2.0) s ICU (Unicode
License v3), libxml2 (MIT), libcurl (licencia curl) a zlib, runtime Microsoft Visual C++ a z
[MSYS2](https://www.msys2.org) rsync, OpenSSH (ssh, ssh-keygen), bsdtar, bash (`sh.exe`), coreutils
(`rm.exe`) a msys2-runtime s ich knižnicami (rsync, bash, coreutils a msys2-runtime sú GPL-3.0; libiconv,
libintl, libidn2 a gcc-libs sú (L)GPL). V nainštalovanom priečinku je každý z nich s verziou, textom
licencie a adresou zdrojového kódu (`THIRD-PARTY-NOTICES.txt`, `licenses`, `engine\tools\VERSIONS.txt`).
Presné zdrojové archívy pribalených balíkov MSYS2 sú ku každej verzii zverejnené v
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases), odkaz je pri každom
vydaní (a zverejnené aj na
[repo.msys2.org](https://repo.msys2.org/msys/sources/)); najmenej tri roky od posledného šírenia danej
verzie je úplný zodpovedajúci zdrojový kód týchto súčastí pod GPL/LGPL k dispozícii aj na požiadanie cez
issue, za cenu nepresahujúcu náklady na jeho poskytnutie. Kodek HEVC v ňom nie je: fotky
HEIC číta Windows vlastnými rozšíreniami. Každé zostavenie berie najnovší rsync a OpenSSH z MSYS2
a týždenná kontrola na GitHube hľadá nové CVE pre verzie v poslednom vydaní; keď sa niektoré týka,
založí issue. Oprava sa k používateľom Windowsu dostane s ďalším vydaním cez aktualizáciu jedným klikom.

Nástroje, ktoré appka len spúšťa, ak sú nainštalované (Homebrew rsync, 7-Zip, LibreOffice, MKVToolNix – GPL, len sa volá, nikdy nie je pribalený – Ghostscript (AGPL; len sa volá na zmenšenie PDF, nikdy nie je pribalený), qpdf, heif-convert,
pdfunite, tesseract, nástroje na porovnávanie súborov ako VS Code, Meld, KDiff3 či WinMerge, AI agenti Claude Code,
Gemini CLI a Codex), v appke nie sú a platia pre ne ich vlastné licencie (na Windowse appka na požiadanie po kliknutí stiahne whisper.cpp, MIT, a v zostave x64 BLAS aj OpenBLAS, BSD-3-Clause, z pripnutého vydania b5907 na GitHube a overí SHA-256; nikdy nie je pribalený, a ffmpeg (s ffprobe) z wingetu je vlastná inštalácia používateľa); zoznam s účelom každého je
v **Pomocník → Pomocné nástroje**. Funkcie AI bez kľúča len otvárajú stránky služieb Claude, ChatGPT a Gemini
a kontrola súčtov len stránku VirusTotal – appka do nich nič sama neposiela. API služieb Anthropic, OpenAI
a Google appka volá len vtedy, keď v Nastaveniach → AI → AI s kľúčom zadáte vlastný kľúč, a len po kliknutí na
Odoslať; platia pre to podmienky danej služby.
Claude, Anthropic, ChatGPT, OpenAI, Gemini, Google, Ollama, LM Studio, VirusTotal, Total Commander, Norton Commander, FileZilla, PuTTY, macOS, Finder, Windows a ďalšie názvy sú ochranné známky svojich vlastníkov a spomínajú sa len na opis toho, s čím appka pracuje alebo čo pripomína; Rsync Commander
s nimi nie je nijako spojený.
