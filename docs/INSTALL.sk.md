# Inštalácia

**[English](INSTALL.md)** · Slovensky · [späť na README](../README.sk.md)

## Čo je potrebné

| Čo | Potrebné | Poznámka |
|---|---|---|
| macOS | 13 alebo novší, Apple Silicon alebo Intel | |
| rsync na Macu | **netreba nič inštalovať** – GNU rsync je pribalený v appke | pozri [rsync na Macu](#inštalácia-rsyncu) |
| rsync z Homebrew | voliteľný (`brew install rsync`) | použije sa namiesto pribaleného, keď je aspoň taký nový |
| Archívy | **netreba nič inštalovať** – `tar` vstavaný v macOS číta zip, tar (gz, bz2, xz, zst), 7z, rar, cab, lha, cpio, xar, deb, rpm | `arj` a tie 7z / rar, ktoré tar neprečíta, potrebujú 7-Zip (`brew install sevenzip`) |
| Voliteľné nástroje | whisper.cpp a ffmpeg (prepis reči; jeho `ffprobe` ukáže aj údaje o videu a zvuku v okne informácií; ffmpeg tiež prevádza videá, ktoré TV alebo projektor neprehrá), LibreOffice (dokumenty do PDF), MKVToolNix (zvukové stopy a titulky v MKV; GPL, len sa volá), Ghostscript (zmenšenie PDF; AGPL, len sa volá, nie je pribalený), qpdf (nástroje PDF na Linuxe, keď chýba pypdf), 7-Zip, rclone (cloudové úložiská), Ollama (preklad offline) | používajú sa len ak sú nainštalované; **Pomocné nástroje…** ich vypíše s príkazom na inštaláciu |
| Python 3 | len pre *Poslať do TV alebo projektora* a funkciu MCP | `brew install python` alebo `xcode-select --install` |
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
cez curl nemá značku karantény, takže sa otvorí bez blokovania). Na Linuxe s apt v systéme, ktorý má PySide6 (Debian 13+, Ubuntu 25.04+,
KDE neon), pridá podpísaný repozitár a nainštaluje balík – ďalšie verzie prídu s aktualizáciami
systému. Na Ubuntu 24.04 a Linux Mint 22 (rovnaký základ ako Ubuntu 24.04) balíky PySide6 nie sú, preto cez apt doinštaluje
len potrebné (python3, python3-venv, knižnice pre Qt) a appku z podpísaného tar.gz do `~/.local` s vlastným prostredím Pythonu
(`./install.sh --venv`; spúšťajte ako bežný používateľ, nie root); nové verzie tam apt nedoručuje: appka ich oznámi a otvorí
stránku vydania, alebo príkaz spustite znova. Na Fedore, RHEL (dnf/yum), openSUSE (zypper) a Arch Linuxe (pacman) doinštaluje závislosti
správcom balíkov a appku z tar.gz do `~/.local` (spúšťajte ako bežný používateľ, heslo sa pýta cez sudo).
Stiahnuté súbory overí podpísaným manifestom vydania (Ed25519; verejný kľúč je v skripte, nie vo vydaní).
Treba OpenSSL 3 (na Macu `brew install openssl@3`) alebo python3; ak nie je ani jedno, inštalátor sa
zastaví a nepokračuje potichu – spustite ho znova s `RSC_GET_UNVERIFIED=1`, ak stačí SHA-256 z vydania. Skript si pred spustením môžete prečítať: [`scripts/get.sh`](../scripts/get.sh).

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

**Na Macu netreba nič inštalovať.** Appka má vlastný GNU rsync (`Contents/Helpers/rsync`, univerzálny, len systémové
knižnice).

**Prečo nie rsync, ktorý má macOS:** macOS má vstavaný `openrsync`, čo je iný program. Presun sa s ním vie navždy
zaseknúť a zrkadlenie so staršími verziami (`--delete --backup`) vie zmazať súbory bez ich uloženia, hoci ohlási
úspech. Appka ho preto na prenosy nikdy nepoužíva.

