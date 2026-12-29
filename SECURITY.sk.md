# Bezpečnosť

**[English](SECURITY.md)** · Slovensky · [späť na README](README.sk.md)

## Nahlásenie zraniteľnosti

Zraniteľnosť prosím nenahlasujte verejným issue. Použite súkromné hlásenie zraniteľností na GitHube: otvorte kartu **Security** repozitára a zvoľte **Report a vulnerability**.
Hlásenie zostane súkromné, kým nevyjde oprava.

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
- **Vymazanie celého USB kľúča, karty alebo externého disku:** ponúkajú sa len USB kľúče, pamäťové karty a externé
  USB disky do 2 TiB – nikdy interný ani systémový disk, oddiel či live médium. Vyberáte medzi rýchlym formátovaním
  (staré dáta sa dajú ešte obnoviť) a prepísaním všetkého. Identita zariadenia (sériové číslo, veľkosť, model, oddiely)
  sa znova overí tesne pred každým deštruktívnym krokom; potvrdzujete malým súčtom po tom, čo uvidíte celý riadok
  zariadenia, a príkazový riadok (`--yes`) musí presne pomenovať, ktoré zariadenie sa maže. Premenovanie zväzku
  (`rscc label-device`) mení len názov, nikdy dáta, a ponúka presne tie isté zariadenia.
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
- **Appka prenáša GNU rsyncom, nikdy `openrsync`** (na Macu má vlastný, alebo použije novší z Homebrew).
  S GNU rsyncom sa názvy na serveri posielajú chránene (`-s`).
- **Server s `openrsync` alebo starým rsyncom** (napríklad iný Mac) odovzdáva cestu shellu, preto appka odmietne
  cesty na serveri, ktoré obsahujú medzery alebo špeciálne znaky; taký názov sa nikdy nevykoná. Prehliadanie týchto
  priečinkov funguje (riadne uzavretý `ls` cez SSH). Keď je `openrsync` na ktorejkoľvek strane, prebehne len
  **obyčajné kopírovanie**: presun, zrkadlenie (aj každé `--delete…`), staršie verzie, „preskočiť existujúce“ a „len
  novšie“ appka odmietne skôr, než niečo spustí, lebo `openrsync` pri nich vie stratiť súbory. Kópie idú bez
  rozšírených atribútov a appka to povie. Tieto obmedzenia odstráni GNU rsync 3.1 alebo novší na serveri.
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
  cez F5 si značku nesú tiež (nie na server, ktorého rsync rozšírené atribúty neprijíma). Symbolický odkaz vnútri archívu sa nikdy neotvára, len kopíruje ako odkaz.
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
- **Bez vašej žiadosti sa appka pripája len kvôli kontrole aktualizácií.** Pri štarte, najviac raz za deň, sa spýta
  verejného API GitHubu na posledné vydanie (`api.github.com`, bez účtu a bez identifikátorov; GitHub vidí vašu IP
  adresu ako pri návšteve stránky) a stiahne malý podpísaný manifest aktualizácie z toho vydania. Na macOS a Linuxe
  sama nesťahuje ani neinštaluje žiadnu aktualizáciu – len ponúkne otvoriť stránku vydania (na Linuxe
  nainštalovanom z apt repozitára a na Windowse vie aktualizáciu na požiadanie nainštalovať, pozri
  [Inštalácia](docs/INSTALL.sk.md)). Vypnete to v Nastaveniach („Raz denne skontrolovať, či vyšla nová verzia“);
  **Skontrolovať aktualizácie…** v menu funguje na požiadanie aj potom. Týždenná kontrola novších verzií pomocných
  programov je predvolene vypnutá.
- **Ostatné spojenia vznikajú len vtedy, keď funkciu použijete:** vaše servery, služby AI (po kliknutí na Odoslať),
  cloudové úložisko, TV alebo projektor vo vašej sieti a sťahovania, ktoré potvrdíte (modely na prepis a preklad,
  pomocné programy).
- **Preklad offline:** text ide len do Ollamy na tomto počítači (`127.0.0.1`); modely označené ako cloudové appka
  odmietne. Ollamu nainštaluje a model stiahne len po vašom potvrdení. Na počítači zdieľanom s inými používateľmi
  by port Ollamy mohol obsadiť program iného používateľa a text dostať – tam si najprv spustite vlastnú Ollamu.
- **Cloudové úložiská (rclone):** prihlasujete sa sami v prehliadači; appka má vlastnú šifrovanú konfiguráciu rclone
  s heslom v systémovej kľúčenke, overuje, že program rclone nemohol vymeniť iný používateľ, a aplikáciám AI
  (`rscc mcp`) prístup do cloudu nedáva.
- **Pomocné programy** sa inštalujú a aktualizujú len po potvrdení zobrazeného príkazu. Vlastnú cestu k programu
  appka prijme len vtedy, keď ho nemôže zmeniť nikto okrem vás alebo správcu (pozri
  [Návody](docs/HOWTO.sk.md)).
- **Zbaliť do ZIP / 7z / tar.gz** neukladá do archívu meno vášho účtu ani skupiny, ani rozšírené
  atribúty macOS (napríklad adresu, odkiaľ bol súbor stiahnutý). Archív vzniká najprv v skrytom
  priečinku a potom dostane voľné meno bez prepisovania, takže ho odkaz podstrčený pod týmto
  menom v zdieľanom priečinku nepresmeruje inam.
- **Appka nie je podpísaná** certifikátom Apple. Ak ju nechcete spúšťať ako stiahnutý
  binárny súbor, zostavte si ju zo zdrojového kódu.

Bezpečnostné problémy prosím hláste súkromne, ako popisuje [Nahlásenie zraniteľnosti](#nahlásenie-zraniteľnosti).
