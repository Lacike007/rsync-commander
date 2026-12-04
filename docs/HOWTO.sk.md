# Rsync Commander – návod

**[English](HOWTO.md)** · Slovensky · [späť na README](../README.sk.md)

Postupy pre bežné úlohy, krok za krokom.

- [Prvé spustenie](#prvé-spustenie)
- [Ako sa v okne orientovať](#ako-sa-v-okne-orientovať)
- [Skopírovať priečinok na externý disk](#skopírovať-priečinok-na-externý-disk)
- [Presunúť súbory a mať istotu, že sa nič nestratilo](#presunúť-súbory-a-mať-istotu-že-sa-nič-nestratilo)
- [Zálohovať priečinok zrkadlením](#zálohovať-priečinok-zrkadlením)
- [Overiť, či je kópia v poriadku](#overiť-či-je-kópia-v-poriadku)
- [Vyskúšať si to nanečisto](#vyskúšať-si-to-nanečisto)
- [Obmedziť rýchlosť](#obmedziť-rýchlosť)
- [Sledovať, pozastaviť alebo zrušiť prenos](#sledovať-pozastaviť-alebo-zrušiť-prenos)
- [Pokračovať v prerušenom prenose](#pokračovať-v-prerušenom-prenose)
- [Kopírovať na server cez SSH](#kopírovať-na-server-cez-ssh)
- [Obľúbené priečinky](#obľúbené-priečinky)
- [Otvoriť súbor alebo si pozrieť náhľad](#otvoriť-súbor-alebo-si-pozrieť-náhľad)
- [Nový priečinok, premenovanie, mazanie](#nový-priečinok-premenovanie-mazanie)
- [Vynechať niektoré súbory](#vynechať-niektoré-súbory)
- [Zmeniť jazyk](#zmeniť-jazyk)
- [Keď niečo nejde](#keď-niečo-nejde)

## Prvé spustenie

1. Spustite `RsyncFinder.app`. V menu lište hore sa objaví ikona s dvoma panelmi a šípkou.
2. Kliknite na ikonu → **Otvoriť okno s panelmi…**
3. Ak appka ponúkne inštaláciu novšieho rsyncu, odporúčame ju potvrdiť – s rsyncom vstavaným
   v macOS je priebeh len orientačný. Podrobnosti sú v [README](../README.sk.md#inštalácia-rsyncu).
4. Keď prvýkrát otvoríte Dokumenty, Plochu alebo externý disk, macOS sa opýta na povolenie.
   Potvrďte ho – okno sa potom samo vráti dopredu.

Okno otvoríte aj z Findera: označte súbory alebo priečinky → pravý klik → **Služby** →
*Rsync: Kopírovať do…* Priečinok sa otvorí v ľavom paneli a položky budú už označené.

## Ako sa v okne orientovať

- **Dva panely** vedľa seba, každý ukazuje jeden priečinok.
- **Aktívny panel** má modrý rámik. Je to **zdroj**. Druhý panel je **cieľ**.
- Šípka na tlačidlách (napr. *Kopírovať →*) ukazuje, ktorým smerom sa bude prenášať.
- Panel prepnete klávesom `Tab` alebo kliknutím doň.
- Do priečinka vojdete klávesom `Enter` alebo dvojklikom, o úroveň vyššie klávesom `⌫`.
- Súbor sa klávesom `Enter` alebo dvojklikom otvorí v predvolenej aplikácii, `medzerník` ukáže náhľad.
- Viac položiek označíte s `⌘` alebo `⇧`, ako vo Finderi.
- Spodný riadok okna ukazuje stav poslednej úlohy.

## Skopírovať priečinok na externý disk

1. V ľavom paneli nájdite priečinok, ktorý chcete kopírovať, a označte ho.
2. Prejdite do pravého panela (`Tab`), kliknite na tlačidlo s priečinkom vľavo od cesty
   a v časti **Disky** vyberte externý disk. Otvorte v ňom cieľový priečinok.
3. Vráťte sa do ľavého panela (`Tab`).
4. Kliknite **Kopírovať →** alebo stlačte `F5`.

Priečinok sa skopíruje *do* cieľa, čiže vznikne `cieľ/názov-priečinka`. V cieli sa nič nemaže
a súbory, ktoré tam už sú a zhodujú sa, sa preskočia – kopírovanie preto môžete pokojne
spustiť znova.

Ak je zapnuté **Po prenose overiť**, po skopírovaní prebehne druhý prechod, ktorý porovná
kontrolné súčty. Až potom úloha skončí ako *✓ Hotovo*.

## Presunúť súbory a mať istotu, že sa nič nestratilo

1. Nechajte zapnuté **Po prenose overiť** (pod panelmi).
2. Označte položky v aktívnom paneli, v druhom otvorte cieľ.
3. Kliknite **Presunúť →** alebo stlačte `F6` a potvrďte.

Poradie je: skopírovať → overiť kontrolnými súčtami → až potom zmazať zo zdroja. Ak overenie
nájde rozdiel, úloha zlyhá a **zdroj ostane nedotknutý**.

Ak overenie vypnete, zdrojové súbory sa mažú priebežne hneď po prenesení.

## Zálohovať priečinok zrkadlením

Zrkadlenie urobí z cieľa presnú kópiu zdroja. Na rozdiel od kopírovania **v cieli zmaže to,
čo v zdroji už nie je**.

Celý priečinok proti celému priečinku:

1. V ľavom paneli **vojdite** do zdrojového priečinka (napr. `Fotky`).
2. V pravom paneli **vojdite** do záložného priečinka (napr. `/Volumes/Zaloha/Fotky`).
3. V ľavom paneli nič neoznačujte (klik do prázdneho miesta zruší označenie).
4. Kliknite **Zrkadliť →**.
5. V upozornení zvoľte **Najprv skúška nanečisto**. Otvorí sa Terminál a vypíše, čo by sa
   skopírovalo a čo zmazalo (riadky `deleting …`).
6. Ak výpis sedí, kliknite **Zrkadliť →** znova a zvoľte **Zrkadliť**.

Ak v zdroji položky označíte, zrkadlia sa len tie – a mazať sa bude iba vnútri rovnomenných
priečinkov v cieli.

> Pozor na smer. Zrkadlenie prázdneho priečinka do plného ten plný vyprázdni. Vždy sa pozrite,
> ktorý panel má modrý rámik a kam ukazuje šípka.

## Overiť, či je kópia v poriadku

1. V jednom paneli otvorte originál, v druhom kópiu.
2. Aktívny nech je panel s originálom, bez označenia (porovná sa celý obsah), alebo označte
   len položky, ktoré vás zaujímajú.
3. Kliknite **Overiť →**.

Nič sa nekopíruje ani nemení. Na konci sa zobrazí buď *Zdroj a cieľ sa zhodujú*, alebo zoznam
rozdielov. Riadok začínajúci `>f` znamená súbor, ktorý v kópii chýba alebo sa líši.

Overenie číta celý obsah všetkých súborov na oboch stranách, pri veľkých dátach trvá dlho.
Súbory, ktoré sú v kópii *navyše*, overenie nehlási – tie ukáže skúška zrkadlenia nanečisto.

## Vyskúšať si to nanečisto

1. Zaškrtnite **Skúška nanečisto** pod panelmi.
2. Spustite ľubovoľnú akciu (Kopírovať, Presunúť, Zrkadliť).

Otvorí sa Terminál so zoznamom toho, čo by sa prenieslo alebo zmazalo. Na disku sa nič
nezmení. Zaškrtnutie sa po spustení samo vypne, takže ďalšia akcia už pobeží naostro.

## Obmedziť rýchlosť

**Pred spustením:** do poľa **Limit** pod panelmi napíšte rýchlosť v MB/s. `0` znamená bez
limitu.

**Počas prenosu:** ikona v menu lište → úloha → **Limit rýchlosti** → vyberte hodnotu.
Prenos sa na okamih preruší a hneď naviaže s novým limitom.

Hodí sa to, keď kopírovanie spomaľuje sieť alebo zvyšok počítača.

## Sledovať, pozastaviť alebo zrušiť prenos

- **Menu lišta:** pri ikone vidno percentá a rýchlosť.
- **Okno:** spodný riadok ukazuje fázu, percentá, rýchlosť a zostávajúci čas.
- **Terminál:** zaškrtnite **Priebeh v Termináli** pred spustením, alebo počas prenosu zvoľte
  ikona → úloha → **Zobraziť priebeh v Termináli**. Uvidíte každý prenášaný súbor.

Zatvorenie okna Terminálu ani `Ctrl-C` v ňom prenos **nepreruší** – je to len náhľad.

Ovládanie úlohy je v menu ikony → úloha:

| Položka | Čo spraví |
| --- | --- |
| Pozastaviť / Pokračovať | zastaví prenos a neskôr pokračuje od toho istého miesta |
| Limit rýchlosti | zmení limit za behu |
| Otvoriť log | celý výpis rsyncu v textovom súbore |
| Ukázať cieľ vo Finderi | otvorí cieľový priečinok |
| Zrušiť úlohu | ukončí prenos |

Po skončení príde upozornenie. Pri chybe alebo rozdieloch pri overení sa zobrazí okno
s podrobnosťami a tlačidlom na otvorenie logu.

## Pokračovať v prerušenom prenose

Keď prenos zrušíte, vypadne disk alebo sa preruší sieť, stačí tú istú akciu **spustiť znova**
s rovnakým zdrojom a cieľom. Hotové súbory sa preskočia a rozpracovaný súbor naviaže tam, kde
skončil (voľba *Naviazať na čiastočné súbory* v *Ďalších voľbách*, predvolene zapnutá).

## Kopírovať na server cez SSH

1. Overte si, že sa na server prihlásite kľúčom bez hesla: v Termináli musí
   `ssh user@server` prejsť bez pýtania hesla. (Appka heslo zadať nevie.)
2. V paneli, ktorý má byť cieľom, kliknite do poľa s cestou, napíšte
   `user@server:/cesta/na/serveri` a stlačte `Enter`.
3. Panel ukáže, že ide o vzdialené umiestnenie – jeho obsah sa nezobrazuje.
4. Prepnite sa do druhého panela, označte položky a kliknite **Kopírovať →**.

Tipy:

- Pri pomalej linke zapnite **Kompresia (-z)** v *Ďalších voľbách*.
- Iný port: do poľa **Vlastné parametre** napíšte `-e 'ssh -p 2222'`.
- Vzdialený panel môže byť len cieľ, nie zdroj.

## Obľúbené priečinky

**Pridať:** pravý klik na priečinok v paneli → **Pridať do obľúbených**. Dá sa označiť aj
viac priečinkov naraz. Ak tam priečinok už je, menu ukáže *✓ Už je medzi obľúbenými*.

**Otvoriť:** tlačidlo s priečinkom vľavo od cesty → časť **Obľúbené**.

**Odobrať:** pravý klik na priečinok → **Odobrať z obľúbených**, alebo tlačidlo s priečinkom
→ **Upraviť obľúbené** → *Odobrať „názov"*.

**Obnoviť pôvodné** (Domov, Plocha, Dokumenty, Stiahnuté): tlačidlo s priečinkom →
**Upraviť obľúbené** → **Obnoviť predvolené**.

Spodná časť ponuky pod tlačidlom s priečinkom pracuje s priečinkom **označeným v paneli**.
Ak nie je označený žiadny, týka sa priečinka, v ktorom práve ste. Názov je vždy uvedený
v texte položky.

V tej istej ponuke sú aj **Disky** (pripojené disky, automaticky) a **Naposledy použité
ciele**.

## Otvoriť súbor alebo si pozrieť náhľad

**Náhľad ako vo Finderi:** označte súbor a stlačte `medzerník` (alebo `⌘Y`). Otvorí sa okno
Quick Look – funguje na PDF, obrázky, videá, textové súbory a všetko, čo vie zobraziť Finder.
Šípkami hore a dole prechádzate ďalšie súbory bez zatvárania náhľadu, `medzerník` alebo `Esc`
ho zavrie. Pri viacerých označených súboroch sa dá v náhľade medzi nimi listovať.

**Otvoriť v predvolenej aplikácii:** dvojklik na súbor, `Enter` alebo `⌘O`. Pri viacerých
označených súboroch sa otvoria všetky (najviac 20 naraz).

**Ukázať vo Finderi:** pravý klik → *Ukázať vo Finderi*.

Všetky tri možnosti sú aj v menu po pravom kliku.

## Nový priečinok, premenovanie, mazanie

Všetko sa týka aktívneho panela. Tie isté akcie sú aj v menu po pravom kliku.

| Akcia | Ako | Poznámka |
| --- | --- | --- |
| Nový priečinok | `F7` alebo `⇧⌘N` | názov `2026/december` vytvorí vnorené priečinky |
| Premenovať | `F2` alebo `⇧F6` | označená musí byť práve jedna položka |
| Zmazať | `F8` alebo `⌘⌫` | priečinky sa mažú aj s obsahom |

Pri mazaní si vyberiete **Presunúť do Koša** (dá sa vrátiť) alebo **Zmazať natrvalo** (nedá
sa vrátiť). Na niektorých sieťových diskoch Kôš nie je – tam funguje len mazanie natrvalo.

## Vynechať niektoré súbory

Rozbaľte **Ďalšie voľby** pod panelmi:

- **Vynechať .DS_Store** – predvolene zapnuté, súbory Findera sa neprenášajú.
- **Vynechať** – vzory oddelené čiarkou, napr. `*.tmp, node_modules, .git`.
- **Vlastné parametre** – čokoľvek ďalšie z rsyncu, napr. `--max-size=2G`.

Pod voľbami je náhľad príkazu, ktorý sa spustí pri kopírovaní.

## Zmeniť jazyk

Ikona v menu lište → **Jazyk / Language** → *Podľa systému*, *Slovenčina* alebo *English*.
Okno sa hneď prestaví. Položky v kontextovom menu Findera sa riadia jazykom systému.

## Keď niečo nejde

**Appka sa nedá otvoriť („nedá sa overiť vývojár").** Nie je podpísaná certifikátom Apple.
Nastavenia systému → Súkromie a bezpečnosť → **Otvoriť aj tak**, alebo v Termináli:
`xattr -dr com.apple.quarantine /Applications/RsyncFinder.app`

**Vo Finderi nie sú položky Rsync.** Nastavenia systému → Klávesnica → Klávesové skratky →
Služby → Súbory a priečinky a zaškrtnite ich. Prípadne v Termináli `killall Finder`.

**Panel hlási „Priečinok sa nedá načítať".** macOS appke nepovolil prístup. Nastavenia
systému → Súkromie a bezpečnosť → Súbory a priečinky (alebo Plný prístup k disku) → povoľte
RsyncFinder.

**Systém sa na povolenia pýta znova a znova.** Stáva sa to po každom novom zostavení zo
zdrojového kódu – appka nie je podpísaná, takže ju macOS berie ako novú.

**Percentá sú nepresné alebo chýba zostávajúci čas.** Používa sa rsync vstavaný v macOS.
Nainštalujte novší: ikona → **Nainštalovať novší rsync…**

**„rsync skončil s kódom 23".** Niektoré súbory sa nepodarilo preniesť, najčastejšie pre
chýbajúce práva alebo plný disk. Otvorte log – presný dôvod je v riadkoch začínajúcich
`rsync:`.

**Kopírovanie na server zlyhá hneď.** Skúste v Termináli `ssh user@server`. Ak sa pýta heslo,
nastavte prihlásenie kľúčom (`ssh-copy-id user@server`).

**Kde sú logy?** Ikona → **Otvoriť priečinok s logmi**, alebo `~/Library/Logs/RsyncFinder/`.

Nenašli ste odpoveď? Napíšte do [Discussions](https://github.com/Lacike007/rsync-commander/discussions)
alebo založte [issue](https://github.com/Lacike007/rsync-commander/issues/new/choose).
