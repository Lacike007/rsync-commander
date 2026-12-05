<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Dvojpanelový správca súborov pre macOS postavený nad `rsync`, s napojením na kontextové menu
Findera a priebehom v menu lište.

**[English](README.md)** · Slovensky

**❓ [Návod](docs/HOWTO.sk.md)** – postupy krok za krokom: kopírovanie na externý disk,
bezpečný presun, záloha zrkadlením, overenie, SSH, obľúbené, riešenie problémov. Ten istý
návod otvára tlačidlo **?** v okne appky.

- kopírovanie, presun, zrkadlenie (`--delete`) a overenie kontrolnými súčtami
- pred prepísaním sa opýta: ukáže súbory, ktoré v cieli už sú a líšia sa, s veľkosťami na oboch stranách
- limit rýchlosti, ktorý sa dá meniť aj počas prenosu
- pozastavenie, zrušenie a naviazanie na prerušený prenos
- priebeh v okne (stavový riadok a rozbaliteľný výpis rsyncu), v okne Prenosy, v menu lište, na ikone v Docku a voliteľne v Termináli
- vytváranie, premenovanie a mazanie priečinkov priamo v paneloch, upraviteľné obľúbené priečinky
- porovnanie priečinkov s náhľadom: pri každom súbore si zvolíte, či a ktorým smerom sa prenesie
- uložené úlohy (napr. pravidelná záloha na jeden klik), voliteľná fronta prenosov
- schránka ako vo Finderi (`⌘C`, `⌘V`, `⌥⌘V`), ťahanie myšou medzi panelmi aj z/do Findera
- karty v paneloch, história späť/vpred, rýchly filter, veľkosť priečinkov, hľadanie súborov, hromadné premenovanie, Terminál alebo SSH v otvorenom priečinku
- svetlý a tmavý vzhľad, alebo podľa systému; téma Norton / Volkov Commander (modré panely, žlté hlavičky, dvojitý rámik) a vlastné farby
- otváranie súborov v predvolených aplikáciách, náhľad medzerníkom (Quick Look), úprava v editore cez F4 – aj súborov na serveri
- slovenčina a angličtina, prepínateľné za behu
- servery cez SSH: prehliadanie priamo v paneli, nahrávanie aj sťahovanie, kľúčové súbory, heslá v Kľúčenke macOS, import miest z FileZilly; sieťové disky SMB/AFP/NFS
- voliteľne bez ikony v menu lište – ako bežná appka v Docku

## Čo je potrebné

| Čo | Potrebné | Poznámka |
|---|---|---|
| macOS | 13 alebo novší, Apple Silicon alebo Intel | |
| rsync na Macu | **netreba nič inštalovať** – appka funguje s `openrsync` vstavaným v macOS | obmedzene: priebeh je len odhad a cesty na serveri s medzerami či špeciálnymi znakmi odmietne |
| rsync 3.1 alebo novší | **odporúčaný** (`brew install rsync`) | appka jeho inštaláciu ponúkne pri prvom spustení, pozri [Inštalácia rsyncu](#inštalácia-rsyncu) |
| Homebrew | len na inštaláciu novšieho rsyncu | tlačidlo *Nainštalovať* ho doinštaluje, ak chýba |
| Pre servery | prístup na server cez SSH a `rsync` nainštalovaný **na serveri** | veľkosť priečinkov, hľadanie a hromadné premenovanie používajú aj bežné `du`, `find`, `mv` a `stat` na serveri |
| Na zostavenie zo zdrojákov | Command Line Tools (`xcode-select --install`) | plný Xcode netreba |

Nič ďalšie netreba – appka nemá iné závislosti a sama nič neinštaluje.

## Inštalácia

### Hotová appka

1. Stiahnite `RsyncCommander.zip` z [posledného vydania](https://github.com/Lacike007/rsync-commander/releases/latest)
   a rozbaľte ho. Appka beží na Apple Silicon aj Inteli, macOS 13 alebo novší.
   Od verzie 2.4 je pri každom vydaní v poznámkach kontrolný súčet SHA-256 zipu
   (aj ako súbor `RsyncCommander.zip.sha256`); porovnajte ho s `shasum -a 256 RsyncCommander.zip`.
2. Presuňte `Rsync Commander.app` do priečinka Aplikácie. Do verzie 2.2 sa appka volala
   `RsyncFinder.app`; pri prechode na novšiu ju zmažte. Nastavenia a obľúbené miesta sa
   pri prvom spustení prevezmú.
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

**Obľúbené:** pravý klik na priečinok → *Pridať do obľúbených* alebo *Odobrať z obľúbených*;
ak tam priečinok už je, menu to ukáže. Pravý klik do prázdneho miesta sa týka priečinka,
ktorý je v paneli práve otvorený. Tlačidlo s priečinkom vľavo od cesty otvára zoznam
obľúbených, pripojených diskov a naposledy použitých cieľov; dá sa tam aj obnoviť predvolený
zoznam a cez *Upraviť obľúbené…* zmeniť názov, cestu, a pri serveri aj adresu, používateľa,
port a kľúčový súbor. V kontextovom menu je aj Premenovať, Zmazať a Nový priečinok.

**Jazyk:** rozhranie je po slovensky a po anglicky. Predvolene sa riadi jazykom systému;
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
- **Presun** zmaže v zdroji aj súbory `.DS_Store` (ak je zapnuté ich vynechávanie), aby
  po ňom neostávali zdanlivo prázdne priečinky.
- Ak položky v menu Findera nevidno: Nastavenia systému → Klávesnica → Klávesové skratky →
  Služby → Súbory a priečinky, prípadne `killall Finder`.
- Logy sú v `~/Library/Logs/RsyncCommander/`.

## Bezpečnosť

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
  ktorý už beží pod vaším účtom, sa žiadna appka úplne neochráni; toto zatvára prakticky
  použiteľné cesty.)
- **O heslo sa smie pýtať len ssh, ktoré appka sama spustila**: appka overí, že pýtajúci sa
  proces je jej vlastný potomok, takže kľúč odpozorovaný z iného procesu je nanič.
  V Nastaveniach sa dá navyše zapnúť **Touch ID alebo heslo k Macu** pred každým použitím
  uloženého hesla. Najbezpečnejšie prihlásenie je aj tak kľúč SSH namiesto hesla.
- **Kľúč servera** sa overuje ako pri bežnom ssh; pri neznámom serveri sa appka opýta.
- **Názov servera musí byť bežný názov**: písmená, číslice, bodky, pomlčky, prípadne
  `user@`. Adresu začínajúcu pomlčkou appka odmietne všade (pole s cestou, okno Pripojiť,
  obľúbené, import z FileZilly, uložené úlohy), lebo ssh by ju pochopilo ako prepínač.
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
```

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

## Licencia a príspevky

[MIT](LICENSE) – kód môžete voľne používať, upravovať aj šíriť, stačí ponechať text licencie.
Forky a pull requesty sú vítané.

Máte nápad, čo vylepšiť, alebo niečo nefunguje?

- [Návrh alebo chyba](https://github.com/Lacike007/rsync-commander/issues/new/choose) – cez Issues
- [Otázka alebo komentár](https://github.com/Lacike007/rsync-commander/discussions) – cez Discussions

