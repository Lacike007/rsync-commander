<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Dvojpanelový správca súborov (v štýle Total Commandera) postavený nad `rsync`, pre **macOS**, **Linux** a **Windows**, **s AI na požiadanie**.
Prenosy s overením, servery cez SSH, naplánované zálohy a bezpečné mazanie – v okne aj v termináli.
AI je voliteľná a predvolene vypnutá; keď ju zapnete, navrhne, čo s označenými súbormi, a odpovie na otázky o nich. Web: **[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander/sk/)**

**[English](README.md)** · Slovensky · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · **[Español](README.es.md)** · **[Polski](README.pl.md)**

**❓ [Návod](docs/HOWTO.sk.md)** – postupy krok za krokom; ten istý návod otvára tlačidlo **?** v okne appky.

![Rsync Commander: dva panely, päť fotiek označených na zálohu](docs/screenshots/sk/main.png)
<sub>Linux (KDE), tmavý vzhľad; okno na macOS a Windowse má rovnaké rozloženie.</sub>

## AI na požiadanie, za vašich podmienok

Na používanie Rsync Commandera AI nepotrebujete: predvolene je vypnutá a appka bez nej funguje naplno. Keď ju zapnete,
pomáha s tým, čo so súbormi aj tak robíte – a nikdy nekoná sama.

- **Čo s označenými?** Napíšte, čo chcete („priprav to na odoslanie zákazníkovi“), a AI navrhne kroky z pevného
  zoznamu toho, čo appka vie – nový priečinok, ZIP, PDF, prevod obrázkov, rozpoznanie textu, kontrolné súčty, kópia do
  druhého panela. Skontrolujete a odznačíte; nič sa nemaže ani neprepisuje. Posielajú sa len názvy, druhy a veľkosti.
- **Odpovede priamo v appke:** zhrnúť, preložiť, popísať fotky, názvy podľa obsahu v Hromadnom premenovaní, roztriediť
  neporiadok v priečinku (s možnosťou vrátiť), zhrnúť porovnanie priečinkov, vysvetliť zlyhaný prenos; hľadanie,
  vylúčenia či plán zálohy stačí opísať slovami a AI vyplní formulár.
- **Váš kľúč, vaša voľba:** Claude, OpenAI alebo Gemini s vlastným API kľúčom, alebo lokálny model (Ollama, LM Studio),
  a vtedy z počítača neodíde nič. Bez kľúča: Claude, ChatGPT alebo Gemini v prehliadači, alebo Claude Code, Gemini CLI,
  Codex v priečinku. Vypnutá, kým ju nezapnete; súbory sa pošlú až po kliknutí na Odoslať.
- **Claude môže appku používať** cez MCP (`rscc mcp`): zálohovať, kopírovať, overiť, „ktorý prenos dnes zlyhal a prečo?“
- **Prepis reči na text** cez lokálny whisper – zvuk sa nikam neposiela.
- **Preklad offline** dokumentov, titulkov (aj z videí MKV), PDF a obrázkov cez lokálny model Ollama – nič neopustí počítač.

| | |
|---|---|
| ![Čo s označenými? (AI)](docs/screenshots/sk/ai-plan.png) | ![Odpoveď AI v appke](docs/screenshots/sk/ai-answer.png) |
| **Čo s označenými?** – navrhnuté kroky, vykonajú sa až po kontrole | **Odpovede priamo v appke** s vlastným kľúčom |

## Čo vie

