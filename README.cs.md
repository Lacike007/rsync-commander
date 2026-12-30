<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Dvoupanelový správce souborů (ve stylu Total Commanderu) postavený nad `rsync`, pro **macOS**, **Linux** a **Windows**, **s AI na přání**.
Přenosy s ověřením, servery přes SSH, plánované zálohy a bezpečné mazání – v okně i v terminálu.
AI je volitelná a ve výchozím stavu vypnutá; když ji zapnete, navrhne, co s vybranými soubory, a odpovídá na otázky o nich. Web: **[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander/cs/)**

**[English](README.md)** · **[Slovensky](README.sk.md)** · Čeština · **[Français](README.fr.md)** · **[Español](README.es.md)** · **[Polski](README.pl.md)**

**❓ [Návod](docs/HOWTO.md)** – postupy krok za krokem; stejný návod otevře tlačítko **?** v okně aplikace.

![Rsync Commander: dva panely, pět fotek označených k záloze](docs/screenshots/cs/main.png)
<sub>Linux (KDE), tmavý vzhled; okno na macOS a Windows má stejné rozložení.</sub>

## AI na přání, za vašich podmínek

K používání Rsync Commanderu AI nepotřebujete: je ve výchozím stavu vypnutá a aplikace bez ní funguje plně. Když ji zapnete,
pomáhá s tím, co se soubory už děláte – a nikdy nejedná sama.

- **Co s označenými?** Řekněte, co chcete („připrav to k odeslání zákazníkovi“), a AI navrhne kroky z pevné sady, které
  aplikace umí – nová složka, ZIP, PDF, převod obrázků, rozpoznání textu, kontrolní součty, kopie do druhého panelu.
  Zkontrolujete je a odškrtnete; nic se nemaže ani nepřepisuje. Odesílají se jen názvy, druhy a velikosti.
- **Odpovědi přímo v aplikaci:** shrnutí, překlad, popis fotek, názvy podle obsahu v Hromadném přejmenování, třídění
  nepořádku ve složce (s vrácením zpět), shrnutí porovnání složek, vysvětlení neúspěšného přenosu; popište hledání,
  vyloučení nebo plán slovy a AI vyplní formulář.
- **Váš klíč, vaše volba:** Claude, OpenAI nebo Gemini s vlastním klíčem API, nebo místní model (Ollama, LM Studio),
  aby nic neopustilo počítač. Bez klíče: Claude, ChatGPT nebo Gemini v prohlížeči, případně Claude Code, Gemini CLI,
  Codex ve složce. Vypnuto, dokud to nezapnete; soubory se odešlou jen po kliknutí na Odeslat.
- **Claude může používat aplikaci** přes MCP (`rscc mcp`): zálohovat, kopírovat, ověřovat, „který přenos dnes selhal a proč?“
- **Převod řeči na text** přes místní whisper – žádné audio se nenahrává.
- **Překlad offline** dokumentů, titulků (i z videí MKV), PDF a obrázků přes místní model Ollama – nic neopustí počítač.

| | |
|---|---|
| ![Co s označenými? (AI)](docs/screenshots/cs/ai-plan.png) | ![Odpověď AI v aplikaci](docs/screenshots/cs/ai-answer.png) |
| **Co s označenými?** – navržené kroky, spustí se až po vaší kontrole | **Odpovědi přímo v aplikaci** s vlastním klíčem |

## Co umí

