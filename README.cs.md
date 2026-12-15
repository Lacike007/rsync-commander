<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Dvoupanelový správce souborů (ve stylu Total Commanderu) postavený nad `rsync`, pro **macOS**
(s integrací do kontextové nabídky Finderu a průběhem v liště nabídek), **[Linux](#linux-kde-a-další-desktopy)**
a **[Windows](#windows)**.

**[English](README.md)** · **[Slovensky](README.sk.md)** · Čeština · **[Français](README.fr.md)** · **[Español](README.es.md)** · **[Polski](README.pl.md)**

**❓ [Příručka](docs/HOWTO.md)** (anglicky) – postupy krok za krokem: kopírování na externí disk,
bezpečné přesuny, zrcadlové zálohy, ověřování, SSH, oblíbené, řešení potíží. Stejná příručka
se otevře tlačítkem **?** v okně aplikace.

![Rsync Commander: dva panely, pět fotografií vybraných k záloze](docs/screenshots/en/main.png)
<sub>Linux (KDE), tmavý vzhled; okna na macOS a Windows mají stejné rozvržení.</sub>

**Novinky ve verzi 3.1:** **Přepsat a smazat** (s upřímnou radou pro každý disk), plnohodnotná dvoupanelová verze v terminálu
(`rscc ui`), **plánované přenosy a zálohy**, **ochrana síťových disků** (nic se nezapíše na místní disk, když
sdílení zmizí), více **AI** (Copilot, třídění složky, MCP) a Nastavení v šesti kartách.
[Poznámky k vydání](https://github.com/Lacike007/rsync-commander/releases/latest)

**Připravuje se v další verzi:** přenos **ze serveru na server**, **vymazání celého USB flash disku nebo paměťové karty**, 
**nabídka AI** s volbou „co s vybranými položkami“, **přepis řeči na text** s místním whisperem (správce modelů
v Nastavení → AI) a **seznamy v panelu** (Otevřít seznam souborů).

- kopírování, přesun, zrcadlení (`--delete`) a ověření kontrolními součty
- před přepsáním se zeptá: vypíše soubory, které v cíli už existují a liší se, s velikostmi na obou stranách
- omezení rychlosti, které lze měnit za běhu přenosu
- pozastavení, zrušení a obnovení přerušených přenosů
- průběh v okně (stavový řádek a sbalitelný panel s výstupem rsyncu), v okně Přenosy, v liště nabídek, na ikoně v Docku a volitelně v Terminálu
- vytváření, přejmenování a mazání složek přímo v panelech; upravitelné oblíbené
- **Přepsat a smazat** (`F8`): soubory se před odstraněním přepíšou – spolehlivé na USB flash discích, paměťových kartách a pevných discích; na SSD, souborových systémech copy-on-write, síťových discích a cloudových složkách aplikace upřímně řekne, že nic nezaručuje. Viz [Overwrite and Delete](docs/HOWTO.md#overwrite-and-delete)
- porovnání složek s náhledem: u každého souboru zvolíte, zda a kterým směrem se přenese
- uložené úlohy (např. pravidelná záloha jedním kliknutím), volitelná fronta přenosů
- schránka jako ve Finderu (`⌘C`, `⌘V`, `⌥⌘V`), přetahování mezi panely a z/do Finderu
- karty v panelech, historie zpět/vpřed, rychlý filtr, velikosti složek, hledání souborů, hromadné přejmenování, Terminál nebo SSH v otevřené složce
- rozhraní v angličtině, slovenštině, češtině, francouzštině, španělštině a polštině, přepínatelné za běhu
- otevírání souborů ve výchozích aplikacích, náhled mezerníkem (Quick Look), úpravy v editoru klávesou F4 – i soubory na serveru
- servery přes SSH: procházení přímo v panelu, nahrávání a stahování, soubory klíčů, hesla v macOS Keychain (Klíčence), import míst z FileZilly; síťová sdílení SMB/AFP/NFS
- **ze serveru na server:** server A v jednom panelu, server B v druhém, `F5` – rsync běží na A a posílá přímo na B (s připnutým klíčem hostitele B), nebo přes tento počítač, když A na B nedosáhne. Viz [Transfer from one server to another](docs/HOWTO.md#transfer-from-one-server-to-another)
- volitelně bez ikony v liště nabídek – jako běžná aplikace v Docku
- **Nástroje:** porovnání složek a souborů, hledání souborů a duplicit, hromadné přejmenování, změna data a atributů,
  kontrolní součty (SHA-256, SHA-1, MD5, SHA-512, CRC32), velikosti složek a co zabírá místo – i na serverech přes SSH
- **Plánované přenosy a zálohy:** za 10 minut, v daný čas, denně, ve zvolené dny v týdnu nebo každých N hodin;
  jedna aktuální kopie, staré verze uložené stranou, nebo datované snímky (pevné odkazy, ponechá posledních N); opakuje pokus,
  když server nebo disk není k dispozici, udržuje počítač vzhůru. Viz [Scheduled transfers](docs/HOWTO.md#scheduled-transfers-and-backups)
- **Pro síťová zařízení:** sériová konzole přes USB kabel a nahrávání/stahování přes TFTP (firmware, konfigurace)
- **Vymazání celého USB flash disku nebo paměťové karty:** každý sektor přepsán nulami, poté nový oddíl exFAT/FAT32; nabízejí se jen USB flash disky a karty, nikdy interní ani záložní disky (nabídka Nástroje; `rscc wipe-device`)
- **Seznamy v panelu:** výsledky hledání, duplicity, rozdíly z porovnání složek nebo textový seznam cest (nabídka Panel na macOS, Soubor na Linuxu a Windows → *Otevřít seznam souborů…*) zobrazené jako panel, ze kterého lze kopírovat, přesouvat nebo mazat
- **AI** (vlastní nabídka v liště nabídek): zeptejte se Claude, ChatGPT nebo Gemini na vybrané soubory, otevřete AI agenta (Claude Code, Gemini CLI, Codex)
  ve složce, nebo použijte vlastní klíč API pro odpovědi přímo v aplikaci – vč. „co s vybranými položkami“ (AI navrhne
  bezpečné kroky jako ZIP, PDF, nová složka; nic se nespustí, dokud je nezkontrolujete); přepis řeči na text s lokálně nainstalovaným whisperem (modely se stahují a spravují v Nastavení → AI → Přepis řeči); Claude Desktop a Claude Code mohou
  používat Rsync Commander jako nástroj přes MCP (`rscc mcp`: „zálohuj Dokumenty na server a ověř to“, „který přenos
  dnes selhal a proč?“)
- **V terminálu:** `rscc` (balíček `rsync-commander-cli` na linuxových serverech) – kopírování, přesun, zrcadlení a ověření ze
  skriptu nebo cronu, se stejným jádrem, oblíbenými a hesly jako okno, např. `rscc copy ~/Photos +backup`;
  `rscc rm` maže do Koše, natrvalo nebo s přepsáním; `rscc ui` otevře dva panely jako mc (fronta, archivy jako složky, porovnání, hromadné přejmenování, duplicity).
  Viz [Terminal and scripts](docs/HOWTO.md#terminal-and-scripts-rscc) a `man rscc`

| | |
|---|---|
| ![Nabídka Nástroje](docs/screenshots/en/tools.png) | ![Porovnání složek](docs/screenshots/en/compare.png) |
| **Nabídka Nástroje** | **Porovnání složek** – u každého souboru zvolíte směr |
| ![Co zabírá místo](docs/screenshots/en/space.png) | ![Hledání duplicit](docs/screenshots/en/duplicates.png) |
| **Co zabírá místo** | **Hledání duplicit** podle obsahu |
| ![rscc ui – dva panely v terminálu](docs/screenshots/en/terminal-panes.png) | ![příkazy rscc v terminálu](docs/screenshots/en/terminal-commands.png) |
| **`rscc ui`** – dva panely v terminálu, i přes ssh | **`rscc`** ve skriptech a cronu – kopírování a ověření kontrolními součty |

![Sériová konzole](docs/screenshots/en/serial.png)

## Požadavky

| Co | Potřeba | Poznámka |
|---|---|---|
| macOS | 13 nebo novější, Apple Silicon nebo Intel | |
| rsync na vašem Macu | **nic neinstalovat** – aplikace běží s `openrsync` vestavěným v macOS | omezené: průběh je jen odhad a cesty na serveru s mezerami či zvláštními znaky se odmítnou |
| rsync 3.1 nebo novější | **doporučeno** (`brew install rsync`) | aplikace nabídne instalaci při prvním spuštění, viz [Instalace rsyncu](#instalace-rsyncu) |
| Homebrew | jen pro instalaci novějšího rsyncu | tlačítko *Nainstalovat* ho nainstaluje také, pokud chybí |
| Archivy | **nic neinstalovat** – `tar` vestavěný v macOS čte zip, tar (gz, bz2, xz, zst), 7z, rar, cab, lha, cpio, xar, deb, rpm | `arj` a soubory 7z / rar, které tar nepřečte, potřebují 7-Zip (`brew install sevenzip`) |
| Volitelné nástroje | whisper.cpp a ffmpeg (přepis řeči), LibreOffice (dokumenty do PDF), 7-Zip | používají se jen když jsou nainstalované; **Pomocné nástroje…** je vypíše s příkazem k instalaci |
| Pro servery | přístup SSH na server a `rsync` nainstalovaný **na serveru** | velikosti složek, hledání a hromadné přejmenování používají také standardní `du`, `find`, `mv` a `stat` serveru |
| Pro sestavení ze zdrojů | Command Line Tools (`xcode-select --install`) | plný Xcode není potřeba |

Nic dalšího není potřeba – aplikace sama nic neinstaluje. **Pomocné nástroje…** v nabídce aplikace
(a v Nastavení) ukážou, které z těchto nástrojů jsou nainstalované a jak doplnit chybějící; při prvním spuštění
se otevřou samy, pokud chybí něco doporučeného.

## Instalace

### Jeden příkaz (macOS a Linux)

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

Na Macu stáhne aplikaci z nejnovějšího vydání, ověří její SHA-256 a vloží ji do
Aplikací (stažená přes curl nenese příznak karantény, takže se otevře bez blokování). Na
Linuxu s apt (Ubuntu, Debian, KDE neon, Mint) přidá podepsaný repozitář a nainstaluje balíček
– novější verze pak přicházejí se systémovými aktualizacemi. Na Fedoře, RHEL (dnf/yum), openSUSE (zypper) a Arch Linuxu
(pacman) nainstaluje závislosti správcem balíčků a aplikaci z tar.gz do
`~/.local` (spouštějte jako běžný uživatel; sudo se zeptá na heslo). Stažené soubory se ověřují podle
podepsaného manifestu vydání (Ed25519; veřejný klíč je uvnitř skriptu, ne ve vydání). K tomu je potřeba
OpenSSL 3 (na Macu `brew install openssl@3`) nebo python3; pokud není nalezen ani jeden, instalátor se zastaví
místo tichého pokračování – spusťte ho znovu s `RSC_GET_UNVERIFIED=1`, aby přijal samotný SHA-256
z vydání. Skript si klidně nejdřív přečtěte:
[`scripts/get.sh`](scripts/get.sh).

### Hotová aplikace

1. Stáhněte `RsyncCommander.zip` z [nejnovějšího vydání](https://github.com/Lacike007/rsync-commander/releases/latest)
   a rozbalte ho. Aplikace běží na Apple Silicon i Intel, macOS 13 nebo novější.
   Od verze 2.4 každé vydání uvádí v poznámkách kontrolní součet SHA-256 zipu
   (a jako `RsyncCommander.zip.sha256`); porovnejte ho s `shasum -a 256 RsyncCommander.zip`.
2. Přesuňte `Rsync Commander.app` do složky Aplikace. Některé dřívější verze se
   instalovaly pod jiným názvem aplikace; při aktualizaci tu starou kopii smažte.
   Nastavení, oblíbené, logy a uložená hesla se při prvním spuštění převezmou.
3. Aplikace není podepsaná certifikátem Apple, takže ji macOS při prvním spuštění zablokuje.
   Povolte ji v Systémová nastavení → Soukromí a zabezpečení → *Přesto otevřít*, nebo spusťte:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/Rsync Commander.app"
   ```
4. Spusťte ji. Položky kontextové nabídky Finderu se zaregistrují samy (případně až po
   `killall Finder`).

### Ze zdrojů

Potřebujete macOS 13 nebo novější a Command Line Tools (`xcode-select --install`). Plný Xcode
není potřeba.

```sh
git clone https://github.com/Lacike007/rsync-commander.git
cd rsync-commander
./scripts/build.sh install
```

Skript aplikaci sestaví, nainstaluje do `~/Applications/Rsync Commander.app`, zaregistruje
položky kontextové nabídky Finderu a spustí ji. macOS se zeptá na oprávnění při prvním přístupu
aplikace k chráněným složkám (Dokumenty, externí disky).

## Instalace rsyncu

macOS dodává jen `openrsync`, který neumí hlásit celkový průběh (`--info=progress2`). Aplikace
s ním funguje, ale procento je jen odhad podle počtu souborů a nezobrazí se zbývající
čas. Doporučuje se rsync 3.1 nebo novější.

**Jedním kliknutím:** pokud aplikace nenajde moderní rsync, při otevření okna nabídne tlačítko *Nainstalovat*.
Totéž je v nabídce ikony v liště (*Nainstalovat novější rsync…*). Otevře se okno
Terminálu a spustí instalaci – pokud chybí i Homebrew, nainstaluje se nejdřív
(zeptá se na heslo k Macu).

**Ručně:**

1. Nainstalujte [Homebrew](https://brew.sh), pokud ho nemáte:
   ```sh
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```
2. Nainstalujte rsync:
   ```sh
   brew install rsync
   ```
3. Vraťte se do aplikace – nový rsync najde sama (hledá v `/opt/homebrew/bin` a
   `/usr/local/bin`).

Pro rsync na vlastním místě:

```sh
defaults write local.rsynccommander rsyncPath /path/to/rsync
```

## Použití

Okno se otevře hned po spuštění aplikace; po zavření ho znovu otevřete z ikony v liště nabídek. Nebo z Finderu: vyberte soubory či složky → pravé tlačítko
→ **Služby** → *Rsync: Kopírovat do… / Přesunout do… / Zrcadlit do… / Ověřit vůči…*. Složka
s vybranými položkami se otevře v levém panelu.

**Aktivní panel** (ten, na který jste klikli naposled; jeho cesta je tučně) je zdroj, **druhý panel** je cíl. Šipka
na tlačítkách ukazuje směr.

| Akce | Co dělá |
| --- | --- |
| Kopírovat | zkopíruje vybrané položky do druhého panelu; v cíli nic nemaže |
| Přesunout | zkopíruje, pak smaže ze zdroje (při zapnutém ověřování až po jeho úspěchu) |
| Zrcadlit | udělá z cíle přesnou kopii zdroje – **smaže** tam soubory navíc |
| Ověřit | nic nekopíruje; porovná kontrolní součty a vypíše rozdíly |
| Nová složka | vytvoří složku v aktivním panelu (`a/b/c` vytvoří vnořené složky) |
| Přejmenovat | přejmenuje vybranou položku v aktivním panelu |
| Smazat | přesune vybrané položky do Koše nebo je smaže natrvalo, včetně složek |

Bez výběru pracují Zrcadlit a Ověřit s celými složkami: obsah aktivního panelu
proti obsahu druhého. S výběrem jen s vybranými položkami.

| Klávesa | |
| --- | --- |
| `Tab` | přepnout panel |
| `Enter`, dvojklik, `⌘O` | otevřít složku; otevřít soubor ve výchozí aplikaci |
| `Mezerník` nebo `⌘Y` | náhled Quick Look jako ve Finderu |
| `⌫`, nebo `Enter` na řádku `..` | o úroveň výš |
| `⌘[` / `⌘]` | předchozí / další složka (historie) |
| `⌘C`, `⌘V`, `⌥⌘V` | zkopírovat do schránky, vložit, přesunout sem |
| `⌘F` | filtrovat názvy v panelu (`Esc` filtr zruší) |
| `⌥⌘I` | spočítat velikosti složek |
| `⇧⌘.` | zobrazit nebo skrýt skryté soubory (také políčko *Skryté soubory*) |
| `⌘T`, `⌘W`, `⌃Tab` | nová karta, zavřít kartu, další karta |
| `⌘D` | porovnat složky v panelech |
| `⇧⌘F` | hledat soubory |
| `⇧⌘R` | hromadně přejmenovat výběr |
| `⌥⌘T` | Terminál (SSH na serveru) v otevřené složce |
| `⌘S` | uložit přenos jako úlohu |
| `F5` / `F6` | kopírovat / přesunout |
| `F4` | upravit soubor v editoru (i přímo na serveru) |
| `F2` nebo `⇧F6` | přejmenovat |
| `F7` nebo `⇧⌘N` | nová složka |
| `F8` nebo `⌘⌫` | smazat |
| `⌘R` | obnovit |
| psaní | skok na název |

Panel se obnoví sám, když jiná aplikace ve zobrazené složce něco uloží, přejmenuje nebo smaže
(například dokončené stahování); výběr i poloha posuvníku zůstanou. Funguje to
pro místní složky; panely zobrazující server nebo archiv se obnovují pomocí `⌘R`.

**Oblíbené:** pravé tlačítko na složce → *Přidat do oblíbených* nebo *Odebrat z oblíbených*; pokud
složka už mezi nimi je, nabídka to řekne. Pravé tlačítko na prázdném místě se týká složky
právě otevřené v panelu. Tlačítko se složkou vlevo od cesty otevře seznam
oblíbených, připojených svazků a posledních cílů; lze tam také obnovit výchozí seznam
a v *Upravit oblíbené…* změnit název, cestu a u serveru také jeho
adresu, uživatele, port a soubor klíče. Kontextová nabídka má také Přejmenovat, Smazat a Nová složka.

**Jazyk:** rozhraní je v angličtině, slovenštině, češtině, francouzštině, španělštině a polštině. Ve výchozím stavu sleduje jazyk
systému; přepnete ho v nabídce ikony v liště nabídek nebo v nabídce aplikace →
*Jazyk / Language*.

Pod panely jsou volby rsyncu: ověření po přenosu, zkušební běh, omezení rychlosti, archivní
režim, komprese, vzory vyloučení, vlastní argumenty a náhled příkazu.

Během přenosu ikona v liště nabídek ukazuje procenta a rychlost. Její nabídka umožňuje pozastavit
nebo zrušit každou úlohu, změnit její omezení rychlosti nebo otevřít okno Terminálu s průběhem.

### Dobré vědět

- **Změna omezení rychlosti během přenosu** ho přeruší a hned obnoví
  s novým omezením (rsync to jinak neumí). Díky `--partial` pokračuje v rozdělaném
  souboru.
- **Okno Terminálu je jen náhled logu.** Jeho zavření přenos nezastaví.
- **Ověření** hlásí, co v cíli chybí nebo se liší. Soubory navíc
  v cíli se zobrazí jen při zrcadlení.
- **Servery:** síťové tlačítko nad panelem se připojí k serveru přes SSH (nebo připojí
  sdílení SMB/AFP/NFS). Server můžete procházet, nahrávat na něj, stahovat z něj a mít ho
  v Oblíbených. Musí mít nainstalovaný rsync a povolovat přístup SSH – hosting jen
  s SFTP/FTP a bez shellu nefunguje. Postup je v
  [příručce](docs/HOWTO.md#connect-to-a-server-ssh--sftp).
- **Archivy** se otevírají jako složky (Enter nebo dvojklik na zip, tar.gz, 7z, rar …). Jsou
  jen pro čtení: procházet, otevírat soubory a kopírovat položky ven pomocí F5, přetažením nebo ⌘C/⌘V. Viz
  [příručka](docs/HOWTO.md#open-an-archive-like-a-folder).
- **Hledat soubory** (`⇧⌘F`) hledá podle názvu a volitelně i text uvnitř souborů.
- **Jazyky**: slovenština, angličtina, francouzština, španělština, čeština a polština (poslední čtyři přeložila AI).
- **AI** (`⌥⌘J`): vybrané soubory do Claude, ChatGPT nebo Gemini s hotovou nebo vlastní otázkou (bez klíče,
  aplikace sama nic neodesílá) a AI agent (Claude Code, Gemini CLI, Codex) v Terminálu ve složce; Nastavení → AI → Základ.
  S vlastním klíčem API (Claude, OpenAI, Gemini) nebo vlastním serverem (Ollama, LM Studio) AI odpovídá přímo v
  aplikaci a v Hromadném přejmenování navrhuje názvy souborů podle obsahu; ve výchozím stavu vypnuto, Nastavení → AI → AI s klíčem.
- **TFTP** (Nástroje): odeslat firmware nebo konfiguraci na switch, router apod., nebo z něj získat soubor.
- **Sériová konzole** (Nástroje): sama najde USB konzolový kabel i rychlost linky a otevře konzoli switche nebo routeru ve vašem terminálu (ve Windows PuTTY).
- **Datum a atributy** (`⌥⌘A`): datum změny (i podle EXIF fotografie), jen pro čtení, skrytý, spustitelný – hromadně.
- **Co zabírá místo** (`⌥⌘U`): největší položky složky, i na serveru; sestoupit hlouběji, ukázat v panelu, přesunout do Koše.
- **Hledat duplicity** (`⌥⇧⌘F`): soubory se shodným obsahem (SHA-256), označit kopie a přesunout je do Koše.
- **Porovnat soubory** (`⌥⌘D`): dva textové soubory řádek po řádku barevně, binární soubory bajt po bajtu.
- **Kontrolní součty** (`⌥⌘K`): SHA-256, SHA-1, MD5, SHA-512, CRC32, porovnání s kontrolním součtem ve schránce,
  ověření z `SHA256SUMS`, i na serverech; vyhledání souboru na VirusTotalu podle kontrolního součtu (soubor se nenahrává).
- **Přesun** také maže soubory `.DS_Store` ve zdroji (když je jejich vyloučení zapnuté), takže nezůstanou
  zdánlivě prázdné složky.
- Pokud se položky v nabídce Finderu nezobrazují: Systémová nastavení → Klávesnice → Klávesové
  zkratky → Služby → Soubory a složky, nebo spusťte `killall Finder`.
- Logy jsou v `~/Library/Logs/RsyncCommander/`.

## Bezpečnost

- **Verze v terminálu (`rscc`, `rscc ui`):** názvy souborů, cesty a zprávy ze serveru, archivu nebo jádra
  se zobrazují jako prostý text – řídicí znaky a znaky obracející směr textu (které by mohly způsobit, že
  `invoice\u202Efdp.exe` vypadá jako `invoiceexe.pdf`) se zapisují jako `\xNN` / `\uNNNN`, nikdy se nepředají terminálu
  a nikdy se neinterpretují jako značky Rich/Textual. V panelech se heslo ssh zadává v dialogu: `rscc --askpass`
  se k panelům připojuje přes 127.0.0.1 s náhodným jednorázovým tokenem, který znají jen procesy
  spuštěné panely; nic se neukládá na disk ani do terminálu. Při spuštění jako root `rscc` nečte ani nezapisuje kompilované soubory Pythonu.
- **Přepsat a smazat:** dialog mazání může soubor před smazáním přepsat náhodnými daty, aby
  ho běžné nástroje na obnovu nemohly vrátit. Funguje na USB flash discích, paměťových kartách a pevných discích (čtení čipů
  v laboratoři se u flash úplně vyloučit nedá). Nic nezaručuje na SSD, souborových systémech copy-on-write
  (APFS, btrfs, ZFS), snímcích, síťových discích a složkách synchronizovaných s cloudem a aplikace to řekne před
  zahájením. Pro takové disky raději od začátku používejte šifrování disku (FileVault, LUKS, BitLocker). Symbolické odkazy se
  nikdy nesledují a soubory na serverech se nikdy nedotkne. Lze to vypnout v Nastavení; `rscc rm --overwrite` dělá totéž v terminálu.
- **Vymazání celého USB flash disku nebo karty:** nabízejí se jen externí USB flash disky a paměťové karty do 2 TB – nikdy
  interní, systémový nebo záložní disk, oddíl, živé médium ani rotační disk. Těsně před zápisem aplikace
  zařízení znovu zkontroluje (sériové číslo, velikost, model, oddíly); potvrzujete malým součtem po zobrazení celého
  řádku zařízení a příkazová řádka (`--yes`) musí přesně pojmenovat, které zařízení se maže.
- **Ze serveru na server:** když se server A nemůže přihlásit na B, aplikace na A vytvoří klíč a jeho veřejnou část přidá do
  `authorized_keys` na B s volbou `restrict` (bez terminálu, bez přesměrování). Neomezuje, co lze na
  B spustit, proto ji používejte, jen když A důvěřujete stejně jako B – jinak přenášejte přes tento počítač. Klíč hostitele B se nikdy
  nepřijímá naslepo (A dostane klíč, který váš počítač už zná) a *Zrušit přístup mezi servery…* klíč odstraní.
- **Přepis řeči na text:** zvuk nikdy neopustí počítač. Modely se stahují jen z oficiálního zdroje whisper.cpp
  a před použitím se ověřují podle velikosti a SHA-256; smazat lze jen modely ve vlastní složce aplikace.
- **Uložená hesla k serverům:** `rscc` používá systémovou peněženku jen na počítači s grafickým prostředím. Přes ssh a na
  serveru bez grafického prostředí se heslo z peněženky nikdy nečte ani do ní neukládá – zadává se pokaždé a zapomene se.
  V **Nastavení** si každý uživatel může uložená hesla vypnout pro sebe; **pro celý počítač** je lze
  zakázat nebo znovu povolit jen s heslem správce (macOS se zeptá ve vlastním okně, Linux přes
  polkit, Windows přes UAC; na serveru `sudo rscc policy saved-passwords off`). Zapíše se tím
  `/etc/rsync-commander/policy.conf` (ve Windows `C:\ProgramData\Rsync Commander\policy.conf`, čitelný pro všechny,
  zapisovatelný jen správci) a platí pro `rscc`, okno aplikace i jeho jádro. Při vypnutí
  aplikace nabídne smazání už uložených hesel – jen z vaší vlastní peněženky; ostatní uživatelé počítače mají
  vlastní peněženky a mažou si je sami (dokud je to zakázáno, nepoužívají se). Klíče API pro AI se
  to netýká. Na serverech používejte klíče ssh.
- **Plánované zálohy:** úklid snímků maže jen složky pojmenované jako ty, které aplikace vytváří
  (`2026-12-12_1500`) a jen ty, které si sama zaznamenala; složka verzí (`_verzie`) a odkaz na snímek
  přijímají jen bezpečné relativní názvy, znovu ověřené jádrem. Duplicity se mažou až po novém ověření
  každého souboru (stejný soubor, nezměněný obsah, kopie zůstává). Hromadné přejmenování nikdy nepřepíše jiný
  soubor, ani když se mění jen velikost písmen.
- **Používejte rsync 3.1 nebo novější** (`brew install rsync`). Rsync vestavěný v macOS předává
  cestu na serveru shellu, takže název souboru se zvláštními znaky by se mohl spustit
  jako příkaz na serveru. S novějším rsyncem proto aplikace posílá názvy chráněné
  (`-s`) a s vestavěným rsyncem odmítá pracovat s cestami na serveru, které obsahují
  mezery nebo zvláštní znaky.
- **Hesla** k serverům se ukládají jen do macOS Keychain (Klíčenky) a jen pokud zaškrtnete
  políčko. Uložené heslo se použije jen pro přesnou výzvu, kterou ssh pro daný server sestaví; na
  jakoukoli jinou otázku serveru se aplikace vždy zeptá vás. Hesla klíčů (passphrase) aplikace nikdy
  neukládá.
- **Uložené heslo se vydá jen ssh, které aplikace sama spustila.** Pro každé
  připojení spuštěná aplikace vytvoří jednorázový klíč platný dvě minuty, který
  heslo vydá jednou. Spuštění binárky aplikace s `--askpass` odjinud
  z Keychain nic nezíská. (Žádná aplikace se nemůže plně bránit jinému programu, který už
  běží pod vaším účtem: takový program může například podstrčit aplikaci vlastní ssh přes
  `-e` v Extra options nebo `ProxyCommand` v `~/.ssh/config` a to ssh je pak
  vlastní ssh aplikace. Pokud vás to znepokojuje, zapněte níže uvedené potvrzení Touch ID nebo použijte klíč.)
- **O heslo se smí zeptat jen ssh, které aplikace sama spustila**: aplikace kontroluje, že
  se ptající proces je její potomek, takže klíč zkopírovaný z jiného procesu je k ničemu.
  V Nastavení lze také vyžadovat **Touch ID nebo heslo k Macu** před každým použitím
  uloženého hesla. Nejbezpečnější způsob přihlášení je stále klíč SSH místo hesla.
- **Klíč hostitele serveru** se ověřuje jako u čistého ssh; u neznámého serveru se aplikace zeptá.
- **Klíče API pro AI** (Nastavení → AI → AI s klíčem) se ukládají do Klíčenky (Linux: systémový správce klíčů přes
  `secret-tool`, Windows: Správce pověření), nikdy do souboru nastavení. Soubory jdou službě AI
  až po kliknutí na Odeslat a okno předem ukáže, které soubory kam jdou. Vlastní server AI musí
  být `https://`; prosté `http://` se přijímá jen pro tento počítač a adresy privátní sítě, takže
  ani klíč, ani soubory necestují nešifrovaně přes internet. Názvy navržené AI se
  zobrazí jen v tabulce Hromadného přejmenování a projdou jeho obvyklými kontrolami (žádné lomítko, žádná kolize
  s existujícími názvy).
- **Název serveru musí být obyčejný název**: písmena, číslice, tečky, spojovníky, volitelně
  `user@`. Adresa začínající spojovníkem se odmítá všude (pole cesty, okno
  Připojit, oblíbené, import z FileZilly, uložené úlohy), protože by ji ssh četlo jako volbu.
- **Cesta k souboru klíče nesmí obsahovat uvozovky, apostrofy ani zpětná lomítka.** Taková cesta se
  nikdy neuloží ani nepoužije, ať pochází odkudkoli (formulář, import oblíbených, FileZilla),
  protože by se v příkazu ssh mohla změnit na jinou volbu ssh.
- **Sdílená spojení SSH**, která aplikace otevřela, se při ukončení zavřou. Dočasné skripty a
  seznamy v soukromé dočasné složce se po použití odstraní.
- **Aplikace je sestavena s hardened runtime**, takže jiný program do ní nemůže načíst vlastní
  knihovnu, aby četl její položky v Keychain.
- **Cesty ze schránky a z přetažení** se přijímají jen pokud jsou to řádné
  cesty k souborům nebo adresy `user@server:path` a rsyncu se předávají za oddělovačem `--`.
  Jiná aplikace tak nemůže přes schránku podstrčit „cestu“,
  kterou by rsync přečetl jako volbu.
- **Velikosti složek, hledání a hromadné přejmenování na serveru** spouštějí na serveru příkazy `du`, `find` a
  `mv` přes SSH pod vaším účtem. Hromadné přejmenování změní názvy hned po
  potvrzení a nelze ho vrátit.
- **Úprava souboru na serveru (F4)** přepíše soubor hned po uložení v
  editoru, bez ptaní.
- **Archivy se jen čtou.** Výpis a rozbalování spouštějí systémový `tar` (nebo 7-Zip, pokud je
  nainstalován); do archivu se nic nezapisuje. Položky, které otevřete nebo zkopírujete ven, se nejdřív rozbalí
  do vaší soukromé dočasné složky a při ukončení aplikace se odstraní. Položky, jejichž cesta
  obsahuje `..`, se nezobrazují a nelze je rozbalit. Soubory rozbalené ze stažené
  archivu si ponechávají jeho značku karantény, takže macOS před otevřením varuje stejně, jako by to udělal
  po rozbalení ve Finderu; pokud značku nelze nastavit, rozbalení selže. Kopie pořízené
  pomocí F5 si značku také ponechají, když je nainstalován novější rsync (rsync vestavěný v macOS
  ji přenést neumí). Symbolický odkaz uvnitř archivu se nikdy neotevře, jen se zkopíruje jako odkaz.
- **Soubor exportu oblíbených** je zašifrován zvoleným heslem (AES-256-GCM,
  klíč odvozený pomocí scrypt, N = 2^17, r = 8, p = 1, což vyžaduje 128 MB paměti na každý pokus;
  soubory ze starších verzí, vytvořené pomocí PBKDF2-HMAC-SHA256, lze stále importovat,
  ale starší verze nové soubory přečíst nedokážou); bez hesla nelze nic uvnitř přečíst a změněný soubor se
  odmítne. Hesla k serverům se zahrnou jen pokud zaškrtnete políčko. Síla odpovídá síle
  hesla: 6místný kód zastaví náhodného čtenáře, ne někoho, kdo zkusí všechny kódy, proto
  aplikace varuje, když heslo vypadá slabě (stále ho můžete použít). Při importu se každá položka kontroluje jako jakýkoli vnější vstup
  (názvy serverů, cesty, porty, cesty ke klíčům) a nic, co už máte, se nepřepíše.
- **Hledání v obsahu souborů na serveru** tam spouští `grep` přes SSH pod vaším účtem.
- **Vytvořit PDF z dokumentů** spouští LibreOffice s nastavením, které dokumentu brání
  v přístupu k síti: žádné obrázky ani propojené soubory z webu či síťového sdílení, žádné aktualizace
  odkazů, žádná makra. Takový požadavek by autorovi prozradil, že a odkud jste dokument otevřeli.
  PDF používá kopie uložené uvnitř dokumentu. S Microsoft Office ve Windows
  jsou makra a aktualizace odkazů vypnuté, ale Word může stále načíst šablonu, na kterou dokument odkazuje na
  síťovém sdílení; dokumenty od neznámých odesílatelů tam převádějte pomocí LibreOffice.
- **Stahování ze serveru bez rsyncu** (přes SSH a `tar`) se nejdřív rozbalí do skryté složky
  uvnitř cíle a na místo přesune jen položky, o které jste požádali. Server
  nemůže podstrčit jiné soubory (například `.zshrc`, když stahujete do domovské složky)
  a nemůže změnit oprávnění cílové složky.
- **Hromadné přejmenování na serveru** nikdy nepřepíše existující položku, ani skrytou, která
  není v seznamu vidět; zastaví se u prvního již obsazeného názvu.
- **Název souboru s zalomením řádku na serveru** se zobrazí s `\#012` místo zalomení; nikdy
  se nemůže změnit na druhou, vymyšlenou položku v seznamu.
- **Jediné spojení s čímkoli jiným než vašimi servery je kontrola aktualizací.** Při spuštění,
  nejvýše jednou denně, se aplikace zeptá veřejného API GitHubu na číslo nejnovějšího vydání
  (`api.github.com`, bez účtu, bez identifikátorů; GitHub vidí vaši IP adresu jako při jakékoli
  návštěvě stránky). Na macOS a Linuxu nic nestahuje ani neinstaluje – jen nabídne otevření
  stránky vydání (Windows umí aktualizaci na požádání nainstalovat, viz [Windows](#windows)).
  Vypněte to v Nastavení („Jednou denně zkontrolovat, zda vyšla nová verze“); **Zkontrolovat
  aktualizace…** pak stále funguje na požádání.
- **Komprimovat do ZIP / 7z / tar.gz** do archivu neukládá název vašeho účtu ani skupiny,
  ani rozšířené atributy macOS (například adresu, odkud byl soubor stažen). Archiv
  se nejdřív zapíše do skryté složky a pak dostane volný název bez přepsání
  čehokoli, takže odkaz podstrčený pod tímto názvem ve sdílené složce ho nemůže přesměrovat.
- **Aplikace není podepsaná** certifikátem Apple. Pokud nechcete spouštět
  stažený binární soubor, sestavte ji ze zdrojů.

Bezpečnostní problémy prosím hlaste přes
[Issues](https://github.com/Lacike007/rsync-commander/issues/new/choose).

## Vývoj

```sh
./scripts/build.sh            # builds build/Rsync Commander.app
./scripts/build.sh install    # + installs, registers the services and launches
./scripts/build.sh package    # universal app (arm64 + x86_64) zipped to build/RsyncCommander.zip
swift scripts/make_icon.swift # regenerates Resources/AppIcon.icns
./scripts/test.sh             # headless tests: self-tests and real local transfers with each rsync found
```

Stejné testy běží na GitHub Actions při každém pushi a pull requestu (`.github/workflows/test.yml`).

Jádro lze spustit i bez UI:

```sh
.build/release/RsyncCommander --headless copy /destination /source --bw 10
.build/release/RsyncCommander -forceSystemRsync YES --headless verify /destination /source
.build/release/RsyncCommander -language en --headless copy /destination /source
```

| Soubor | Obsah |
| --- | --- |
| `RsyncCommand.swift` | hledání rsyncu a sestavování jeho argumentů |
| `RsyncJob.swift` | běh úlohy po fázích (přenos, ověření, odstranění zdroje), čtení průběhu |
| `CommanderWindow.swift`, `FilePane.swift` | dvoupanelové okno |
| `OptionsView.swift` | volby pod panely (SwiftUI) |
| `AppDelegate.swift` | ikona v liště nabídek, Dock, služby Finderu, oznámení |
| `Remote.swift` | SSH: sdílené spojení, soubory klíčů, výpis složek na serveru |
| `Keychain.swift`, `FileZillaImport.swift` | hesla v Keychain a dialog hesla, import z FileZilly |
| `LogPane.swift`, `TransfersWindow.swift`, `SettingsWindow.swift` | výstup rsyncu v okně, okno přenosů, nastavení |
| `RsyncInstaller.swift` | pomocník instalace rsyncu |
| `Localization.swift`, `Translations.swift` | přepínání jazyka a anglické překlady |

Zdrojové řetězce jsou slovenské; `L("…")` hledá anglický text v `Translations.swift`, který je
generovaný. Po přidání nebo změně textu UI spusťte `python3 scripts/l10n/wrap.py`: zabalí nové
slovenské řetězce do `L()` a vypíše ty, kterým ještě chybí angličtina; doplňte je do
`scripts/l10n/en.py` a spusťte ho znovu.

Kód se záměrně vyhýbá makrům SwiftUI (`@State` atd.), která bez
plného Xcode nejsou dostupná.

## Linux (KDE a další desktopy)

Na Linuxu je Rsync Commander **okno Qt** (`linux/rsync_commander.py`, PySide6) nad stejným
jádrem jako na macOS: zdroje Swiftu se tam sestaví bez okna a zajišťují výpis,
archivy, přenosy a kontrolu přepsání; okno je řídí. Testováno na KDE neon
24.04 (Plasma).

### Instalace z repozitáře apt (Ubuntu, Debian, KDE neon, Mint)

Nejsnazší je přidat repozitář Rsync Commander
[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander) – čtyři příkazy v terminálu:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update
sudo apt install rsync-commander
```

První dva příkazy stáhnou veřejný klíč, kterým jsou balíčky podepsané, a přidají zdroj do
`/etc/apt/sources.list.d`. Rsync Commander se pak objeví v nabídce aplikací a v Discoveru a nové
verze přicházejí s běžnými systémovými aktualizacemi (Discover, `sudo apt upgrade`). Když aplikace najde novou
verzi (Nápověda → Zkontrolovat aktualizace), **Aktualizovat nyní** ji nainstaluje přes apt přímo z okna
(systém se zeptá na heslo; aktualizuje se jen Rsync Commander) a aplikaci restartuje. Při instalaci z tar.gz
aplikace jen otevře stránku vydání.
Doporučené nástroje se nainstalují s ním (archivy, hesla v peněžence, síťová sdílení, fotografie HEIC –
`libheif-examples`, spojování PDF – `poppler-utils`). Pokud některý chybí, aplikace nabídne jeho instalaci
při první potřebě (systém se zeptá na heslo) a Nápověda → Pomocné nástroje… má tlačítko
**Nainstalovat chybějící**.
Otisk klíče: `7F31 5B66 7CEB C34F 2885  D116 7FFC 8235 A573 62CD`.

**Bez terminálu:** stáhněte `rsync-commander-cli_<version>_amd64.deb` a `rsync-commander_<version>_all.deb`
ze [stránky vydání](https://github.com/Lacike007/rsync-commander/releases/latest) a otevřete je v tomto pořadí
(Discover, nebo oba najednou: `sudo apt install ./rsync-commander*.deb`). První je jádro s
terminálovým příkazem `rscc`, druhý okno. Balíčky přidají stejný repozitář samy
(jako Chrome), takže pozdější aktualizace přicházejí přes Discover.

**Odinstalace:** `sudo apt remove rsync-commander rsync-commander-cli`; repozitář odstraníte pomocí
`sudo rm /etc/apt/sources.list.d/rsync-commander.sources /usr/share/keyrings/rsync-commander.gpg`.

Vyžaduje glibc 2.38 nebo novější (Ubuntu 24.04+, Debian 13+, Mint 22+) a procesor x86_64.
Pro jiné distribuce (Fedora, Arch…) je na stránce vydání `rsync-commander-<version>-linux-x86_64.tar.gz`:
rozbalte ho a spusťte `./install.sh` (bez sudo; `./install.sh --venv`, pokud distribuce nemá PySide6).

### Sestavení ze zdrojů

```sh
git clone https://github.com/Lacike007/rsync-commander.git && cd rsync-commander
./scripts/linux/install-deps.sh --all     # apt packages for running, the window and building (asks first)
./scripts/linux/install-swift.sh          # Swift into your home folder, no sudo
./scripts/linux/build.sh                  # builds build/linux/rsynccommander
./scripts/linux/install.sh                # ~/.local/bin/rsync-commander + an entry in the application menu
./scripts/test.sh                         # the tests, including a click-through of the window
```

`./scripts/linux/install-deps.sh --check` jen vypíše, co chybí,
`./scripts/linux/build.sh --docker` sestaví bez Swiftu na hostiteli a
`./scripts/linux/install.sh --uninstall` ho zase odstraní. Každý běh testů na GitHub Actions
také nahraje sestavené jádro jako artefakt `rsynccommander-linux`.

Okno je rozvržené jako to na macOS:

- dva panely s kartami, historií, oblíbenými, servery, disky a filtrem; rychlý náhled mezerníkem
- kopírování, přesun, zrcadlení, ověření a porovnání složek, otázka při přepsání, volby přenosu s
  náhledem příkazu rsync
- přenosy souběžně nebo ve frontě, okno Přenosy s omezením rychlosti pro každou úlohu, uložené úlohy
- archivy jako složky, přetahování mezi panely a do Dolphinu, schránka, koš s vyprázdněním
- úpravy souborů na serveru, hledání souborů, hromadné přejmenování, velikosti složek
- rychlé akce: komprese do ZIP, 7z nebo tar.gz, převod obrázků s kvalitou a velikostí, PDF, otočení, rozpoznání textu (OCR, na tomto počítači), přenosy přes SSH na server bez rsyncu
- dialog připojení (SSH s portem a klíčem; SMB, AFP a NFS přes `gio`), import z FileZilly
- přenos ze serveru na server, seznamy v panelu, nabídka AI a přepis řeči (whisper.cpp)
- oblíbené s barvami a ikonami, export a import `.rscfav` (stejný soubor jako na macOS)
- hesla k serverům v systémové peněžence (KWallet, GNOME Keyring přes `secret-tool`)
- nastavení: jazyk, světlý a tmavý vzhled, motivy panelů, editor, kontrola aktualizací
- ikona v oznamovací oblasti s průběhem přenosu; při prvním spuštění se aplikace zeptá, zda má po zavření okna běžet dál (ikona v oznamovací oblasti bývá skrytá nebo chybí)

Vymazání celého flash disku vyžaduje `udisks2`, `exfatprogs` a `dosfstools` (deb je doporučuje; aplikace nabídne jejich instalaci, když chybí), přepis řeči vyžaduje `whisper.cpp` a `ffmpeg` (volitelné, nejsou přibalené).

Oproti macOS chybí jen potvrzení uloženého hesla otiskem prstu. Kontrola
aktualizací funguje jako na macOS: nejvýše jednou denně jeden anonymní požadavek na GitHub; lze ji vypnout
v Nastavení. Nastavení jsou v `~/.config/rsync-commander`, logy v `~/.local/state/rsynccommander/logs`.

**Pro správce:** `./scripts/linux/package.sh` sestaví `.deb` a `.tar.gz` do `dist/`
(GitHub Actions je také nahraje jako artefakt `rsync-commander-linux-packages`) a
`./scripts/linux/apt-repo.sh --publish` sestaví a publikuje repozitář apt (podpisový klíč je v
`~/.config/rsync-commander-release/gnupg`).

## Windows

Na Windows je Rsync Commander stejné okno Qt jako na Linuxu, nad stejným jádrem. rsync, ssh
a bsdtar jsou přibalené (z [MSYS2](https://www.msys2.org); jejich licence se instalují do
`engine\tools\share\licenses`), takže nic dalšího není potřeba instalovat. Windows 10 nebo 11, 64bitové.

**Instalace:** stáhněte `rsync-commander-<version>-windows-x64-setup.exe` ze
[stránky vydání](https://github.com/Lacike007/rsync-commander/releases/latest) a spusťte ho. Instaluje
se pro aktuálního uživatele, bez práv správce, a přidá Rsync Commander do nabídky Start.
Odinstalujete ho v Nastavení → Aplikace.

Instalátor není podepsaný kódem, takže Windows SmartScreen při prvním spuštění zobrazí *„Windows ochránil váš počítač“*:
klikněte na **Další informace → Přesto spustit**. Soubor můžete nejdřív porovnat s kontrolním součtem SHA-256
v poznámkách k vydání (`certutil -hashfile <file> SHA256`).

Dobré vědět na Windows:

- Hesla k serverům se ukládají do Správce pověření Windows.
- Každý příkaz na serveru otevírá vlastní spojení SSH (přibalené ssh neumí jedno sdílet).
  S heslem, které není uložené, se zadává pokaždé – uložení nebo použití klíče tomu předejde.
- Zrušení přenosu může v cílové složce zanechat dočasný soubor (`.name.XXXXXX`).
- Fotografie HEIC čte samotné Windows pomocí **Rozšíření obrazu HEIF** (zdarma) a **Rozšíření
  videa HEVC** (může být placené) z Microsoft Store; instalátor je na poslední stránce nabídne, když
  chybí. Převod HEIC na JPEG, PNG nebo PDF funguje; Windows neumí HEIC ukládat, takže otočení
  fotografie HEIC ani uložení jako HEIC tam není dostupné.
- Vymazání celého USB flash disku nebo karty jednou požádá o práva správce (UAC), než začne zápis.
- Přepis řeči a `ffmpeg` jsou volitelné a nejsou přibalené; **Nápověda → Pomocné nástroje…** ukáže, jak je doplnit.
- Aktualizace: **Nápověda → Zkontrolovat aktualizace… → Aktualizovat nyní** stáhne nový instalátor, ověří jeho podpis, nainstaluje ho a
  restartuje aplikaci (od verze 2.7.2; starší verze se aktualizují ručním spuštěním nového instalátoru).

## Licence a přispívání

[MIT](LICENSE) – kód můžete volně používat, upravovat a šířit; jen ponechte text licence.
Forky a pull requesty jsou vítány.

Ikony oblíbených v `Resources/Emoji` jsou [Fluent Emoji](https://github.com/microsoft/fluentui-emoji)
od Microsoftu, použité pod licencí MIT (text v `Resources/Emoji/LICENSE`);
`scripts/fetch_emoji.py` je stáhne znovu.

Linuxové jádro (deb a tar.gz) je sestaveno se standardní knihovnou Swift, Foundation a ICU
přilinkovanými; jejich licence (Apache-2.0 s Runtime Library Exception, Unicode License v3) se instalují vedle
aplikace (`/usr/share/doc/rsync-commander`, nebo `licenses` v tar.gz).

Instalátor pro Windows obsahuje také samostatné programy a knihovny pod vlastními licencemi:
Python (PSF), Qt, PySide6 a Shiboken6 (LGPL-3.0), cryptography s OpenSSL (Apache-2.0), pypdf (BSD),
zavaděč PyInstaller (GPL-2.0 s výjimkou pro zavaděč), běhové prostředí Swift a Foundation
(Apache-2.0) s ICU (Unicode License v3), libxml2 (MIT), libcurl (licence curl) a zlib,
běhové prostředí Microsoft Visual C++ a z [MSYS2](https://www.msys2.org) rsync, OpenSSH (ssh, ssh-keygen),
bsdtar, bash (`sh.exe`), coreutils (`rm.exe`) a msys2-runtime s jejich knihovnami (rsync, bash,
coreutils a msys2-runtime jsou GPL-3.0; libiconv, libintl, libidn2 a gcc-libs jsou (L)GPL). Instalovaná
složka uvádí každý z nich s verzí, textem licence a adresou jeho zdrojového kódu
(`THIRD-PARTY-NOTICES.txt`, `licenses`, `engine\tools\VERSIONS.txt`). Přesné zdrojové archivy MSYS2
přibalených balíčků se publikují pro každou verzi v
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases), s odkazem z každého
vydání (a publikují se na [repo.msys2.org](https://repo.msys2.org/msys/sources/)); nejméně
tři roky po posledním šíření verze je úplný odpovídající zdrojový kód těchto
komponent GPL/LGPL také k dispozici na požádání přes issue, nejvýše za cenu jeho
poskytnutí. Neobsahuje žádný kodek HEVC: fotografie HEIC čte vlastní rozšíření Windows. Každé sestavení bere nejnovější rsync a
OpenSSH z MSYS2 a týdenní kontrola na GitHubu vyhledává nové CVE pro verze v nejnovějším
vydání a otevře issue, když se nějaké týká; oprava se k uživatelům Windows dostane s příštím vydáním
přes aktualizaci jedním kliknutím.

Nástroje, které aplikace jen spouští, když jsou nainstalované (Homebrew rsync, 7-Zip, LibreOffice, heif-convert,
pdfunite, tesseract, nástroje pro porovnání jako VS Code, Meld, KDiff3 nebo WinMerge, AI agenti Claude Code, Gemini CLI a
Codex), nejsou součástí aplikace a mají vlastní licence; **Nápověda → Pomocné nástroje** vypisuje každý s jeho
účelem. Funkce AI bez klíče jen otevírají webové stránky Claude, ChatGPT a Gemini a okno kontrolních součtů
jen stránku VirusTotal – aplikace jim sama nic neodesílá. API Anthropic, OpenAI a Google
se volají jen po zadání vlastního klíče v Nastavení → AI → AI s klíčem a jen po kliknutí na Odeslat;
platí podmínky dané služby.
Claude, Anthropic, ChatGPT, OpenAI, Gemini, Google, Ollama, LM Studio, VirusTotal, Total Commander, Norton Commander, FileZilla, PuTTY, macOS, Finder, Windows a další názvy jsou ochranné známky svých vlastníků a uvádějí se jen k popisu toho, s čím aplikace pracuje nebo čemu se podobá; Rsync Commander
s nimi není nijak spojen.

Máte nápad nebo jste našli problém?

- [Návrh nebo chyba](https://github.com/Lacike007/rsync-commander/issues/new/choose) – přes Issues
- [Dotaz nebo komentář](https://github.com/Lacike007/rsync-commander/discussions) – přes Discussions