- **Prenosy:** kopírovanie, presun, zrkadlenie (`--delete`), overenie kontrolnými súčtami, pozastavenie, zrušenie a naviazanie, limit rýchlosti meniteľný za behu
- **Servery cez SSH:** prehliadanie, nahrávanie a sťahovanie priamo v paneli, prenos **zo servera na server**, sieťové zdieľania SMB/AFP/NFS; pri serveri sa ukáže voľné miesto
- **Cloudové úložiská** cez rclone: S3, OneDrive, Dropbox, Google Drive a Proton Drive (experimentálne) sa otvoria v paneli; kopírovanie oboma smermi a výsledok poctivo povie, či sa porovnali kontrolné súčty, alebo len veľkosti (Google Drive cez rclone nemusí fungovať, [podrobnosti](docs/HOWTO.sk.md))
- **Nástroje:** porovnanie priečinkov a súborov, hľadanie súborov a duplicít, kontrolné súčty, čo zaberá miesto, hromadné premenovanie
- **Naplánované zálohy:** v čase, každý deň alebo vo vybrané dni, so starými verziami bokom alebo snímkami s dátumom
- **Prepísať a zmazať** (`F8`) a **vymazanie či premenovanie celého USB kľúča, pamäťovej karty alebo externého disku**
- **AI:** vlastná ponuka, vlastný API kľúč alebo lokálny model, MCP pre Claude Desktop a Claude Code, prepis reči na text (pozri vyššie)
- **Terminál:** `rscc` do skriptov a cronu a `rscc ui` – dva panely ako v mc
- **Poslať do TV alebo projektora:** videá, hudba, fotky a prezentácie bez kábla (DLNA a Chromecast), ovládanie z počítača
- **Nástroje pre PDF a videá:** rozdeliť, vybrať strany, otočiť, zmenšiť, zamknúť a odomknúť PDF; nechať vybrané zvukové stopy a titulky videí MKV, aj pri viacerých videách naraz (bezplatné Ghostscript a MKVToolNix appka len volá, nepribaľuje)
- **Sieťové zariadenia:** sériová konzola a TFTP nahrávanie/sťahovanie
- Karty, obľúbené, schránka ako vo Finderi, ťahanie myšou, náhľad, informácie o súbore a úprava súborov
- Šesť jazykov rozhrania (slovenčina, angličtina, čeština, francúzština, španielčina, poľština), svetlý a tmavý vzhľad, téma Norton / Volkov Commander

