# Funkcie a použitie

**[English](FEATURES.md)** · Slovensky · [späť na README](../README.sk.md)

- kopírovanie, presun, zrkadlenie (`--delete`) a overenie kontrolnými súčtami
- pred prepísaním sa opýta: ukáže súbory, ktoré v cieli už sú a líšia sa, s veľkosťami na oboch stranách
- limit rýchlosti, ktorý sa dá meniť aj počas prenosu
- pozastavenie, zrušenie a naviazanie na prerušený prenos
- zostávajúci čas si appka počíta sama (spočiatku pesimisticky, ak časť cieľa už existuje); východzie priečinky ľavého a pravého panela a panel, ktorému zmizne disk (vytiahnutý kľúč), sa presunie do svojho východzieho priečinka s oznámením
- priebeh v okne (stavový riadok a rozbaliteľný výpis rsyncu), v okne Prenosy, v menu lište, na ikone v Docku a voliteľne v Termináli
- vytváranie, premenovanie a mazanie priečinkov priamo v paneloch, upraviteľné obľúbené priečinky
- **Prepísať a zmazať** (`F8`): súbory sa pred odstránením prepíšu – spoľahlivé na USB kľúčoch, pamäťových kartách a pevných diskoch; na SSD, súborových systémoch s kopírovaním pri zápise, sieťových diskoch a cloudových priečinkoch appka úprimne povie, že nezaručuje nič. Pozri [Prepísať a zmazať](HOWTO.sk.md#prepísať-a-zmazať)
- porovnanie priečinkov s náhľadom: pri každom súbore si zvolíte, či a ktorým smerom sa prenesie
- uložené úlohy (napr. pravidelná záloha na jeden klik), voliteľná fronta prenosov. Prenos, ktorý by zapisoval na to isté miesto ako bežiaci, počká vo fronte aj po voľbe *Spustiť hneď*, aby si nemohli navzájom prepísať súbory; rôzne položky do jedného priečinka bežia súbežne ďalej
- schránka ako vo Finderi (`⌘C`, `⌘V`, `⌥⌘V`), ťahanie myšou medzi panelmi aj z/do Findera
- karty v paneloch, história späť/vpred, rýchly filter, veľkosť priečinkov, hľadanie súborov, hromadné premenovanie, Terminál alebo SSH v otvorenom priečinku
- rozhranie v slovenčine, angličtine, češtine, francúzštine, španielčine a poľštine, prepínateľné za behu
- svetlý a tmavý vzhľad, alebo podľa systému; téma Norton / Volkov Commander (modré panely, žlté hlavičky, dvojitý rámik) a vlastné farby
- otváranie súborov v predvolených aplikáciách, náhľad medzerníkom (Quick Look), informácie o súbore alebo priečinku cez `⌘I`, úprava v editore cez F4 – aj súborov na serveri
- servery cez SSH: prehliadanie priamo v paneli, nahrávanie aj sťahovanie, kľúčové súbory, heslá v Kľúčenke macOS, import miest z FileZilly; sieťové disky SMB/AFP/NFS
- **Voľné miesto na serveri:** panel so serverom cez SSH ukáže v pätičke „voľné …“ ako lokálny priečinok (`df -Pk` cez to isté spojenie ssh, na pozadí, 30 s sa pamätá, po prenose sa zistí znova; ak server `df` nemá alebo neodpovie do 5 s, nezobrazí sa nič – aj v `rscc ui`). Pred nahraním viac, než `df` hlási ako voľné, príde upozornenie s *Pokračovať aj tak* – údaj je približný (kvóty, prepísané súbory), takže prenos nikdy nezakáže. Na Windowse každý príkaz používa vlastné spojenie, preto server, ktorý prijíma len heslo (bez kľúča), tam voľné miesto neukáže. Voľné miesto sa ukazuje aj pri USB kľúčoch, sieťových diskoch (na Linuxe aj GVFS) a pri otvorenom archíve je to disk, na ktorom leží; panel so zoznamom nič neukáže
- **Odpovedá server?** *Pripojiť sa k serveru* ukáže pri serveri farebnú bodku (odpovedá / neodpovedá / overuje sa…) – obyčajné TCP spojenie na jeho port SSH (2 s, bez prihlásenia, nič sa neposiela), na pozadí pri otvorení okna, pri zmene servera alebo portu a tlačidlom *Overiť znova*. Adresa a port sú tie, ktoré by použilo ssh (`ssh -G`, takže fungujú aj mená z `~/.ssh/config`); server za ProxyJump/ProxyCommand sa neskúša
- **zo servera na server:** v jednom paneli server A, v druhom server B, `F5` – rsync beží na A a posiela priamo na B (s pripnutým kľúčom servera B), alebo cez tento počítač, keď A na B nedosiahne. Pozri [Preniesť zo servera na iný server](HOWTO.sk.md#preniesť-zo-servera-na-iný-server)
- **Cloudové úložiská** (rclone, voliteľný externý nástroj): S3 a kompatibilné služby, OneDrive, Dropbox, Google Drive a Proton Drive (experimentálne) sa otvoria v paneli ako `cloud://nazov/priecinok` (Linux a Windows: Súbor → Cloudové úložisko…, Mac: Panel → Cloudové úložisko…; aj karta **Cloud** v okne *Pripojiť sa k serveru* a ponuka tlačidla priečinka). Google Drive cez rclone nemusí fungovať, o prihlásení rozhodujú Google a rclone ([tri spôsoby](HOWTO.sk.md)). Prihlásite sa sami v prehliadači; appka má vlastnú šifrovanú konfiguráciu rclone a jej heslo v kľúčenke systému. `F5` kopíruje oboma smermi s priebehom v Prenosoch a poctivým riadkom o výsledku: *overené kontrolným súčtom* sa napíše len vtedy, keď sa kontrolné súčty naozaj porovnali, inak *overená iba veľkosť*. Presun, zrkadlenie, plánované úlohy, úpravy, náhľad a AI s cloudom nefungujú a povedia to. V termináli `rscc cloud`. Pozri [Cloudové úložiská](HOWTO.sk.md#cloudové-úložiská-rclone)
- voliteľne bez ikony v menu lište – ako bežná appka v Docku
- **Nástroje:** porovnanie priečinkov aj súborov, hľadanie súborov a duplicít, hromadné premenovanie, zmena
  dátumu a atribútov, kontrolné súčty (SHA-256, SHA-1, MD5, SHA-512, CRC32), veľkosť priečinkov a čo zaberá
  miesto – aj na serveroch cez SSH
- **Naplánované prenosy a zálohy:** o 10 minút, v čase, každý deň, vo vybrané dni alebo každých N hodín;
  jedna aktuálna kópia, staré verzie bokom alebo snímky s dátumom (pevné odkazy, posledných N); pri nedostupnom
  serveri či disku to skúsi znova; počítač nezaspí (ani pri bežiacom prenose či vymazaní). Pozri [Naplánované prenosy](HOWTO.sk.md#naplánované-prenosy-a-zálohy)
- **Zálohy na disk:** vybrané priečinky sa po pripojení externého disku, USB kľúča alebo SD karty zálohujú
  automaticky, po otázke alebo ručne; obyčajné súbory, staršie verzie v `_verzie` (všetky alebo posledných N), zmazané
  súbory v zálohe ostávajú; bez šifrovania. Pozri [Zálohy na disk](HOWTO.sk.md#zálohy-na-disk)
- **Poslať do TV alebo projektora** (bez kábla): videá, hudba, fotky, PDF a prezentácie (PPTX/ODP cez LibreOffice, ak je nainštalovaný; na Macu súbor z Keynote uložte ako PDF) idú do DLNA/UPnP televízorov a projektorov a do Chromecastu (aj televízory a soundbary s vstavaným Chromecastom) v tej istej sieti; zariadenia sa nájdu samy. Ponuka Panel (macOS) alebo Nástroje a kontextová ponuka (Linux, Windows) → *Poslať do TV alebo projektora…*; v `rscc ui` ponuka F9; v termináli `rscc cast [--to NÁZOV|IP] [--transcode] SÚBOR...` a `rscc cast --list`. Prehrávanie sa ovláda z počítača: pozastaviť/prehrať, ±10 s, ±1 min, skok na čas, predchádzajúca/ďalšia položka, hlasitosť, stlmenie, stop (klávesy medzerník, ←/→, ↓/↑, +/-, m, n/p, Esc). Prezentácie idú ako snímky. Čo zariadenie neprehrá, prevedie ffmpeg (políčko *Previesť pre TV*; po chybe DLNA jeden automatický pokus). Súbory sa podávajú len tomu zariadeniu, z jednorazovej náhodnej adresy a len vybrané; malý webový server sa zastaví so Stop, pred stlačením Poslať nič nepočúva. Firewall systému sa môže opýtať na povolenie prichádzajúcich spojení. Pre projektory, ktoré vedia len Miracast, je *Zrkadliť obrazovku…* (Windows: Win+K; AirPlay na Macu; GNOME Network Displays na Linuxe). Na Macu si posielanie vyžaduje Python 3, rovnako ako MCP. Pozri [Prezentovať na TV alebo projektore](HOWTO.sk.md#prezentovať-na-tv-alebo-projektore-bez-kábla)
- **Zvukové stopy a titulky vo videu** (MKV, MKA, MKS, WebM): označte jeden súbor (alebo viac – pozri nižšie) → pravé tlačidlo → **Rýchle akcie → Zvukové stopy a titulky…** (Mac), alebo rovnaká položka v rýchlych akciách okna na Linuxe a Windowse. Okno vypíše všetky stopy (typ, jazyk, kodek, názov, príznaky predvolená a vynútená); odškrtnite dabingy a titulky, ktoré nechcete, a vyberte, ktorý zvuk a ktoré titulky sú predvolené. *Uložiť upravený súbor* vytvorí vedľa originálu nový „názov (upravené).mkv“ (nikdy nič neprepíše; obsadené meno dostane „(upravené 2)“), *Uložiť titulky zvlášť* vytiahne zaškrtnuté titulky do „názov.cs.srt“ (podľa kodeku aj „.ass“, „.sup“ …) vedľa videa. Práca beží ako riadok v **Prenosoch** na každom systéme (pruh priebehu a Stop; hlavné okno ostáva použiteľné; ukončenie appky či vysunutie disku na ňu počká) a možno ju zrušiť (nedokončený súbor sa zmaže). **Viac videí naraz:** označte viac súborov MKV a vyberte *Zvukové stopy a titulky (n)…* – jedno okno vypíše jazyky nájdené vo všetkých videách (s počtom videí), zaškrtnete jazyky zvuku a titulkov na ponechanie, vyberiete predvolený jazyk zvuku, či ponechať video a či uložiť titulky aj zvlášť; videá sa potom spracujú jedno po druhom v jednom riadku Prenosov („Video 2/5“), video, z ktorého by neostala žiadna zvuková stopa, sa preskočí a oznámi, Stop ukončí aktuálne video aj zvyšné (hotové ostanú). Potrebuje voľný MKVToolNix (GPL; macOS `brew install mkvtoolnix`, Linux `sudo apt install mkvtoolnix`, Windows `winget install MoritzBunkus.MKVToolNix`), ktorý appka len volá a nepribaľuje; bez neho položka menu vysvetlí, čo chýba, a ponúkne inštaláciu. V termináli: `rscc mkv info|keep|subs SÚBOR...` (vyberiete jazyky zvuku a titulkov, ktoré ostanú, alebo uložíte titulky; nový súbor vedľa videa), v `rscc ui` F9 → *Zvukové stopy a titulky…*
- **Nástroje PDF** (rýchle akcie → **PDF**, pre označené PDF): rozdeliť na jeden súbor na stranu, vybrať strany (`1-3,7`), otočiť (90/180/270 °, všetky alebo vybrané strany), zmenšiť (kvalita malá / stredná / na tlač; treba Ghostscript, ak je nainštalovaný), zamknúť heslom na otvorenie (pýta sa dvakrát) a odomknúť (zadáte aktuálne heslo). Výsledok je nový súbor vedľa originálu (`zmluva (strany 1-3).pdf`, `zmluva – strany/zmluva 01.pdf`), nič sa neprepíše; heslo sa nikdy neobjaví v príkazovom riadku. V termináli: `rscc pdf split|pages|rotate|compress|lock|unlock|info SÚBOR...` (heslo len na výzvu alebo cez `--password-stdin`, nikdy ako argument), v `rscc ui` F9 → *PDF…*. Pozri [Nástroje PDF](HOWTO.sk.md#nastroje-pdf)
- **Pre sieťové zariadenia:** sériová konzola cez USB kábel a TFTP na nahratie či stiahnutie (firmvér, konfigurácie)
- **Vymazať celý USB kľúč, kartu alebo externý USB disk:** vyberiete spôsob. *Len naformátovať (rýchle)* vytvorí nový prázdny súborový systém exFAT/FAT32; pôvodné dáta sa obnovovacími nástrojmi dajú získať späť. *Prepísať celé zariadenie a naformátovať (pomalé, predvolené)* najprv prepíše každý sektor nulami; obnova dát sa tým čo najviac sťaží, ale pri flash pamäti sa úplné zmazanie zaručiť nedá. Ponúkajú sa externé USB zariadenia a karty (USB kľúče, karty, externé pevné disky a SSD), nikdy interné, systémové ani zálohové disky; na všetkých troch systémoch do 2 TiB (menu Nástroje; `rscc wipe-device`)
- **Premenovať USB kľúč, kartu alebo externý USB disk:** zmení sa len meno zväzku, nič iné – žiadne formátovanie, súbory ostanú. Vyberiete zväzok, napíšete nové meno (okno ho kontroluje podľa pravidiel súborového systému: FAT ho zmení na veľké písmená, najviac 11 znakov) a hotovo. Funguje na pripojenom zväzku (na Linuxe sa FAT, exFAT, NTFS a XFS na chvíľu odpoja a znova pripoja); panel, ktorý ho ukazuje, ho nasleduje pod novým menom. Zväzok len na čítanie (chránený proti zápisu), zamknutý (šifrovaný) alebo systémový oddiel sa odmietne s dôvodom, na macOS aj NTFS (na Linuxe a vo Windowse sa NTFS premenovať dá) (menu Nástroje; `rscc label-device`)
- **Zoznamy v paneli:** výsledky hľadania, duplicity, rozdiely z porovnania priečinkov alebo textový zoznam ciest (menu Panel na macOS, Súbor na Linuxe a Windowse → *Otvoriť zoznam súborov…*) ako panel, z ktorého sa dá kopírovať, presúvať či mazať
- **Preklad offline** (menu AI alebo pravé tlačidlo → *Preložiť…*): dokumenty a titulky (txt, md, srt, vtt, docx, odt, epub), titulky vo videu MKV (stopu vyberiete, výsledok je `Video.sk.srt`) a text z PDF a obrázkov (výsledok je `.txt`) preloží model bežiaci lokálne v Ollame do ktoréhokoľvek z 51 jazykov; nič neopustí počítač a originál sa nikdy neprepíše. Preklad sa priebežne ukladá, dá sa pozastaviť, uložiť čiastočne a pokračovať. Okno prekladu ukazuje text naživo, so Zastaviť, Pokračovať a uložením doterajšieho prekladu. Ollamu aj modely sa dajú nainštalovať z appky, nikdy bez vášho potvrdenia; modely a predvolené voľby sú v Nastavenia → AI → Preklad. `rscc translate`. Pozri [Preklad súborov bez internetu](HOWTO.sk.md#preklad-súborov-bez-internetu) Pre každý jazyk môžete mať vlastný slovník mien a odborných výrazov.
- **AI** (vlastné menu v hornej lište): otázky k označeným súborom pre Claude, ChatGPT alebo Gemini, AI agent (Claude Code, Gemini CLI,
  Codex) v priečinku, alebo vlastný kľúč API a odpovede priamo v appke – aj „čo s označenými“ (AI navrhne bezpečné
  kroky ako ZIP, PDF, nový priečinok; nič sa nespustí, kým to neskontrolujete); prepis reči na text cez lokálne nainštalovaný whisper (modely sa sťahujú a spravujú v Nastaveniach → AI → Prepis reči); Claude Desktop a Claude Code môžu
  Rsync Commander používať ako nástroj cez MCP (`rscc mcp`: „zálohuj Dokumenty na server a over to“, „ktorý prenos
  dnes zlyhal a prečo?“)
- **Time Machine (len Mac):** pripojený disk, ktorý je cieľom Time Machine, ponúka v ponuke diskov *Zálohovať teraz*, *Zastaviť zálohovanie* a *Otvoriť zálohy*; zo záloh sa dá kopírovať von, nikdy dovnútra. **Vysunutie** vysunie všetky zväzky jedného disku spolu a keď disk niečo drží, napíše, ktorý program ho používa (aj Windows má menu Vysunúť). Po vysunutí appka zeleným pásom v paneli jasne povie, ktoré zväzky sa úspešne odpojili
- **Funkcie a doplnky** (menu Pomocník): jedno okno zoraďuje voliteľné funkcie podľa toho, čo chcete robiť, ukáže, či je každá pripravená alebo čo chýba, chýbajúce programy nainštaluje až po zobrazení presného príkazu a vašom potvrdení a vie skryť menu skupín, ktoré nepoužívate; inštalátor pre Windows má na to vlastnú stránku. **Pomocné nástroje** ukazujú verziu každého nástroja, označia nástroje pod najnižšou bezpečnou verziou, ponúknu *Aktualizovať* cez správcu balíkov a *Skontrolovať novšie verzie* (týždenná kontrola je voliteľná a predvolene vypnutá) a dovolia vybrať vlastnú cestu k ľubovoľnému pomocnému programu (*Vybrať cestu…*, `rscc tools path`), ktorá sa overí z hľadiska bezpečnosti. Krátka prehliadka pri prvom spustení a *Čo je nové* po aktualizácii sa dajú znovu otvoriť z menu Pomocník. Pozri [Funkcie a doplnky](HOWTO.sk.md#funkcie-a-doplnky)
- **V termináli:** `rscc` (na linuxových serveroch balík `rsync-commander-cli`) – kopírovanie, presun, zrkadlenie a
  overenie zo skriptu alebo z cronu, s tým istým jadrom, obľúbenými položkami a heslami ako okno, napr.
  `rscc copy ~/Foto +zaloha`; `rscc rm` maže do Koša, natrvalo alebo s prepísaním; `rscc ui` otvorí dva panely ako v mc (fronta, archívy ako priečinky, porovnanie, hromadné premenovanie, duplikáty). Pozri [Terminál a skripty](HOWTO.sk.md#terminál-a-skripty-rscc) a `man rscc`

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
| `medzerník` alebo `⌘Y` | náhľad (Quick Look) ako vo Finderi (pri priečinkoch, MKV a súboroch, ktoré Quick Look nezobrazí, sa otvorí okno informácií) |
| `⌘I` | informácie o označenom súbore alebo priečinku: veľkosť, dátumy, oprávnenia, disk; veľkosť a počty v priečinku, dĺžka a stopy videa (s ffmpeg), rozmery obrázka; pri priečinku, ktorý je git pracovný strom, oddiel Git (vetva, upstream a predstih/zaostávanie podľa posledného fetch, počty zmenených/pripravených/nesledovaných súborov, posledný commit – nikdy nerobí fetch, nespúšťa vlastné filtre ani hooky repozitára, len miestne priečinky). Na Linuxe a Windowse `Alt+Enter` |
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
  shellu nefungujú. Postup je v [návode](HOWTO.sk.md#pripojiť-sa-k-serveru-ssh--sftp).
- **Archívy** sa otvárajú ako priečinky (Enter alebo dvojklik na zip, tar.gz, 7z, rar …). Sú
  len na čítanie: dá sa v nich prechádzať, otvárať súbory a kopírovať položky von cez F5,
  ťahaním myšou alebo ⌘C/⌘V. Pozri [návod](HOWTO.sk.md#otvoriť-archív-ako-priečinok).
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
