<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Dvojpanelový správca súborov postavený nad `rsync`, pre **macOS** (s napojením na kontextové
menu Findera a priebehom v menu lište), **[Linux](#linux-kde-a-iné-prostredia)** a **[Windows](#windows)**.

**[English](README.md)** · Slovensky · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · **[Español](README.es.md)** · **[Polski](README.pl.md)**

**❓ [Návod](docs/HOWTO.sk.md)** – postupy krok za krokom: kopírovanie na externý disk,
bezpečný presun, záloha zrkadlením, overenie, SSH, obľúbené, riešenie problémov. Ten istý
návod otvára tlačidlo **?** v okne appky.

![Rsync Commander: dva panely, päť fotiek označených na zálohu](docs/screenshots/sk/main.png)
<sub>Linux (KDE), tmavý vzhľad; okno na macOS a Windowse má rovnaké rozloženie.</sub>

**Novinky v 3.1:** **Prepísať a zmazať** (s úprimnou radou podľa druhu disku), úplná dvojpanelová verzia v termináli
(`rscc ui`), **naplánované prenosy a zálohy**, **ochrana sieťových diskov** (nič sa neuloží na lokálny disk, keď
zdieľanie zmizne), viac **AI** (Copilot, usporiadanie priečinka, MCP) a Nastavenia v šiestich kartách.
[Poznámky k vydaniu](https://github.com/Lacike007/rsync-commander/releases/latest)

**Pripravované v ďalšej verzii:** prenos **zo servera na server**, **vymazanie celého USB kľúča alebo karty**,
**ponuka AI** s „čo s označenými“, **prepis reči na text** cez lokálny whisper (správca modelov v Nastaveniach → AI)
a **zoznamy v paneli** (Otvoriť zoznam súborov).

- kopírovanie, presun, zrkadlenie (`--delete`) a overenie kontrolnými súčtami
- pred prepísaním sa opýta: ukáže súbory, ktoré v cieli už sú a líšia sa, s veľkosťami na oboch stranách
- limit rýchlosti, ktorý sa dá meniť aj počas prenosu
- pozastavenie, zrušenie a naviazanie na prerušený prenos
- priebeh v okne (stavový riadok a rozbaliteľný výpis rsyncu), v okne Prenosy, v menu lište, na ikone v Docku a voliteľne v Termináli
- vytváranie, premenovanie a mazanie priečinkov priamo v paneloch, upraviteľné obľúbené priečinky
- **Prepísať a zmazať** (`F8`): súbory sa pred odstránením prepíšu – spoľahlivé na USB kľúčoch, pamäťových kartách a pevných diskoch; na SSD, súborových systémoch s kopírovaním pri zápise, sieťových diskoch a cloudových priečinkoch appka úprimne povie, že nezaručuje nič. Pozri [Prepísať a zmazať](docs/HOWTO.sk.md#prepísať-a-zmazať)
- porovnanie priečinkov s náhľadom: pri každom súbore si zvolíte, či a ktorým smerom sa prenesie
- uložené úlohy (napr. pravidelná záloha na jeden klik), voliteľná fronta prenosov
- schránka ako vo Finderi (`⌘C`, `⌘V`, `⌥⌘V`), ťahanie myšou medzi panelmi aj z/do Findera
- karty v paneloch, história späť/vpred, rýchly filter, veľkosť priečinkov, hľadanie súborov, hromadné premenovanie, Terminál alebo SSH v otvorenom priečinku
- rozhranie v slovenčine, angličtine, češtine, francúzštine, španielčine a poľštine, prepínateľné za behu
- svetlý a tmavý vzhľad, alebo podľa systému; téma Norton / Volkov Commander (modré panely, žlté hlavičky, dvojitý rámik) a vlastné farby
- otváranie súborov v predvolených aplikáciách, náhľad medzerníkom (Quick Look), úprava v editore cez F4 – aj súborov na serveri
- servery cez SSH: prehliadanie priamo v paneli, nahrávanie aj sťahovanie, kľúčové súbory, heslá v Kľúčenke macOS, import miest z FileZilly; sieťové disky SMB/AFP/NFS
- **zo servera na server:** v jednom paneli server A, v druhom server B, `F5` – rsync beží na A a posiela priamo na B (s pripnutým kľúčom servera B), alebo cez tento počítač, keď A na B nedosiahne. Pozri [Preniesť zo servera na iný server](docs/HOWTO.sk.md#preniesť-zo-servera-na-iný-server)
- voliteľne bez ikony v menu lište – ako bežná appka v Docku
- **Nástroje:** porovnanie priečinkov aj súborov, hľadanie súborov a duplicít, hromadné premenovanie, zmena
  dátumu a atribútov, kontrolné súčty (SHA-256, SHA-1, MD5, SHA-512, CRC32), veľkosť priečinkov a čo zaberá
  miesto – aj na serveroch cez SSH
- **Naplánované prenosy a zálohy:** o 10 minút, v čase, každý deň, vo vybrané dni alebo každých N hodín;
  jedna aktuálna kópia, staré verzie bokom alebo snímky s dátumom (pevné odkazy, posledných N); pri nedostupnom
  serveri či disku to skúsi znova, počítač nezaspí. Pozri [Naplánované prenosy](docs/HOWTO.sk.md#naplánované-prenosy-a-zálohy)
- **Pre sieťové zariadenia:** sériová konzola cez USB kábel a TFTP na nahratie či stiahnutie (firmvér, konfigurácie)
- **Vymazať celý USB kľúč alebo kartu:** prepíše sa každý sektor nulami a potom sa vytvorí nový oddiel exFAT/FAT32; ponúkajú sa len USB kľúče a karty, nikdy interné ani zálohové disky (menu Nástroje; `rscc wipe-device`)
- **Zoznamy v paneli:** výsledky hľadania, duplicity, rozdiely z porovnania priečinkov alebo textový zoznam ciest (menu Panel na macOS, Súbor na Linuxe a Windowse → *Otvoriť zoznam súborov…*) ako panel, z ktorého sa dá kopírovať, presúvať či mazať
- **AI** (vlastné menu v hornej lište): otázky k označeným súborom pre Claude, ChatGPT alebo Gemini, AI agent (Claude Code, Gemini CLI,
  Codex) v priečinku, alebo vlastný kľúč API a odpovede priamo v appke – aj „čo s označenými“ (AI navrhne bezpečné
  kroky ako ZIP, PDF, nový priečinok; nič sa nespustí, kým to neskontrolujete); prepis reči na text cez lokálne nainštalovaný whisper (modely sa sťahujú a spravujú v Nastaveniach → AI → Prepis reči); Claude Desktop a Claude Code môžu
  Rsync Commander používať ako nástroj cez MCP (`rscc mcp`: „zálohuj Dokumenty na server a over to“, „ktorý prenos
  dnes zlyhal a prečo?“)
- **V termináli:** `rscc` (na Linuxových serveroch balík `rsync-commander-cli`) – kopírovanie, presun, zrkadlenie a
  overenie zo skriptu alebo z cronu, s tým istým jadrom, obľúbenými položkami a heslami ako okno, napr.
  `rscc copy ~/Foto +zaloha`; `rscc rm` maže do Koša, natrvalo alebo s prepísaním; `rscc ui` otvorí dva panely ako v mc (fronta, archívy ako priečinky, porovnanie, hromadné premenovanie, duplikáty). Pozri [Terminál a skripty](docs/HOWTO.sk.md#terminál-a-skripty-rscc) a `man rscc`

| | |
|---|---|
| ![Ponuka Nástroje](docs/screenshots/sk/tools.png) | ![Porovnanie priečinkov](docs/screenshots/sk/compare.png) |
| **Ponuka Nástroje** | **Porovnanie priečinkov** – smer pri každom súbore |
| ![Čo zaberá miesto](docs/screenshots/sk/space.png) | ![Hľadanie duplicít](docs/screenshots/sk/duplicates.png) |
| **Čo zaberá miesto** | **Hľadanie duplicít** podľa obsahu |
| ![rscc ui – dva panely v termináli](docs/screenshots/sk/terminal-panes.png) | ![príkazy rscc v termináli](docs/screenshots/sk/terminal-commands.png) |
| **`rscc ui`** – dva panely v termináli, aj cez ssh | **`rscc`** v skriptoch a v crone – kopírovanie a overenie kontrolnými súčtami |

![Sériová konzola](docs/screenshots/sk/serial.png)

## Čo je potrebné

| Čo | Potrebné | Poznámka |
|---|---|---|
| macOS | 13 alebo novší, Apple Silicon alebo Intel | |
| rsync na Macu | **netreba nič inštalovať** – appka funguje s `openrsync` vstavaným v macOS | obmedzene: priebeh je len odhad a cesty na serveri s medzerami či špeciálnymi znakmi odmietne |
| rsync 3.1 alebo novší | **odporúčaný** (`brew install rsync`) | appka jeho inštaláciu ponúkne pri prvom spustení, pozri [Inštalácia rsyncu](#inštalácia-rsyncu) |
| Homebrew | len na inštaláciu novšieho rsyncu | tlačidlo *Nainštalovať* ho doinštaluje, ak chýba |
| Archívy | **netreba nič inštalovať** – `tar` vstavaný v macOS číta zip, tar (gz, bz2, xz, zst), 7z, rar, cab, lha, cpio, xar, deb, rpm | `arj` a tie 7z / rar, ktoré tar neprečíta, potrebujú 7-Zip (`brew install sevenzip`) |
| Voliteľné nástroje | whisper.cpp a ffmpeg (prepis reči), LibreOffice (dokumenty do PDF), 7-Zip | používajú sa len ak sú nainštalované; **Pomocné nástroje…** ich vypíše s príkazom na inštaláciu |
| Pre servery | prístup na server cez SSH a `rsync` nainštalovaný **na serveri** | veľkosť priečinkov, hľadanie a hromadné premenovanie používajú aj bežné `du`, `find`, `mv` a `stat` na serveri |
| Na zostavenie zo zdrojákov | Command Line Tools (`xcode-select --install`) | plný Xcode netreba |

Nič ďalšie netreba – appka sama nič neinštaluje. **Pomocné nástroje…** v menu appky
(a v Nastaveniach) ukážu, ktoré z týchto nástrojov sú nainštalované a ako doplniť chýbajúce;
pri prvom spustení sa okno otvorí samo, ak niečo odporúčané chýba.

## Inštalácia

### Jedným príkazom (macOS a Linux)

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

Na Macu stiahne appku z posledného vydania, overí jej SHA-256 a uloží ju do Aplikácií (spustená
cez curl nemá značku karantény, takže sa otvorí bez blokovania). Na Linuxe s apt (Ubuntu, Debian,
KDE neon, Mint) pridá podpísaný repozitár a nainštaluje balík – ďalšie verzie prídu s aktualizáciami
systému. Na Fedore, RHEL (dnf/yum), openSUSE (zypper) a Arch Linuxe (pacman) doinštaluje závislosti
správcom balíkov a appku z tar.gz do `~/.local` (spúšťajte ako bežný používateľ, heslo sa pýta cez sudo).
Stiahnuté súbory overí podpísaným manifestom vydania (Ed25519; verejný kľúč je v skripte, nie vo vydaní).
Treba OpenSSL 3 (na Macu `brew install openssl@3`) alebo python3; ak nie je ani jedno, inštalátor sa
zastaví a nepokračuje potichu – spustite ho znova s `RSC_GET_UNVERIFIED=1`, ak stačí SHA-256 z vydania. Skript si pred spustením môžete prečítať: [`scripts/get.sh`](scripts/get.sh).

### Hotová appka

1. Stiahnite `RsyncCommander.zip` z [posledného vydania](https://github.com/Lacike007/rsync-commander/releases/latest)
   a rozbaľte ho. Appka beží na Apple Silicon aj Inteli, macOS 13 alebo novší.
   Od verzie 2.4 je pri každom vydaní v poznámkach kontrolný súčet SHA-256 zipu
   (aj ako súbor `RsyncCommander.zip.sha256`); porovnajte ho s `shasum -a 256 RsyncCommander.zip`.
2. Presuňte `Rsync Commander.app` do priečinka Aplikácie. Niektoré staršie verzie sa
   inštalovali pod iným menom appky; pri prechode na novšiu tú staršiu kópiu zmažte.
   Nastavenia, obľúbené miesta, logy a uložené heslá sa pri prvom spustení prevezmú.
3. Appka nie je podpísaná certifikátom Apple, takže ju macOS pri prvom spustení zablokuje.
   Povolíte ju v Nastavenia systému → Súkromie a bezpečnosť → *Otvoriť aj tak*, alebo
   príkazom:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/Rsync Commander.app"
   ```
4. Spustite ju. Položky v kontextovom menu Findera sa zaregistrujú samy (prípadne až po
   `killall Finder`).

### Zo zdrojového kódu

Treba macOS 13 alebo novší a Command Line Tools (`xcode-select --install`). Plný Xcode netreba.

```sh
git clone https://github.com/Lacike007/rsync-commander.git
cd rsync-commander
./scripts/build.sh install
```

Skript appku zostaví, nainštaluje do `~/Applications/Rsync Commander.app`, zaregistruje položky
v kontextovom menu Findera a spustí ju. Appka nie je podpísaná vývojárskym certifikátom, preto
sa zostavuje lokálne; macOS sa pri prvom prístupe k priečinkom (Dokumenty, externé disky) opýta
na povolenie.

## Inštalácia rsyncu

macOS má vstavaný len `openrsync`, ktorý nevie hlásiť celkový priebeh (`--info=progress2`).
Appka s ním funguje, ale percentá sú len odhad podľa počtu súborov a zostávajúci čas chýba.
Odporúčaný je rsync 3.1 alebo novší.

**Na kliknutie:** ak appka moderný rsync nenájde, pri otvorení okna ponúkne tlačidlo
*Nainštalovať*. To isté je v menu ikony v lište (*Nainštalovať novší rsync…*). Otvorí sa
Terminál, v ktorom prebehne inštalácia – ak chýba aj Homebrew, najprv sa nainštaluje ten
(vypýta si heslo k Macu).

**Ručne:**

1. Nainštalujte [Homebrew](https://brew.sh), ak ho ešte nemáte:
   ```sh
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```
2. Nainštalujte rsync:
   ```sh
   brew install rsync
   ```
3. Vráťte sa do appky – nový rsync si nájde sama (hľadá v `/opt/homebrew/bin` a `/usr/local/bin`).

Vlastnú cestu k rsyncu nastavíte takto:

```sh
defaults write local.rsynccommander rsyncPath /cesta/k/rsync
```

## Použitie

Okno sa otvorí hneď pri spustení appky; po zatvorení ho otvoríte z ikony v menu lište. Alebo z Findera: označte súbory či priečinky → pravý klik
→ **Služby** → *Rsync: Kopírovať do… / Presunúť do… / Zrkadliť do… / Overiť voči…*. Priečinok
s označenými položkami sa otvorí v ľavom paneli.

**Aktívny panel** (ten, v ktorom ste naposledy klikli; jeho cesta je tučná) je zdroj, **druhý panel** je cieľ. Šípka na tlačidlách ukazuje smer.

| Akcia | Čo robí |
| --- | --- |
| Kopírovať | označené položky skopíruje do druhého panela; v cieli nič nemaže |
| Presunúť | skopíruje a potom zmaže zo zdroja (pri zapnutom overení až po ňom) |
| Zrkadliť | cieľ bude presná kópia zdroja – súbory navyše v cieli **zmaže** |
| Overiť | nič nekopíruje, porovná kontrolné súčty a vypíše rozdiely |
| Nový priečinok | vytvorí priečinok v aktívnom paneli (`a/b/c` vytvorí vnorené) |
| Premenovať | premenuje označenú položku v aktívnom paneli |
| Zmazať | označené položky presunie do Koša alebo zmaže natrvalo, priečinky aj s obsahom |

Zrkadliť a Overiť bez označenia pracujú s celými priečinkami: obsah aktívneho panela proti
obsahu druhého. S označením len s označenými položkami.

| Kláves | |
| --- | --- |
| `Tab` | prepnúť panel |
| `Enter`, dvojklik, `⌘O` | otvoriť priečinok; súbor v predvolenej aplikácii |
| `medzerník` alebo `⌘Y` | náhľad (Quick Look) ako vo Finderi |
| `⌫`, alebo `Enter` na riadku `..` | o úroveň vyššie |
| `⌘[` / `⌘]` | predošlý / nasledujúci priečinok (história) |
| `⌘C`, `⌘V`, `⌥⌘V` | kopírovať do schránky, vložiť, presunúť sem |
| `⌘F` | filtrovať názvy v paneli (`Esc` filter zruší) |
| `⌥⌘I` | spočítať veľkosť priečinkov |
| `⇧⌘.` | zobraziť alebo skryť skryté súbory (aj zaškrtávacie políčko *Skryté súbory*) |
| `⌘T`, `⌘W`, `⌃Tab` | nová karta, zavrieť kartu, ďalšia karta |
| `⌘D` | porovnať priečinky v paneloch |
| `⇧⌘F` | hľadať súbory |
| `⇧⌘R` | hromadne premenovať označené |
| `⌥⌘T` | Terminál (na serveri SSH) v otvorenom priečinku |
| `⌘S` | uložiť prenos ako úlohu |
| `F5` / `F6` | kopírovať / presunúť |
| `F4` | upraviť súbor v editore (aj priamo na serveri) |
| `F2` alebo `⇧F6` | premenovať |
| `F7` alebo `⇧⌘N` | nový priečinok |
| `F8` alebo `⌘⌫` | zmazať |
| `⌘R` | obnoviť |
| písanie | skok na názov |

Panel sa obnoví sám, keď iná aplikácia v zobrazenom priečinku niečo uloží, premenuje alebo zmaže
(napríklad dokončené sťahovanie); označenie aj posun zoznamu ostanú. Platí to pre lokálne
priečinky; panel so serverom alebo archívom sa obnovuje cez `⌘R`.

**Obľúbené:** pravý klik na priečinok → *Pridať do obľúbených* alebo *Odobrať z obľúbených*;
ak tam priečinok už je, menu to ukáže. Pravý klik do prázdneho miesta sa týka priečinka,
ktorý je v paneli práve otvorený. Tlačidlo s priečinkom vľavo od cesty otvára zoznam
obľúbených, pripojených diskov a naposledy použitých cieľov; dá sa tam aj obnoviť predvolený
zoznam a cez *Upraviť obľúbené…* zmeniť názov, cestu, a pri serveri aj adresu, používateľa,
port a kľúčový súbor. V kontextovom menu je aj Premenovať, Zmazať a Nový priečinok.

**Jazyk:** rozhranie je po slovensky, anglicky, česky, francúzsky, španielsky a poľsky. Predvolene sa riadi jazykom systému;
prepnete ho v menu ikony v lište alebo v menu appky → *Jazyk / Language*.

Pod panelmi sú voľby rsyncu: overenie po prenose, skúška nanečisto, limit rýchlosti, archívny
režim, kompresia, vynechané vzory, vlastné parametre a náhľad príkazu.

Počas prenosu vidno percentá a rýchlosť pri ikone v menu lište. V jej menu sa dá každá úloha
pozastaviť, zrušiť, zmeniť jej limit rýchlosti alebo otvoriť okno Terminálu s priebehom.

### Dobré vedieť

- **Zmena limitu rýchlosti počas prenosu** prenos preruší a hneď naviaže s novým limitom
  (rsync to inak nevie). Vďaka `--partial` pokračuje v rozpracovanom súbore.
- **Okno Terminálu je len náhľad logu.** Jeho zatvorenie prenos nepreruší.
- **Overenie** hlási, čo v cieli chýba alebo sa líši. Súbory, ktoré sú v cieli navyše, ukáže
  len pri zrkadlení.
- **Servery:** tlačidlo s ikonou siete nad panelom pripojí server cez SSH (alebo sieťový disk
  SMB/AFP/NFS). Server sa dá prehliadať, nahrávať naň aj sťahovať z neho a uložiť do
  obľúbených. Musí mať nainštalovaný rsync a prístup cez SSH – hostingy len s SFTP/FTP bez
  shellu nefungujú. Postup je v [návode](docs/HOWTO.sk.md#pripojiť-sa-k-serveru-ssh--sftp).
- **Archívy** sa otvárajú ako priečinky (Enter alebo dvojklik na zip, tar.gz, 7z, rar …). Sú
  len na čítanie: dá sa v nich prechádzať, otvárať súbory a kopírovať položky von cez F5,
  ťahaním myšou alebo ⌘C/⌘V. Pozri [návod](docs/HOWTO.sk.md#otvoriť-archív-ako-priečinok).
- **Hľadať súbory** (`⇧⌘F`) hľadá podľa názvu a voliteľne aj text vnútri súborov.
- **Jazyky**: slovenčina, angličtina, francúzština, španielčina, čeština a poľština (posledné štyri preložila AI).
- **AI** (`⌥⌘J`): označené súbory do Claude, ChatGPT alebo Gemini s hotovou či vlastnou otázkou (bez kľúča,
  appka nič neodosiela sama) a AI agent (Claude Code, Gemini CLI, Codex) v Termináli v priečinku; Nastavenia → AI → Základ.
  S vlastným API kľúčom (Claude, OpenAI, Gemini) alebo vlastným serverom (Ollama, LM Studio) odpovedá AI priamo
  v appke a navrhne názvy súborov podľa obsahu v Hromadnom premenovaní; predvolene vypnuté, Nastavenia → AI → AI s kľúčom.
- **TFTP** (Nástroje): odoslať firmvér či konfiguráciu do switcha, routera a pod. alebo stiahnuť súbor z neho.
- **Sériová konzola** (Nástroje): sama nájde USB konzolový kábel aj rýchlosť linky a otvorí konzolu switcha či routera v termináli (na Windowse v PuTTY).
- **Dátum a atribúty** (`⌥⌘A`): dátum zmeny (aj podľa EXIF fotky), len na čítanie, skrytý, spustiteľný – hromadne.
- **Čo zaberá miesto** (`⌥⌘U`): najväčšie položky priečinka, aj na serveri; dovnútra, ukázať v paneli, do koša.
- **Hľadať duplicity** (`⌥⇧⌘F`): súbory s rovnakým obsahom (SHA-256), označenie kópií a presun do koša.
- **Porovnať súbory** (`⌥⌘D`): dva textové súbory riadok po riadku farebne, binárne bajt po bajte.
- **Kontrolné súčty** (`⌥⌘K`): SHA-256, SHA-1, MD5, SHA-512, CRC32, porovnanie so súčtom zo schránky,
  overenie podľa `SHA256SUMS`, aj na serveri; vyhľadanie súboru na VirusTotal podľa súčtu (súbor sa neodosiela).
- **Presun** zmaže v zdroji aj súbory `.DS_Store` (ak je zapnuté ich vynechávanie), aby
  po ňom neostávali zdanlivo prázdne priečinky.
- Ak položky v menu Findera nevidno: Nastavenia systému → Klávesnica → Klávesové skratky →
  Služby → Súbory a priečinky, prípadne `killall Finder`.
- Logy sú v `~/Library/Logs/RsyncCommander/`.

## Bezpečnosť

- **Terminálová verzia (`rscc`, `rscc ui`):** názvy súborov, cesty a hlásenia zo servera, z archívu alebo z jadra
  sa zobrazujú ako čistý text – riadiace znaky a znaky, ktoré obracajú smer textu (tie by z `faktúra\u202Efdp.exe`
  urobili na pohľad `faktúraexe.pdf`), sa vypíšu ako `\xNN` / `\uNNNN`, do terminálu sa nedostanú a nikdy sa
  nevykladajú ako formátovanie Rich/Textual. V paneloch sa heslo k ssh pýta v dialógu: `rscc --askpass` sa spojí
  s panelmi cez 127.0.0.1 s náhodným jednorazovým tokenom, ktorý poznajú len procesy spustené z panelov; nič nejde
  na disk ani do terminálu. Spustený ako root `rscc` nečíta ani nezapisuje skompilované súbory Pythonu.
- **Prepísať a zmazať:** dialóg mazania vie súbor pred zmazaním prepísať náhodnými dátami, takže ho bežné
  záchranné programy neobnovia. Funguje na USB kľúčoch, pamäťových kartách a HDD (čítanie čipov v laboratóriu
  sa pri flash úplne vylúčiť nedá). Na SSD, súborových systémoch s kopírovaním pri zápise (APFS, btrfs, ZFS),
  pri snímkach, sieťových diskoch a priečinkoch synchronizovaných s cloudom nezaručuje nič a appka to
  povie ešte pred začiatkom. Pri takých diskoch použite radšej šifrovanie disku (FileVault, LUKS, BitLocker)
  od začiatku. Symlinky sa nikdy nesledujú a súbory na serveroch sa nedotkne. Vypnúť sa dá v Nastaveniach;
  v termináli to isté robí `rscc rm --overwrite`.
- **Vymazanie celého USB kľúča alebo karty:** ponúkajú sa len externé USB kľúče a pamäťové karty do 2 TB – nikdy
  interný, systémový ani zálohový disk, oddiel, live médium či točiaci sa disk. Tesne pred zápisom appka zariadenie
  skontroluje znova (sériové číslo, veľkosť, model, oddiely); potvrdzujete malým súčtom po tom, čo uvidíte celý
  riadok zariadenia, a príkazový riadok (`--yes`) musí presne pomenovať, ktoré zariadenie sa maže.
- **Zo servera na server:** keď sa server A na B prihlásiť nevie, appka na A vytvorí kľúč a jeho verejnú časť pridá do
  `authorized_keys` na B s voľbou `restrict` (bez terminálu a presmerovaní). Neobmedzuje, čo sa na B dá spustiť, preto
  ho použite len ak A veríte ako B – inak prenášajte cez tento počítač. Kľúč servera B sa nikdy neprijme naslepo (A
  dostane kľúč, ktorý už pozná váš počítač) a *Zrušiť prístup medzi servermi…* kľúč odstráni.
- **Prepis reči na text:** zvuk neopúšťa počítač. Modely sa sťahujú len z oficiálneho zdroja whisper.cpp a pred
  použitím sa overujú podľa veľkosti a SHA-256; zmazať sa dajú len modely v priečinku appky.
- **Uložené heslá na serveroch:** `rscc` použije peňaženku systému len pri počítači s plochou. Cez ssh a na serveri
  bez plochy sa heslo z peňaženky nikdy nečíta ani sa do nej neukladá – opýta sa zakaždým a hneď sa zabudne.
  V **Nastaveniach** si ich môže každý vypnúť pre seba; **pre celý počítač** ich zakázať alebo znova povoliť ide
  len s heslom správcu (macOS sa opýta vo svojom okne, Linux cez polkit, Windows cez UAC; na serveri
  `sudo rscc policy saved-passwords off`). Zapíše sa to do `/etc/rsync-commander/policy.conf` (Windows
  `C:\ProgramData\Rsync Commander\policy.conf`, čítať môžu všetci, meniť len správcovia) a platí to pre `rscc`, okno
  appky aj jeho jadro. Pri vypnutí appka ponúkne zmazať už uložené heslá – len z vašej peňaženky; ostatní používatelia
  počítača majú vlastné peňaženky a svoje si zmažú sami (kým je zákaz, nepoužijú sa). API kľúčov k AI sa to netýka.
  Na serveroch používajte ssh kľúče.
- **Naplánované zálohy:** upratovanie snímok zmaže len priečinky s názvom, aký appka sama vytvára (`2026-12-12_1500`),
  a len tie, ktoré si sama zapísala; priečinok verzií (`_verzie`) a prepojenie so snímkou prijmú len bezpečné
  relatívne názvy a jadro ich kontroluje znova. Duplikáty sa zmažú až po opätovnej kontrole každého súboru (ten
  istý súbor, nezmenený obsah, kópia ostane). Hromadné premenovanie nikdy neprepíše iný súbor, ani pri zmene
  len veľkosti písmen.
- **Používajte rsync 3.1 alebo novší** (`brew install rsync`). Vstavaný rsync v macOS
  odovzdáva cestu na serveri shellu, takže názov súboru so špeciálnymi znakmi by sa na
  serveri mohol vykonať ako príkaz. Appka preto s novším rsyncom posiela názvy chránene
  (`-s`), a so vstavaným rsyncom odmietne pracovať s cestami na serveri, ktoré obsahujú
  medzery alebo špeciálne znaky.
- **Heslá** k serverom sa ukladajú len do Kľúčenky macOS, a len ak to zaškrtnete. Uložené
  heslo appka použije iba na presnú výzvu, ktorú ssh skladá pre daný server; na inú otázku
  od servera sa vždy opýta vás. Heslá ku kľúčom appka neukladá.
- **Uložené heslo dostane len ssh, ktoré appka sama spustila.** Bežiaca appka pre každé
  spojenie vyrobí jednorazový kľúč, ktorý platí dve minúty a heslo vydá raz. Kto spustí
  program appky s `--askpass` odinakiaľ, z Kľúčenky nedostane nič. (Pred iným programom,
  ktorý už beží pod vaším účtom, sa žiadna appka úplne neochráni: taký program môže appke
  napríklad podstrčiť vlastné ssh cez `-e` v Ďalších voľbách alebo `ProxyCommand` v
  `~/.ssh/config` a to ssh je potom appky. Ak vám to prekáža, zapnite nižšie potvrdenie
  Touch ID alebo použite kľúč.)
- **O heslo sa smie pýtať len ssh, ktoré appka sama spustila**: appka overí, že pýtajúci sa
  proces je jej vlastný potomok, takže kľúč odpozorovaný z iného procesu je nanič.
  V Nastaveniach sa dá navyše zapnúť **Touch ID alebo heslo k Macu** pred každým použitím
  uloženého hesla. Najbezpečnejšie prihlásenie je aj tak kľúč SSH namiesto hesla.
- **API kľúče pre AI** (Nastavenia → AI → AI s kľúčom) sú v Kľúčenke (Linux: peňaženka systému cez
  `secret-tool`, Windows: Správca poverení), nikdy v súbore nastavení. Súbory idú do služby AI až po
  kliknutí na Odoslať a okno vopred ukáže, ktoré a kam. Vlastný server AI musí byť `https://`; obyčajné
  `http://` je povolené len pre tento počítač a súkromné adresy miestnej siete, takže kľúč ani súbory
  nejdú internetom nešifrovane. Názvy navrhnuté AI sa len ukážu v tabuľke Hromadného premenovania
  a prejdú jej bežnými kontrolami (žiadna lomka, žiadna zhoda s existujúcim názvom).
- **Kľúč servera** sa overuje ako pri bežnom ssh; pri neznámom serveri sa appka opýta.
- **Názov servera musí byť bežný názov**: písmená, číslice, bodky, pomlčky, prípadne
  `user@`. Adresu začínajúcu pomlčkou appka odmietne všade (pole s cestou, okno Pripojiť,
  obľúbené, import z FileZilly, uložené úlohy), lebo ssh by ju pochopilo ako prepínač.
- **Cesta ku kľúčovému súboru nesmie obsahovať úvodzovky, apostrofy ani spätné lomky.** Taká
  cesta sa nikdy neuloží ani nepoužije, nech prišla odkiaľkoľvek (formulár, import obľúbených,
  FileZilla), lebo v príkaze pre ssh by sa z nej mohol stať ďalší prepínač ssh.
- **Zdieľané SSH spojenia**, ktoré appka otvorila, sa pri jej ukončení zavrú. Dočasné
  skripty a zoznamy vo vašom súkromnom dočasnom priečinku sa po použití mažú.
- **Appka je zostavená s hardened runtime**, takže iný program do nej nevie načítať vlastnú
  knižnicu a čítať jej položky v Kľúčenke.
- **Cesty zo schránky a z ťahania myšou** appka prijme, len ak sú to riadne cesty k súborom
  alebo adresy `user@server:cesta`, a rsyncu ich odovzdáva za oddeľovačom `--`. Iná
  aplikácia tak nemôže cez schránku podstrčiť „cestu“, ktorú by rsync pochopil ako prepínač.
- **Veľkosť priečinkov, hľadanie a hromadné premenovanie na serveri** spúšťajú na serveri
  príkazy `du`, `find` a `mv` cez SSH pod vaším účtom. Hromadné premenovanie mení názvy
  hneď po potvrdení a nedá sa vrátiť späť.
- **Úprava súboru na serveri (F4)** prepíše súbor hneď po uložení v editore, bez pýtania.
- **Archívy sa len čítajú.** Výpis a rozbaľovanie robí systémový `tar` (alebo 7-Zip, ak je
  nainštalovaný); do archívu sa nič nezapisuje. Položky, ktoré otvoríte alebo kopírujete von,
  sa najprv rozbalia do vášho súkromného dočasného priečinka a pri ukončení appky sa zmažú.
  Záznamy, ktorých cesta obsahuje `..`, sa neukazujú a nedajú sa rozbaliť. Súbory rozbalené
  zo stiahnutého archívu si nesú jeho značku karantény, takže macOS pred ich otvorením varuje
  rovnako ako po rozbalení vo Finderi; ak sa značka nastaviť nedá, rozbalenie zlyhá. Kópie
  cez F5 si značku nesú tiež, ak je nainštalovaný novší rsync (rsync vstavaný v macOS ju
  preniesť nevie). Symbolický odkaz vnútri archívu sa nikdy neotvára, len kopíruje ako odkaz.
- **Súbor s exportom obľúbených** je zašifrovaný heslom, ktoré si zvolíte (AES-256-GCM, kľúč
  odvodený cez scrypt, N = 2^17, r = 8, p = 1, teda 128 MB pamäte na každý pokus; súbory zo
  starších verzií, šifrované cez PBKDF2-HMAC-SHA256, sa dajú importovať aj naďalej, staršie
  verzie však nové súbory neprečítajú); bez neho sa z neho nedá prečítať nič a zmenený súbor sa
  odmietne. Heslá k serverom v ňom sú len vtedy, keď to zaškrtnete. Je taký silný ako heslo:
  šesťmiestny kód zastaví náhodného čitateľa, nie toho, kto vyskúša všetky kódy, preto appka
  upozorní, keď heslo vyzerá slabé (použiť ho môžete aj tak). Pri importe sa každá položka kontroluje ako akýkoľvek cudzí vstup (názvy serverov,
  cesty, porty, cesty ku kľúčom) a nič, čo už máte, sa neprepíše.
- **Hľadanie v obsahu súborov na serveri** tam cez SSH pod vaším účtom spustí `grep`.
- **Vytvoriť PDF z dokumentov** spúšťa LibreOffice s nastavením, ktoré dokumentu nedovolí siahnuť
  na sieť: žiadne obrázky ani prepojené súbory z webu či sieťového disku, žiadne aktualizácie
  prepojení, žiadne makrá. Taká požiadavka by autorovi prezradila, že a odkiaľ ste dokument
  otvorili. PDF použije kópie uložené priamo v dokumente. S Microsoft Office na Windowse sú
  makrá aj aktualizácie prepojení vypnuté, Word však môže načítať šablónu, na ktorú dokument
  odkazuje na sieťovom disku; dokumenty od neznámych odosielateľov tam prevádzajte cez LibreOffice.
- **Sťahovanie zo servera bez rsyncu** (cez SSH a `tar`) rozbalí všetko najprv do skrytého
  priečinka v cieli a na miesto presunie len položky, o ktoré ste žiadali. Server tak nepodstrčí
  iné súbory (napríklad `.zshrc` pri sťahovaní do domovského priečinka) a nezmení práva
  cieľového priečinka.
- **Hromadné premenovanie na serveri** nikdy neprepíše existujúcu položku, ani skrytú, ktorú
  v zozname nevidíte; zastaví sa pri prvom názve, ktorý je už obsadený.
- **Názov súboru so zalomením riadku na serveri** sa ukáže so `\#012` namiesto zalomenia; nikdy
  sa z neho nestane druhá, vymyslená položka v zozname.
- **Jediné spojenie mimo vašich serverov je kontrola aktualizácií.** Pri štarte, najviac raz
  za deň, sa appka spýta verejného API GitHubu na číslo posledného vydania (`api.github.com`,
  bez účtu a bez identifikátorov; GitHub vidí vašu IP adresu ako pri návšteve stránky). Na macOS
  a Linuxe nič nesťahuje ani neinštaluje – len ponúkne otvoriť stránku vydania (na Windowse vie
  aktualizáciu na požiadanie nainštalovať, pozri [Windows](#windows)). Vypnete to v Nastaveniach
  („Raz denne skontrolovať, či vyšla nová verzia“); **Skontrolovať aktualizácie…** v menu
  funguje na požiadanie aj potom.
- **Zbaliť do ZIP / 7z / tar.gz** neukladá do archívu meno vášho účtu ani skupiny, ani rozšírené
  atribúty macOS (napríklad adresu, odkiaľ bol súbor stiahnutý). Archív vzniká najprv v skrytom
  priečinku a potom dostane voľné meno bez prepisovania, takže ho odkaz podstrčený pod týmto
  menom v zdieľanom priečinku nepresmeruje inam.
- **Appka nie je podpísaná** certifikátom Apple. Ak ju nechcete spúšťať ako stiahnutý
  binárny súbor, zostavte si ju zo zdrojového kódu.

Bezpečnostnú chybu prosím nahláste cez
[Issues](https://github.com/Lacike007/rsync-commander/issues/new/choose).

## Vývoj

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

## Linux (KDE a iné prostredia)

Na Linuxe je Rsync Commander **okno v Qt** (`linux/rsync_commander.py`, PySide6) nad tým istým
jadrom ako na macOS: zdrojáky vo Swifte sa tam zostavia bez okna a robia výpis priečinkov,
archívy, prenosy aj kontrolu pred prepísaním; okno ich len ovláda. Vyskúšané na KDE neon
24.04 (Plasma).

### Inštalácia z apt repozitára (Ubuntu, Debian, KDE neon, Mint)

Najjednoduchšie je pridať repozitár Rsync Commandera
[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander) – štyri príkazy v termináli:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update
sudo apt install rsync-commander
```

Prvé dva príkazy stiahnu verejný kľúč, ktorým sú balíky podpísané, a pridajú zdroj do
`/etc/apt/sources.list.d`. Potom je Rsync Commander v menu aplikácií aj v Discoveri a nové verzie
prichádzajú s bežnými aktualizáciami systému (Discover, `sudo apt upgrade`). Keď appka nájde novú verziu
(Pomocník → Skontrolovať aktualizácie), tlačidlo **Aktualizovať teraz** ju nainštaluje cez apt priamo z okna
(systém si vypýta heslo; aktualizuje sa len Rsync Commander) a appku znova spustí. Pri inštalácii z tar.gz
appka len otvorí stránku vydania.
Spolu s ním sa nainštalujú aj odporúčané nástroje (archívy, heslá v peňaženke, sieťové disky,
fotky HEIC – `libheif-examples`, spájanie PDF – `poppler-utils`). Ak niektorý chýba, appka ho
ponúkne doinštalovať, keď ho prvýkrát treba (systém si vypýta heslo), a v menu Pomocník →
Pomocné nástroje… je tlačidlo **Nainštalovať chýbajúce**.
Odtlačok kľúča: `7F31 5B66 7CEB C34F 2885  D116 7FFC 8235 A573 62CD`.

**Bez terminálu:** stiahnite `rsync-commander-cli_<verzia>_amd64.deb` a `rsync-commander_<verzia>_all.deb` zo
[stránky vydaní](https://github.com/Lacike007/rsync-commander/releases/latest) a otvorte ich v tomto poradí
(Discover, alebo oba naraz `sudo apt install ./rsync-commander*.deb`). Prvý je jadro s príkazom `rscc`
do terminálu, druhý okno. Balíky pridajú ten istý repozitár samy (ako Chrome),
takže ďalšie aktualizácie už prídu cez Discover.

**Odinštalovanie:** `sudo apt remove rsync-commander rsync-commander-cli`, repozitár odstráni
`sudo rm /etc/apt/sources.list.d/rsync-commander.sources /usr/share/keyrings/rsync-commander.gpg`.

Treba glibc 2.38 alebo novší (Ubuntu 24.04+, Debian 13+, Mint 22+) a procesor x86_64.
Pre iné distribúcie (Fedora, Arch…) je na stránke vydaní `rsync-commander-<verzia>-linux-x86_64.tar.gz`:
rozbaliť a spustiť `./install.sh` (bez sudo; `./install.sh --venv`, ak distribúcia nemá PySide6).
Ak chýbajú odporúčané pomocné nástroje (archívy, heslá v peňaženke, HEIC, PDF), `install.sh` ich ponúkne
doinštalovať cez apt, dnf alebo pacman (spýta sa; `RSC_NO_TOOLS=1` ponuku vypne). Pri prvom spustení
appka ukáže Pomocné nástroje, ak niečo z nich chýba.

### Zostavenie zo zdrojákov

```sh
git clone https://github.com/Lacike007/rsync-commander.git && cd rsync-commander
./scripts/linux/install-deps.sh --all     # balíky z apt na beh, okno aj zostavenie (najprv sa spýta)
./scripts/linux/install-swift.sh          # Swift do domovského priečinka, bez sudo
./scripts/linux/build.sh                  # zostaví build/linux/rsynccommander
./scripts/linux/install.sh                # ~/.local/bin/rsync-commander + položka v menu aplikácií
./scripts/test.sh                         # testy, vrátane preklikania okna
```

`./scripts/linux/install-deps.sh --check` len vypíše, čo chýba,
`./scripts/linux/build.sh --docker` zostaví jadro bez Swiftu na hostiteľovi a
`./scripts/linux/install.sh --uninstall` všetko zase odstráni. Každý beh testov na GitHub
Actions nahrá zostavené jadro aj ako artefakt `rsynccommander-linux`.

Okno je rozložené ako na macOS:

- dva panely s kartami, históriou, obľúbenými, servermi, diskami a filtrom; rýchly náhľad medzerníkom
- kopírovanie, presun, zrkadlenie, overenie a porovnanie priečinkov, otázka pred prepísaním, voľby
  prenosu s náhľadom príkazu rsync
- prenosy naraz alebo vo fronte, okno Prenosy s limitom rýchlosti pri každej úlohe, uložené úlohy
- archívy ako priečinky, ťahanie myšou medzi panelmi aj do Dolphinu, schránka, kôš s vysypaním
- úprava súborov na serveri, hľadanie súborov, hromadné premenovanie, veľkosti priečinkov
- rýchle akcie: zbaliť do ZIP, 7z alebo tar.gz, konverzia obrázkov s voľbou kvality a veľkosti, PDF, otočenie, rozpoznanie textu (OCR, na tomto počítači), prenos cez SSH na server bez rsyncu
- dialóg Pripojiť (SSH s portom a kľúčom; SMB, AFP a NFS cez `gio`), import z FileZilly
- prenos zo servera na server, zoznamy v paneli, ponuka AI a prepis reči (whisper.cpp)
- obľúbené s farbami a ikonami, export a import `.rscfav` (ten istý súbor ako na macOS)
- heslá k serverom v peňaženke systému (KWallet, GNOME Keyring cez `secret-tool`)
- nastavenia: jazyk, svetlý a tmavý vzhľad, témy panelov, editor, kontrola aktualizácií
- ikona v oznamovacej oblasti s priebehom prenosov; pri prvom spustení sa appka opýta, či po zatvorení okna beží ďalej (ikona býva skrytá alebo chýba)

Vymazanie celého kľúča vyžaduje `udisks2`, `exfatprogs` a `dosfstools` (deb ich odporúča, appka ponúkne inštaláciu, ak chýbajú), prepis reči `whisper.cpp` a `ffmpeg` (voliteľné, nie sú pribalené).

Oproti macOS chýba len potvrdenie uloženého hesla odtlačkom prsta. Kontrola aktualizácií je
rovnaká ako na macOS: najviac raz denne jedna anonymná otázka na GitHub, vypína sa v Nastaveniach.
Nastavenia sú v `~/.config/rsync-commander`, logy v `~/.local/state/rsynccommander/logs`.

**Pre správcu projektu:** balíky `.deb` a `.tar.gz` vyrobí `./scripts/linux/package.sh` do `dist/`
(GitHub Actions ich nahráva aj ako artefakt `rsync-commander-linux-packages`), apt repozitár zostaví
a zverejní `./scripts/linux/apt-repo.sh --publish` (podpisový kľúč je v
`~/.config/rsync-commander-release/gnupg`).

## Windows

Na Windowse je Rsync Commander to isté okno Qt ako na Linuxe, nad tým istým jadrom. rsync, ssh
a bsdtar sú pribalené (z [MSYS2](https://www.msys2.org); ich licencie sa inštalujú do
`engine\tools\share\licenses`), takže netreba inštalovať nič ďalšie. Windows 10 alebo 11, 64-bit.

**Inštalácia:** stiahnite `rsync-commander-<verzia>-windows-x64-setup.exe` zo
[stránky vydaní](https://github.com/Lacike007/rsync-commander/releases/latest) a spustite ho. Inštaluje sa
pre prihláseného používateľa, bez práv správcu, a pridá Rsync Commander do ponuky Štart.
Odinštalujete ho v Nastavenia → Aplikácie.

Inštalátor nie je digitálne podpísaný, takže Windows SmartScreen pri prvom spustení ukáže
*„Systém Windows ochránil váš počítač“*: kliknite na **Ďalšie informácie → Spustiť aj tak**.
Súbor si predtým môžete porovnať s kontrolným súčtom SHA-256 z poznámok k vydaniu
(`certutil -hashfile <súbor> SHA256`).

Čo je dobré vedieť na Windowse:

- Heslá k serverom sú v Správcovi poverení Windowsu.
- Každý príkaz na serveri si otvára vlastné spojenie SSH (pribalené ssh ho nevie zdieľať).
  Pri hesle, ktoré nie je uložené, sa naň pýta zakaždým – pomôže uložiť ho alebo použiť kľúč.
- Po zrušení prenosu môže v cieľovom priečinku ostať dočasný súbor (`.názov.XXXXXX`).
- Fotky HEIC číta samotný Windows s rozšíreniami **HEIF Image Extensions** (zadarmo) a **HEVC Video
  Extensions** (môže byť platené) z Microsoft Store; inštalátor ich na poslednej strane ponúkne, ak
  chýbajú. Prevod HEIC do JPEG, PNG či PDF funguje; uložiť HEIC Windows nevie, takže otočenie fotky
  HEIC a uloženie do HEIC tam nie sú.
- Vymazanie celého USB kľúča alebo karty si raz, pred začiatkom zápisu, vypýta práva správcu (UAC).
- Prepis reči a `ffmpeg` sú voliteľné a nie sú pribalené; **Pomocník → Pomocné nástroje…** ukáže, ako ich doplniť.
- Aktualizácie: **Pomocník → Skontrolovať aktualizácie… → Aktualizovať teraz** stiahne nový inštalátor, overí jeho podpis,
  nainštaluje ho a appku znova spustí (od verzie 2.7.2; staršie verzie aktualizujete ručným spustením nového inštalátora).

## Licencia a príspevky

[MIT](LICENSE) – kód môžete voľne používať, upravovať aj šíriť, stačí ponechať text licencie.
Forky a pull requesty sú vítané.

Ikony obľúbených v `Resources/Emoji` sú [Fluent Emoji](https://github.com/microsoft/fluentui-emoji)
od Microsoftu, použité pod licenciou MIT (text v `Resources/Emoji/LICENSE`);
znova ich stiahne `scripts/fetch_emoji.py`.

Jadro pre Linux (deb aj tar.gz) má v sebe zabudovanú knižnicu Swiftu, Foundation a ICU; ich licencie
(Apache-2.0 s Runtime Library Exception, Unicode License v3) sa inštalujú spolu s appkou
(`/usr/share/doc/rsync-commander`, v tar.gz priečinok `licenses`).

Inštalátor pre Windows obsahuje aj samostatné programy a knižnice s vlastnými licenciami: Python (PSF),
Qt, PySide6 a Shiboken6 (LGPL-3.0), cryptography s OpenSSL (Apache-2.0), pypdf (BSD), zavádzač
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

Nástroje, ktoré appka len spúšťa, ak sú nainštalované (Homebrew rsync, 7-Zip, LibreOffice, heif-convert,
pdfunite, tesseract, nástroje na porovnávanie súborov ako VS Code, Meld, KDiff3 či WinMerge, AI agenti Claude Code,
Gemini CLI a Codex), v appke nie sú a platia pre ne ich vlastné licencie; zoznam s účelom každého je
v **Pomocník → Pomocné nástroje**. Funkcie AI bez kľúča len otvárajú stránky služieb Claude, ChatGPT a Gemini
a kontrola súčtov len stránku VirusTotal – appka do nich nič sama neposiela. API služieb Anthropic, OpenAI
a Google appka volá len vtedy, keď v Nastaveniach → AI → AI s kľúčom zadáte vlastný kľúč, a len po kliknutí na
Odoslať; platia pre to podmienky danej služby.
Claude, Anthropic, ChatGPT, OpenAI, Gemini, Google, Ollama, LM Studio, VirusTotal, Total Commander, Norton Commander, FileZilla, PuTTY, macOS, Finder, Windows a ďalšie názvy sú ochranné známky svojich vlastníkov a spomínajú sa len na opis toho, s čím appka pracuje alebo čo pripomína; Rsync Commander
s nimi nie je nijako spojený.

Máte nápad, čo vylepšiť, alebo niečo nefunguje?

- [Návrh alebo chyba](https://github.com/Lacike007/rsync-commander/issues/new/choose) – cez Issues
- [Otázka alebo komentár](https://github.com/Lacike007/rsync-commander/discussions) – cez Discussions