- **Přenosy:** kopírování, přesun, zrcadlení (`--delete`), ověření kontrolními součty, pozastavení, zrušení a navázání, limit rychlosti měnitelný za běhu
- **Servery přes SSH:** procházení, nahrávání a stahování přímo v panelu, přenos **ze serveru na server**, síťová sdílení SMB/AFP/NFS; u serveru se zobrazí volné místo
- **Cloudová úložiště** přes rclone: S3, OneDrive, Dropbox, Google Drive a Proton Drive (experimentální) se otevřou v panelu; kopírování oběma směry a výsledek poctivě řekne, zda se porovnaly kontrolní součty, nebo jen velikosti (Google Drive přes rclone nemusí fungovat, [podrobnosti](docs/HOWTO.md#google-drive-three-ways))
- **Nástroje:** porovnání složek a souborů, hledání souborů a duplicit, kontrolní součty, co zabírá místo, hromadné přejmenování
- **Plánované zálohy:** v daný čas, každý den nebo ve vybrané dny, se starými verzemi stranou nebo snímky s datem
- **Zálohy na disk:** vybrané složky se zálohují po připojení externího disku, USB flash disku nebo SD karty; předchozí verze změněných souborů zůstávají (bez šifrování), [jak na to](docs/HOWTO.md#backups-to-a-disk)
- **Přepsat a smazat** (`F8`) a **vymazání či přejmenování celého USB flash disku, paměťové karty nebo externího disku**
- **AI:** vlastní nabídka, vlastní API klíč nebo místní model, MCP pro Claude Desktop a Claude Code, převod řeči na text (viz výše)
- **Terminál:** `rscc` do skriptů a cronu a `rscc ui` – dva panely jako v mc
- **Poslat do TV nebo projektoru:** videa, hudba, fotky a prezentace bez kabelu (DLNA a Chromecast), ovládání z počítače
- **Nástroje pro PDF a videa:** rozdělit, vybrat strany, otočit, zmenšit, zamknout a odemknout PDF; ponechat vybrané zvukové stopy a titulky videí MKV, i u více videí najednou (bezplatné Ghostscript a MKVToolNix aplikace jen volá, nepřibaluje)
- **Síťová zařízení:** sériová konzole a TFTP nahrávání/stahování
- Karty, oblíbené, schránka jako ve Finderu, přetahování myší, náhled, informace o souboru a úprava souborů
- Šest jazyků rozhraní (angličtina, slovenština, čeština, francouzština, španělština, polština), světlý a tmavý vzhled, motiv Norton / Volkov Commander

Vše podrobně: **[Všechny funkce](docs/FEATURES.md)**. Na webu: [všechno, co umí](https://lacike007.github.io/rsync-commander/cs/features.html) a [jak se testuje](https://lacike007.github.io/rsync-commander/cs/features.html#testing).

**Novinky ve verzi 3.6.0:** **zálohy na disk**, které se spustí po jeho připojení a uchovají předchozí verze změněných
souborů; aplikace pro Mac má vlastní **GNU rsync** a `openrsync` vestavěný v macOS už nepoužívá (s ním se přesun může
navždy zaseknout a zrcadlení se staršími verzemi může smazat soubory bez jejich uložení, přestože ohlásí úspěch); a
opravy **případů, kdy se mohly ztratit soubory** nebo se přenos ohlásil jako hotový, i když něco chybělo.
[Poznámky k vydání](https://github.com/Lacike007/rsync-commander/releases/latest)

| | |
|---|---|
| ![Nabídka po pravém kliknutí na dokument s Rychlými akcemi: zabalit, vytvořit PDF, přeložit](docs/screenshots/cs/context-menu.png) | ![Rychlé akce pro tři fotky: zabalit, převést, PDF, rozpoznat text, otočit, přeložit](docs/screenshots/cs/context-image.png) |
| **Pravý klik na dokument** | **Pravý klik na fotky** |
| ![Rychlé akce pro nahrávku přednášky: přepis řeči, zvukové stopy a titulky, překlad](docs/screenshots/cs/context-media.png) | ![Pravý klik s podnabídkou AI: zeptat se na označené soubory nebo otevřít AI agenta ve složce](docs/screenshots/cs/context-ai.png) |
| **Pravý klik na video** | **AI z pravého kliknutí** |
| ![Pomocné nástroje pro zvuk a video: jeden chybí a je u něj příkaz k instalaci, jeden má vlastní cestu](docs/screenshots/cs/helper-media.png) | ![Návrh roztřídit osm souborů do čtyř složek, každý řádek lze odznačit](docs/screenshots/cs/ai-tidy.png) |
| **Kontroluje pomocné nástroje** | **Roztřídit složku** |
| ![Nabídka AI](docs/screenshots/cs/ai-menu.png) | ![Nastavení – AI s klíčem](docs/screenshots/cs/settings-ai.png) |
| **Nabídka AI** vedle Nástrojů | **Nastavení → AI** – Claude, OpenAI, Gemini nebo místní model |
| ![Nabídka Nástroje](docs/screenshots/cs/tools.png) | ![Porovnání složek](docs/screenshots/cs/compare.png) |
| **Nabídka Nástroje** | **Porovnání složek** – směr u každého souboru |
| ![Co zabírá místo](docs/screenshots/cs/space.png) | ![Hledání duplicit](docs/screenshots/cs/duplicates.png) |
| **Co zabírá místo** | **Hledání duplicit** podle obsahu |
| ![Informace o videu: délka, rozlišení, zvukové stopy, titulky](docs/screenshots/cs/info.png) | ![Poslat do TV nebo projektoru: seznam zařízení](docs/screenshots/cs/send-tv.png) |
| **Informace** o souboru (Alt+Enter), tady video | **Poslat do TV nebo projektoru** bez kabelu |
| ![Překlad titulků: cílový jazyk, tón a místní model](docs/screenshots/cs/translate.png) | ![Dokončený přepis řeči s textem, uloženým souborem a tlačítkem Zobrazit v panelu](docs/screenshots/cs/transcribe.png) |
| **Offline překlad** titulků a dokumentů | **Přepis řeči na text** přímo na vašem počítači |
| ![Složka z cloudu v levém panelu vedle místní zálohy](docs/screenshots/cs/cloud-pane.png) | ![Okno Funkce a doplňky se stavem každé skupiny funkcí](docs/screenshots/cs/features.png) |
| **Složka z cloudu v panelu,** kopírování oběma směry | **Funkce a doplňky:** co je připravené a co chybí |
| ![rscc ui – dva panely v terminálu](docs/screenshots/cs/terminal-panes.png) | ![příkazy rscc v terminálu](docs/screenshots/cs/terminal-commands.png) |
| **`rscc ui`** – dva panely v terminálu, i přes ssh | **`rscc`** ve skriptech a v cronu – kopírování a ověření kontrolními součty |

![Sériová konzole](docs/screenshots/cs/serial.png)

## Instalace

**macOS** (13 nebo novější) a **Linux** – jeden příkaz:

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

Na Ubuntu 24.04 a Linux Mint 22 (stejný základ) funguje jednořádkový příkaz také: tyto systémy nemají balíčky PySide6, takže se appka nainstaluje z tar.gz s vlastním prostředím Pythonu. Nové verze tam nechodí přes apt: appka je oznámí a otevře stránku vydání, nebo příkaz spusťte znovu.

Na Macu si můžete stáhnout i `RsyncCommander.zip` z [posledního vydání](https://github.com/Lacike007/rsync-commander/releases/latest).

**Linux** (Debian 13+, Ubuntu 25.04+, KDE neon – systémy s balíčky PySide6), repozitář apt, ruční kroky:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update && sudo apt install rsync-commander
```

**Windows** (10 nebo 11, 64bitový): stáhněte `rsync-commander-<verze>-windows-x64-setup.exe` ze
[stránky vydání](https://github.com/Lacike007/rsync-commander/releases/latest) a spusťte ho (nejsou třeba práva správce).

**Windows na ARM** (ARM64, např. notebooky se Snapdragonem): stáhněte místo toho `rsync-commander-<verze>-windows-arm64-setup.exe` – nativní verze (přenosná: `…-windows-arm64-portable.zip`, `…-windows-arm64-cli-portable.zip`). Přibalené rsync, ssh a bsdtar jsou programy pro x64, které Windows spouští emulovaně. Instalátor pro x64 funguje i na ARM.

**Přenosná verze** (Windows a Linux, bez instalace – i z USB klíče): rozbalte
`rsync-commander-<verze>-windows-x64-portable.zip` nebo `rsync-commander-<verze>-linux-x86_64-portable.tar.gz` a
spusťte `Rsync Commander.exe` nebo `./rsync-commander`. Nastavení, oblíbené a logy zůstávají ve složce `data` vedle ní,
ukládání hesel k serverům je ve výchozím stavu vypnuté a oblíbené na klíči fungují, i když klíč dostane jiné písmeno
disku. SmartScreen ve Windows při prvním spuštění varuje před nepodepsaným programem (Další informace → Přesto
spustit). Zip pro Mac běží odkudkoli už teď. Jen pro terminál (rscc i se dvěma panely, bez okna), menší: `…-windows-x64-cli-portable.zip` a `…-linux-x86_64-cli-portable.tar.gz`. Podrobnosti: `portable.txt` v archivu.

**AppImage** (Linux x86_64, jeden soubor, s vlastním Pythonem i Qt): `chmod +x rsync-commander-<verze>-linux-x86_64.AppImage && ./rsync-commander-<verze>-linux-x86_64.AppImage` – ze systému potřebuje rsync a ssh a FUSE (nebo `--appimage-extract-and-run`); viz [docs/INSTALL.md](docs/INSTALL.md#appimage-linux-x86_64).

Více: **[docs/INSTALL.md](docs/INSTALL.md)** – požadavky, jiné distribuce Linuxu, sestavení ze zdrojových kódů.

## Dokumentace

- [Návod](docs/HOWTO.md) – postupy krok za krokem
- [Všechny funkce](docs/FEATURES.md) – funkce, použití, dobré vědět
- [Podrobnosti o instalaci](docs/INSTALL.md) – požadavky, rsync, Linux, Windows
- [Zabezpečení](SECURITY.md) – jak aplikace chrání vaše data; nahlášení zranitelnosti
- [Vývoj](docs/DEVELOPMENT.md) – sestavení, testy, licence přibalených součástí
- `man rscc` – příkaz pro terminál

Dokumentace je zatím jen anglicky (slovenské verze existují a jsou odkazované z jednotlivých stránek).

## Licence a příspěvky

[MIT](LICENSE) – kód můžete volně používat, upravovat i šířit, stačí ponechat text licence.
Forky a pull requesty jsou vítány.

Instalátor pro Windows obsahuje rsync, OpenSSH a další programy pod GPL/LGPL z [MSYS2](https://www.msys2.org).
Jejich přesné zdrojové archivy jsou u každé verze zveřejněny v
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases) a úplný odpovídající
zdrojový kód je k dispozici i na vyžádání přes issue. Licence všech přibalených součástí a poznámky
o ochranných známkách: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#licenses-of-bundled-components-and-trademarks).

Máte nápad na vylepšení, nebo něco nefunguje?

- [Návrh nebo chyba](https://github.com/Lacike007/rsync-commander/issues/new/choose) – přes Issues
- [Otázka nebo připomínka](https://github.com/Lacike007/rsync-commander/discussions) – přes Discussions
- E-mail (není potřeba účet na GitHubu): <rsynccommander.relapse181@passmail.net>