Všetko podrobne: **[Všetky funkcie](docs/FEATURES.sk.md)**. Na webe: [všetko, čo vie](https://lacike007.github.io/rsync-commander/sk/features.html) a [ako sa testuje](https://lacike007.github.io/rsync-commander/sk/features.html#testing).

**Novinky v 3.5:** **preklad offline** dokumentov, titulkov (aj z videí MKV), PDF a obrázkov cez lokálny model
Ollama, **prepis reči na text**, ktorý sa ukladá po každej vete a dá sa v ňom pokračovať, **cloudové úložiská** cez rclone
(S3, OneDrive, Dropbox, Google Drive, Proton Drive – experimentálne) s poctivou kontrolou, okno **Funkcie a doplnky**,
verzie a aktualizácie pomocných nástrojov, krátka prehliadka pri prvom spustení, **Time Machine** na Macu, vysunutie
všetkých zväzkov disku, videá 4K na Chromecaste prevedené na 1080p, natívna verzia pre **Windows ARM64** a **AppImage**
pre Linux.
[Poznámky k vydaniu](https://github.com/Lacike007/rsync-commander/releases/latest)

**V ďalšej verzii (Mac):** appka má vlastný **GNU rsync** a `openrsync` vstavaný v macOS už nepoužíva. S `openrsync`
sa presun vie navždy zaseknúť a zrkadlenie so staršími verziami vie zmazať súbory bez ich uloženia, hoci ohlási úspech.

| | |
|---|---|
| ![Ponuka po pravom kliku na dokument s Rýchlymi akciami: zbaliť, vytvoriť PDF, preložiť](docs/screenshots/sk/context-menu.png) | ![Rýchle akcie pre tri fotky: zbaliť, konvertovať, PDF, rozpoznať text, otočiť, preložiť](docs/screenshots/sk/context-image.png) |
| **Pravý klik na dokument** | **Pravý klik na fotky** |
| ![Rýchle akcie pre nahrávku prednášky: prepis reči, zvukové stopy a titulky, preklad](docs/screenshots/sk/context-media.png) | ![Pravý klik s podponukou AI: opýtať sa na označené súbory alebo otvoriť AI agenta v priečinku](docs/screenshots/sk/context-ai.png) |
| **Pravý klik na video** | **AI z pravého kliku** |
| ![Pomocné nástroje pre zvuk a video: jeden chýba a je pri ňom príkaz na inštaláciu, jeden má vlastnú cestu](docs/screenshots/sk/helper-media.png) | ![Návrh roztriediť osem súborov do štyroch priečinkov, každý riadok sa dá odznačiť](docs/screenshots/sk/ai-tidy.png) |
| **Kontroluje pomocné nástroje** | **Roztriediť priečinok** |
| ![Ponuka AI](docs/screenshots/sk/ai-menu.png) | ![Nastavenia – AI s kľúčom](docs/screenshots/sk/settings-ai.png) |
| **Ponuka AI** vedľa Nástrojov | **Nastavenia → AI** – Claude, OpenAI, Gemini alebo lokálny model |
| ![Ponuka Nástroje](docs/screenshots/sk/tools.png) | ![Porovnanie priečinkov](docs/screenshots/sk/compare.png) |
| **Ponuka Nástroje** | **Porovnanie priečinkov** – smer pri každom súbore |
| ![Čo zaberá miesto](docs/screenshots/sk/space.png) | ![Hľadanie duplicít](docs/screenshots/sk/duplicates.png) |
| **Čo zaberá miesto** | **Hľadanie duplicít** podľa obsahu |
| ![Informácie o videu: dĺžka, rozlíšenie, zvukové stopy, titulky](docs/screenshots/sk/info.png) | ![Poslať do TV alebo projektora: zoznam zariadení](docs/screenshots/sk/send-tv.png) |
| **Informácie** o súbore (Alt+Enter), tu video | **Poslať do TV alebo projektora** bez kábla |
| ![Preklad titulkov: cieľový jazyk, tón a lokálny model](docs/screenshots/sk/translate.png) | ![Dokončený prepis reči s textom, uloženým súborom a tlačidlom Ukázať v paneli](docs/screenshots/sk/transcribe.png) |
| **Offline preklad** titulkov a dokumentov | **Prepis reči na text** priamo na vašom počítači |
| ![Priečinok z cloudu v ľavom paneli vedľa miestnej zálohy](docs/screenshots/sk/cloud-pane.png) | ![Okno Funkcie a doplnky so stavom každej skupiny funkcií](docs/screenshots/sk/features.png) |
| **Priečinok z cloudu v paneli,** kopírovanie oboma smermi | **Funkcie a doplnky:** čo je pripravené a čo chýba |
| ![rscc ui – dva panely v termináli](docs/screenshots/sk/terminal-panes.png) | ![príkazy rscc v termináli](docs/screenshots/sk/terminal-commands.png) |
| **`rscc ui`** – dva panely v termináli, aj cez ssh | **`rscc`** v skriptoch a v crone – kopírovanie a overenie kontrolnými súčtami |

![Sériová konzola](docs/screenshots/sk/serial.png)

## Inštalácia

**macOS** (13 alebo novší) a **Linux** – jeden príkaz:

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

Na Ubuntu 24.04 a Linux Mint 22 (rovnaký základ) funguje jednoriadkový príkaz tiež: tieto systémy nemajú balíky PySide6, preto sa appka nainštaluje z tar.gz s vlastným prostredím Pythonu. Nové verzie tam neprichádzajú cez apt: appka ich oznámi a otvorí stránku vydania, alebo príkaz spustite znova.

Na Macu si môžete stiahnuť aj `RsyncCommander.zip` z [posledného vydania](https://github.com/Lacike007/rsync-commander/releases/latest).

**Linux** (Debian 13+, Ubuntu 25.04+, KDE neon – systémy s balíkmi PySide6), apt repozitár, ručné kroky:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update && sudo apt install rsync-commander
```

**Windows** (10 alebo 11, 64-bit): stiahnite `rsync-commander-<verzia>-windows-x64-setup.exe` zo
[stránky vydaní](https://github.com/Lacike007/rsync-commander/releases/latest) a spustite ho (netreba práva správcu).

**Windows na ARM** (ARM64, napr. notebooky so Snapdragonom): stiahnite namiesto toho `rsync-commander-<verzia>-windows-arm64-setup.exe` – natívna verzia (prenosná: `…-windows-arm64-portable.zip`, `…-windows-arm64-cli-portable.zip`). Pribalené rsync, ssh a bsdtar sú programy pre x64, ktoré Windows spúšťa emulovane. Inštalátor pre x64 funguje aj na ARM.

**Prenosná verzia** (Windows a Linux, bez inštalácie – aj z USB kľúča): rozbaľte
`rsync-commander-<verzia>-windows-x64-portable.zip` alebo `rsync-commander-<verzia>-linux-x86_64-portable.tar.gz` a
spustite `Rsync Commander.exe` alebo `./rsync-commander`. Nastavenia, obľúbené a logy ostávajú v priečinku `data` vedľa
nej, ukladanie hesiel k serverom je predvolene vypnuté a obľúbené na kľúči fungujú, aj keď kľúč dostane iné písmeno
disku. SmartScreen vo Windowse pri prvom spustení varuje pred nepodpísaným programom (Ďalšie informácie → Spustiť aj
tak). Zip pre Mac beží odkiaľkoľvek už teraz. Len pre terminál (rscc aj s dvoma panelmi, bez okna), menšie: `…-windows-x64-cli-portable.zip` a `…-linux-x86_64-cli-portable.tar.gz`. Podrobnosti: `portable.txt` v archíve.

**AppImage** (Linux x86_64, jeden súbor, nesie vlastný Python aj Qt): `chmod +x rsync-commander-<verzia>-linux-x86_64.AppImage && ./rsync-commander-<verzia>-linux-x86_64.AppImage` – z vášho systému potrebuje rsync a ssh a FUSE (alebo `--appimage-extract-and-run`); pozri [docs/INSTALL.sk.md](docs/INSTALL.sk.md#appimage-linux-x86_64).

Viac: **[docs/INSTALL.sk.md](docs/INSTALL.sk.md)** – požiadavky, iné distribúcie Linuxu, zostavenie zo zdrojákov.

## Dokumentácia

- [Návod](docs/HOWTO.sk.md) – postupy krok za krokom
- [Všetky funkcie](docs/FEATURES.sk.md) – funkcie, použitie, dobré vedieť
- [Podrobnosti o inštalácii](docs/INSTALL.sk.md) – požiadavky, rsync, Linux, Windows
- [Bezpečnosť](SECURITY.sk.md) – ako appka chráni vaše dáta; nahlásenie zraniteľnosti
- [Vývoj](docs/DEVELOPMENT.sk.md) – zostavenie, testy, licencie pribalených súčastí
- `man rscc` – príkaz pre terminál

## Licencia a príspevky

[MIT](LICENSE) – kód môžete voľne používať, upravovať aj šíriť, stačí ponechať text licencie.
Forky a pull requesty sú vítané.

Appka pre macOS obsahuje GNU rsync (GPL-3.0 alebo novšia, s knižnicami popt a zlib).
Inštalátor pre Windows obsahuje rsync, OpenSSH a ďalšie programy pod GPL/LGPL z [MSYS2](https://www.msys2.org).
Ich presné zdrojové archívy sú pri každej verzii zverejnené v
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases) a úplný zodpovedajúci
zdrojový kód je k dispozícii aj na požiadanie cez issue. Licencie všetkých pribalených súčastí a poznámky
o ochranných známkach: [docs/DEVELOPMENT.sk.md](docs/DEVELOPMENT.sk.md#licencie-pribalených-súčastí-a-ochranné-známky).

Máte nápad, čo vylepšiť, alebo niečo nefunguje?

- [Návrh alebo chyba](https://github.com/Lacike007/rsync-commander/issues/new/choose) – cez Issues
- [Otázka alebo pripomienka](https://github.com/Lacike007/rsync-commander/discussions) – cez Discussions
- E-mail (netreba účet na GitHube): <rsynccommander.relapse181@passmail.net>