**rsync z Homebrew (voliteľné):** keď je moderný rsync z Homebrew (alebo váš vlastný) aspoň taký nový ako pribalený,
appka použije jeho. Aktualizuje sa aj bez novej verzie appky. **Pomocné nástroje…** ukážu, ktorý rsync sa používa,
a ponúknu jeho inštaláciu alebo aktualizáciu cez Homebrew; príkaz sa najprv ukáže a spustí sa v Termináli až po
potvrdení.

Vlastný rsync (nižšie) alebo rsync z Homebrew, ktorý je **starší** ako pribalený, appka ignoruje a **Pomocné
nástroje…** to povedia.

**Servery:** so serverom, na ktorom je `openrsync` (iný Mac bez vlastného GNU rsyncu), sa dá len obyčajne kopírovať:
bez presunu, zrkadlenia, starších verzií a preskakovania. Server s rsyncom starším než 3.1 funguje s obmedzeniami.
Pozri [HOWTO](HOWTO.sk.md) („Rsync na serveri je starý…").

Vlastnú cestu k rsyncu nastavíte takto:

```sh
defaults write local.rsynccommander rsyncPath /cesta/k/rsync
```

## Linux (KDE a iné prostredia)

Na Linuxe je Rsync Commander **okno v Qt** (`linux/rsync_commander.py`, PySide6) nad tým istým
jadrom ako na macOS: zdrojáky vo Swifte sa tam zostavia bez okna a robia výpis priečinkov,
archívy, prenosy aj kontrolu pred prepísaním; okno ich len ovláda. Vyskúšané na KDE neon
24.04 (Plasma).

### Inštalácia z apt repozitára (Debian 13+, Ubuntu 25.04+, KDE neon)

Tieto ručné kroky sú pre systémy, ktoré majú balíky PySide6 (overené: Debian 13 a Ubuntu 25.04, 25.10 a 26.04 ich majú;
Ubuntu 24.04 nie a Linux Mint 22 má rovnaký základ – tam použite jednoriadkový príkaz vyššie, ktorý namiesto toho
inštaluje z tar.gz). Môžete pridať repozitár Rsync Commandera
[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander) – päť príkazov v termináli:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
gpg --show-keys /usr/share/keyrings/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update
sudo apt install rsync-commander
```

Prvý príkaz stiahne verejný kľúč, ktorým sú balíky podpísané, druhý vypíše jeho odtlačok
(`gpg` ho vypíše v skupinách po štyri: porovnajte ho s odtlačkom nižšie bez medzier, na prvom riadku, hlavný kľúč `pub`;
je aj na [webe projektu](https://lacike007.github.io/rsync-commander). Ak sa líši, zmažte stiahnutý súbor cez
`sudo rm /usr/share/keyrings/rsync-commander.gpg` a nepokračujte) a tretí pridá zdroj do
`/etc/apt/sources.list.d`. Potom je Rsync Commander v menu aplikácií aj v Discoveri a nové verzie
prichádzajú s bežnými aktualizáciami systému (Discover, `sudo apt upgrade`). Keď appka nájde novú verziu
(Pomocník → Skontrolovať aktualizácie), tlačidlo **Aktualizovať teraz** ju nainštaluje cez apt priamo z okna
(systém si vypýta heslo; aktualizuje sa len Rsync Commander) a appku znova spustí. Pri inštalácii z tar.gz
appka len otvorí stránku vydania.
Spolu s ním sa nainštalujú aj odporúčané nástroje (archívy, heslá v peňaženke, sieťové disky,
fotky HEIC – `libheif-examples`, spájanie PDF – `poppler-utils`). Ak niektorý chýba, appka ho
ponúkne doinštalovať, keď ho prvýkrát treba (systém si vypýta heslo), a v menu Pomocník →
Pomocné nástroje… je tlačidlo **Nainštalovať chýbajúce**.
Odtlačok kľúča (zverejnený aj tu v repozitári, ako druhé miesto nezávislé od webu): `7F31 5B66 7CEB C34F 2885  D116 7FFC 8235 A573 62CD`.

**Bez terminálu** (platí rovnaké obmedzenie: balíky potrebujú PySide6 zo systému, teda nie na Ubuntu 24.04 ani Mint 22): stiahnite `rsync-commander-cli_<verzia>_amd64.deb` a `rsync-commander_<verzia>_all.deb` zo
[stránky vydaní](https://github.com/Lacike007/rsync-commander/releases/latest) a otvorte ich v tomto poradí
(Discover, alebo oba naraz `sudo apt install ./rsync-commander*.deb`). Prvý je jadro s príkazom `rscc`
do terminálu, druhý okno. Balíky pridajú ten istý repozitár samy (ako Chrome),
takže ďalšie aktualizácie už prídu cez Discover.

**Odinštalovanie:** `sudo apt remove rsync-commander rsync-commander-cli`, repozitár odstráni
`sudo rm /etc/apt/sources.list.d/rsync-commander.sources /usr/share/keyrings/rsync-commander.gpg`.

Treba glibc 2.38 alebo novší (Ubuntu 24.04+, Debian 13+, Mint 22) a procesor x86_64.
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

- dva panely s kartami, históriou, obľúbenými, servermi, diskami a filtrom; rýchly náhľad medzerníkom, okno informácií klávesom Alt+Enter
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

Vymazanie alebo premenovanie kľúča, karty či externého disku vyžaduje `udisks2`, `exfatprogs` a `dosfstools` (a `ntfs-3g` na premenovanie zväzkov NTFS, `btrfs-progs` a `xfsprogs` na názvy btrfs a XFS; deb ich odporúča, appka ponúkne inštaláciu, ak chýbajú), prepis reči `whisper.cpp` a `ffmpeg` (voliteľné, nie sú pribalené).

Oproti macOS chýba len potvrdenie uloženého hesla odtlačkom prsta. Kontrola aktualizácií je
rovnaká ako na macOS: najviac raz denne jedna anonymná otázka na GitHub, vypína sa v Nastaveniach.
Nastavenia sú v `~/.config/rsync-commander`, logy v `~/.local/state/rsynccommander/logs`.

**Pre správcu projektu:** balíky `.deb` a `.tar.gz` vyrobí `./scripts/linux/package.sh` do `dist/`
(GitHub Actions ich nahráva aj ako artefakt `rsync-commander-linux-packages`), apt repozitár zostaví
a zverejní `./scripts/linux/apt-repo.sh --publish` (podpisový kľúč je v
`~/.config/rsync-commander-release/gnupg`).

## AppImage (Linux x86_64)

Jeden súbor, ktorý nesie vlastný Python a Qt (PySide6), takže nezávisí od balíkov Pythonu ani Qt vo vašej distribúcii.
Stiahnite `rsync-commander-<verzia>-linux-x86_64.AppImage` zo [stránky vydaní](https://github.com/Lacike007/rsync-commander/releases/latest) a spustite:

```sh
chmod +x rsync-commander-<verzia>-linux-x86_64.AppImage
./rsync-commander-<verzia>-linux-x86_64.AppImage
```

Terminálový príkaz je v tom istom súbore: `./rsync-commander-<verzia>-linux-x86_64.AppImage --rscc --help`
(alebo naň urobte symbolický odkaz s menom `rscc`).

**Čo berie z vášho systému** (v súbore to nie je):

- `rsync` a `ssh` (`openssh-client`) a ďalšie pomocné nástroje appky (bsdtar, 7z, pdfunite, …) z `PATH`, ako pri ostatných balíkoch;
- glibc 2.38 alebo novší (Ubuntu 24.04+, Debian 13+, Fedora 39+) a libcurl – rovnaký základ ako jadro v `.deb`;
- **FUSE** na pripojenie obrazu: `libfuse2` (Ubuntu 22.04+: `sudo apt install libfuse2t64`) alebo FUSE 3 – súčasný runtime
  funguje s oboma. Bez FUSE spustite s `--appimage-extract-and-run` (súbor sa rozbalí do dočasného priečinka, treba tam
  ~400 MB a nefunguje, ak je priečinok pripojený s `noexec`; FUSE je lepšie, lebo sa nič nerozbaľuje a nič nezostane
  na disku);
- systémové knižnice, ktoré Qt vždy potrebuje: OpenGL/EGL, fontconfig, libxkbcommon a na X11 `libxcb-cursor0`
  (`sudo apt install libxcb-cursor0`); na Waylande klientske knižnice Waylandu. Po rozbalení cez `--appimage-extract`
  vypíše chýbajúce knižnice `squashfs-root/AppRun --check-libs`.

**Nastavenia** ostávajú na obvyklých miestach (`~/.config/rsync-commander`, logy v `~/.local/state/rsynccommander`), takže
medzi AppImage, `.deb` a tar.gz sa dá prepínať bez straty. Súbor sa sám neinštaluje: položka v menu pribudne, až keď ju
pridá nástroj ako AppImageLauncher alebo „Integrovať“ v správcovi súborov.

**Aktualizácia:** Pomocník → Skontrolovať aktualizácie… oznámi novú verziu a otvorí stránku vydania; stiahnite nový
súbor a nahraďte ním starý (appka sa sama nenahrádza). Od verzie 3.5.1 súbor nesie aj informáciu o aktualizácii a
každé vydanie má vedľa neho súbor `.zsync`, takže nástroje ako
[AppImageUpdate](https://github.com/AppImage/AppImageUpdate) alebo [AppManager](https://github.com/kem-a/AppManager)
nájdu novú verziu a stiahnu len zmenené časti. AppImageUpdate navyše overí, že nový
súbor je podpísaný tým istým kľúčom ako ten váš; iné nástroje sa môžu spoliehať len na vydanie na GitHube. **Odstránenie:** zmažte súbor (nastavenia môžu ostať alebo sa
dajú zmazať v oboch priečinkoch vyššie).

Existuje len zostavenie pre x86_64. Od verzie 3.5.1 obraz nesie podpis GPG kľúčom apt repozitára (odtlačok vyššie);
pri spustení appky ho runtime nekontroluje. Porovnať môžete aj SHA-256 v poznámkach vydania. Čo je vnútri,
vypisuje `usr/share/doc/rsync-commander/THIRD-PARTY-NOTICES.txt` (`--appimage-extract` ho rozbalí).

## Prenosná verzia (Windows a Linux)

Nič sa neinštaluje: rozbaľte archív a spustite program, aj z USB kľúča. Pre macOS prenosná verzia nie je (zip pre Mac
beží z ľubovoľného priečinka aj tak).

**Čo stiahnuť** zo [stránky vydaní](https://github.com/Lacike007/rsync-commander/releases/latest):

| Súbor | Čo to je |
|---|---|
| `rsync-commander-<verzia>-windows-x64-portable.zip` | okno aj `rscc`, Windows 10 alebo 11, 64-bit |
| `rsync-commander-<verzia>-windows-x64-cli-portable.zip` | len terminál: `rscc` aj s dvojpanelovým rozhraním, bez okna, menšie |
| `rsync-commander-<verzia>-windows-arm64-portable.zip` | to isté pre Windows na ARM (ARM64), natívne |
| `rsync-commander-<verzia>-windows-arm64-cli-portable.zip` | len terminál, Windows na ARM (ARM64), natívne |
| `rsync-commander-<verzia>-linux-x86_64-portable.tar.gz` | okno aj `rscc`; z distribúcie treba python3 s PySide6 a cryptography, rsync a ssh |
| `rsync-commander-<verzia>-linux-x86_64-cli-portable.tar.gz` | len terminál; stačí python3, rsync a ssh |

**Ako spustiť:** archív rozbaľte kdekoľvek a spustite `Rsync Commander.exe` (Windows) alebo `./rsync-commander` (Linux);
v balíkoch len pre terminál `rscc.exe` alebo `./rscc` (`rscc ui` otvorí dva panely). Na kľúči s FAT32, ktorý nevie
označiť súbory ako spustiteľné, použite `sh ./rsync-commander` alebo `sh ./rscc`. Zip pre Windows nie je podpísaný,
takže SmartScreen pri prvom spustení varuje: **Ďalšie informácie → Spustiť aj tak**. V `README.txt` v archíve sú
balíky, ktoré treba doinštalovať na Linuxe.

**Kam idú dáta:** súbor `portable.txt` vedľa programu zapne prenosný režim. Nastavenia, obľúbené, logy prenosov,
dočasné kópie pri úprave súborov a modely na prepis reči ostávajú v priečinku `data` vedľa programu; do profilu
používateľa ani (na Windowse) do registra sa nezapíše nič. Len malý pomocník pre heslá SSH (a, keď kľúč nevie spúšťať
programy, kópia jadra) ide do súkromného dočasného priečinka relácie. Keď prekladáte súbory cez Ollamu, v profile
vznikne ešte prázdny súbor zámku (bez dát), aby si prenosná a nainštalovaná verzia Ollamu navzájom nezastavili. Zmažte `portable.txt` a program sa správa ako
bežná inštalácia. **Nastavenia → Zabezpečenie** ukážu priečinok s dátami a vedia pri zatvorení appky zmazať logy
dokončených prenosov (obsahujú názvy súborov a serverov).

**Obmedzenia:**

- Ukladanie hesiel k serverom je predvolene **vypnuté**, takže úschovňa hesiel počítača, do ktorého kľúč zapojíte,
  ostane nedotknutá; v Nastaveniach ho možno zapnúť, heslo potom ostane na tom počítači. Kľúče SSH a známe hostiteľské
  kľúče sa aj tak berú z `~/.ssh` toho počítača.
- Obľúbené na kľúči sa ukladajú relatívne ku kľúču, takže fungujú, aj keď kľúč dostane iné písmeno disku alebo bod
  pripojenia.
- Aktualizácie sa len oznamujú (appka povie, že vyšla nová verzia): stiahnite nový archív a rozbaľte ho cez priečinok;
  `data` zostane.

## Windows

Na Windowse je Rsync Commander to isté okno Qt ako na Linuxe, nad tým istým jadrom. rsync, ssh
a bsdtar sú pribalené (z [MSYS2](https://www.msys2.org); ich licencie sa inštalujú do
`engine\tools\share\licenses`), takže netreba inštalovať nič ďalšie. Windows 10 alebo 11, 64-bit.

**Windows na ARM (ARM64)** má vlastnú natívnu verziu: `rsync-commander-<verzia>-windows-arm64-setup.exe` (okno, `rscc` aj jadro sú ARM64; inštalátor sa na Windowse x64 odmietne spustiť). Pribalené rsync, ssh a bsdtar sú programy pre x64 z MSYS2 (ARM64 verzia neexistuje), ktoré Windows na ARM spúšťa emulovane; prenosy fungujú, no nie sú také rýchle ako natívne programy. Inštalátor pre x64 beží aj na ARM (všetko emulované). Aktualizácia jedným klikom (Pomocník → Skontrolovať aktualizácie…) sleduje verziu, ktorú používate: ARM64 appka sa aktualizuje na ARM64, x64 na x64; na prepnutie nainštalujte druhý súbor cez ňu.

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
- Prepis reči a `ffmpeg` (jeho `ffprobe` doplní údaje o videu a zvuku v okne informácií) sú voliteľné a nie sú pribalené; **Pomocník → Pomocné nástroje…** ukáže, ako ich doplniť.
- Aktualizácie: **Pomocník → Skontrolovať aktualizácie… → Aktualizovať teraz** stiahne nový inštalátor, overí jeho podpis,
  nainštaluje ho a appku znova spustí (od verzie 2.7.2; staršie verzie aktualizujete ručným spustením nového inštalátora).
