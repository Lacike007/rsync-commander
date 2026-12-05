# Rsync Commander – návod

**[English](HOWTO.md)** · Slovensky · [späť na README](../README.sk.md)

Postupy pre bežné úlohy, krok za krokom.

- [Prvé spustenie](#prvé-spustenie)
- [Ako sa v okne orientovať](#ako-sa-v-okne-orientovať)
- [Skopírovať priečinok na externý disk](#skopírovať-priečinok-na-externý-disk)
- [Čo sa stane so súbormi, ktoré v cieli už sú](#čo-sa-stane-so-súbormi-ktoré-v-cieli-už-sú)
- [Presunúť súbory a mať istotu, že sa nič nestratilo](#presunúť-súbory-a-mať-istotu-že-sa-nič-nestratilo)
- [Zálohovať priečinok zrkadlením](#zálohovať-priečinok-zrkadlením)
- [Overiť, či je kópia v poriadku](#overiť-či-je-kópia-v-poriadku)
- [Vyskúšať si to nanečisto](#vyskúšať-si-to-nanečisto)
- [Obmedziť rýchlosť](#obmedziť-rýchlosť)
- [Sledovať, pozastaviť alebo zrušiť prenos](#sledovať-pozastaviť-alebo-zrušiť-prenos)
- [Pokračovať v prerušenom prenose](#pokračovať-v-prerušenom-prenose)
- [Pripojiť sa k serveru (SSH / SFTP)](#pripojiť-sa-k-serveru-ssh--sftp)
- [Pripojiť sieťový disk (SMB, AFP, NFS)](#pripojiť-sieťový-disk-smb-afp-nfs)
- [Obľúbené priečinky](#obľúbené-priečinky)
- [Otvoriť súbor alebo si pozrieť náhľad](#otvoriť-súbor-alebo-si-pozrieť-náhľad)
- [Upraviť súbor v editore](#upraviť-súbor-v-editore)
- [Nový priečinok, premenovanie, mazanie](#nový-priečinok-premenovanie-mazanie)
- [Porovnať dva priečinky a preniesť len rozdiely](#porovnať-dva-priečinky-a-preniesť-len-rozdiely)
- [Uložiť si prenos ako úlohu](#uložiť-si-prenos-ako-úlohu)
- [Schránka a ťahanie myšou](#schránka-a-ťahanie-myšou)
- [Karty, história, filter a veľkosť priečinkov](#karty-história-filter-a-veľkosť-priečinkov)
- [Hľadať súbory](#hľadať-súbory)
- [Premenovať viac položiek naraz](#premenovať-viac-položiek-naraz)
- [Terminál v otvorenom priečinku](#terminál-v-otvorenom-priečinku)
- [Fronta prenosov](#fronta-prenosov)
- [Svetlý a tmavý vzhľad](#svetlý-a-tmavý-vzhľad)
- [Témy: Norton / Volkov Commander a vlastné farby](#témy-norton--volkov-commander-a-vlastné-farby)
- [Vynechať niektoré súbory](#vynechať-niektoré-súbory)
- [Ikona v menu lište alebo v Docku](#ikona-v-menu-lište-alebo-v-docku)
- [Zmeniť jazyk](#zmeniť-jazyk)
- [Keď niečo nejde](#keď-niečo-nejde)

## Prvé spustenie

1. Spustite `Rsync Commander.app`. Hneď sa otvorí okno s dvoma panelmi a appka je v Docku ako
   každá iná.
2. Ak appka ponúkne inštaláciu novšieho rsyncu, odporúčame ju potvrdiť – s rsyncom vstavaným
   v macOS je priebeh len orientačný. Podrobnosti sú v [README](../README.sk.md#inštalácia-rsyncu).
3. Keď prvýkrát otvoríte Dokumenty, Plochu alebo externý disk, macOS sa opýta na povolenie.
   Potvrďte ho – okno sa potom samo vráti dopredu.
4. Keď okno zavriete, appka sa stiahne do menu lišty (ikona s dvoma panelmi a šípkou) a z Docku
   zmizne. Okno znova otvoríte z tej ikony. Ak ju v lište nechcete, pozrite
   [Ikona v menu lište alebo v Docku](#ikona-v-menu-lište-alebo-v-docku).

Okno otvoríte aj z Findera: označte súbory alebo priečinky → pravý klik → **Služby** →
*Rsync: Kopírovať do…* Priečinok sa otvorí v ľavom paneli a položky budú už označené.

## Ako sa v okne orientovať

- **Dva panely** vedľa seba, každý ukazuje jeden priečinok.
- **Aktívny panel** je ten, v ktorom ste naposledy klikli; jeho cesta hore je tučným písmom. Je to **zdroj**. Druhý panel je **cieľ**.
- Šípka na tlačidlách (napr. *Kopírovať →*) ukazuje, ktorým smerom sa bude prenášať.
- Panel prepnete klávesom `Tab` alebo kliknutím doň.
- Do priečinka vojdete klávesom `Enter` alebo dvojklikom, o úroveň vyššie klávesom `⌫` alebo cez riadok `..` navrchu zoznamu.
- Súbor sa klávesom `Enter` alebo dvojklikom otvorí v predvolenej aplikácii, `medzerník` ukáže náhľad.
- Viac položiek označíte s `⌘` alebo `⇧`, ako vo Finderi.
- **Dialógy sa dajú ovládať klávesnicou:** šípky alebo `Tab` presúvajú zvýraznené tlačidlo, `Enter` ho stlačí, `Esc` dialóg zruší.
- Spodný riadok okna ukazuje stav poslednej úlohy. Šípka na jeho začiatku rozbalí výpis rsyncu.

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

## Čo sa stane so súbormi, ktoré v cieli už sú

Pred kopírovaním a presunom appka najprv zistí, čo v cieli už je (skúšobný beh, nič sa pri
ňom neprenáša):

- **Rovnaký súbor** (rovnaká veľkosť aj čas zmeny) sa preskočí – vždy, bez pýtania. Ak je
  takto v cieli už úplne všetko, appka to oznámi („V cieli už všetko je“) a ponúkne overenie
  obsahu kontrolnými súčtami.
- **Súbor, ktorý v cieli je, ale líši sa**, sa bez vášho súhlasu neprepíše. Appka sa pri
  každom takom súbore opýta zvlášť a ukáže jeho veľkosť a dátum v cieli aj v zdroji:
  - **Prepísať** – súbor v cieli sa nahradí tým zo zdroja,
  - **Preskočiť** – súbor v cieli ostane, ako je (pri presune ostane aj v zdroji),
  - **Zrušiť** – zruší sa celý prenos, nič sa nezmení.

  Keď nechcete odpovedať pri každom súbore, zaškrtnite **Použiť pre všetky ostatné** –
  odpoveď sa zopakuje pre zvyšné súbory tohto prenosu. Pri ďalšom prenose sa appka pýta znova.

Ak v cieli nič odlišné nie je, prenos sa spustí hneď. Otázka sa dá vypnúť v
**Nastaveniach** (*Pred prepísaním súborov v cieli sa opýtať*) – potom sa odlišné súbory
prepíšu bez pýtania, ako to robí samotný rsync. Zrkadlenie má vlastné varovanie.

**Prerušený prenos:** neúplný súbor má inú veľkosť než zdroj, takže ho appka pri ďalšom
spustení ukáže medzi odlišnými; po voľbe *Prepísať* ho rsync dotiahne celý. Či je kópia
úplná, kedykoľvek overíte tlačidlom **Overiť**.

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
> ktorý panel je aktívny (tučná cesta) a kam ukazuje šípka na tlačidle.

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

**Najrýchlejšie priamo v okne s panelmi:** kým prenos beží, v spodnom riadku vedľa stavu sú
tlačidlá **Pozastaviť** (počas pauzy **Pokračovať**) a **Zrušiť prenos**. To isté robia
skratky `⌘P` a `⌘.` a menu **Úlohy**. Zrušenie si pýta potvrdenie; už prenesené súbory
ostanú a pri ďalšom spustení rsync naviaže tam, kde skončil.

Priebeh vidno na viacerých miestach:

- **Spodný riadok okna:** fáza, percentá, rýchlosť a zostávajúci čas.
- **Výpis v okne:** šípka ▸ na začiatku spodného riadka rozbalí nízky výpis (asi 4 riadky),
  kde sa naživo vypisuje výstup rsyncu – každý prenášaný súbor a riadok s priebehom. Dá sa
  v ňom skrolovať späť a text označiť a skopírovať. Šípkou ho zase zbalíte; appka si pamätá,
  ako ste ho nechali.
- **Okno Prenosy:** tlačidlo **Prenosy…** vpravo dole (alebo `⌘2`). Malé okno so zoznamom
  úloh, pri každej je ukazovateľ priebehu a tlačidlá na pozastavenie, ďalšie možnosti
  a zrušenie.
- **Menu lišta:** pri ikone vidno percentá a rýchlosť.
- **Dock:** na ikone appky je odznak s percentami.
- **Terminál:** zaškrtnite **Priebeh v Termináli** pred spustením, alebo zvoľte pri úlohe
  **Zobraziť priebeh v Termináli**. Zatvorenie okna Terminálu prenos **nepreruší** – je to
  len náhľad.

Ovládanie úlohy je v okne Prenosy (tlačidlo ⋯) aj v menu ikony v lište → úloha:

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

## Pripojiť sa k serveru (SSH / SFTP)

Server sa dá prehliadať priamo v paneli a súbory naň aj z neho prenášať – podobne ako
v klientoch SFTP.

1. Kliknite na tlačidlo s ikonou siete (glóbus) nad panelom, v ktorom chcete server otvoriť.
2. Typ nechajte **SSH / SFTP** a vyplňte **Server**. Podľa potreby aj **Používateľ**, **Port**
   (ak nie je 22) a **Priečinok** (prázdne = domovský priečinok).
3. Ak sa prihlasujete kľúčom, ktorý nie je v `~/.ssh` pod bežným názvom, vyberte ho
   v riadku **Kľúčový súbor** (súkromný kľúč, nie `.pub`).
4. Nechajte zaškrtnuté **Pridať do obľúbených**, ak sa tam chcete vracať. Do poľa **Názov**
   môžete napísať, ako sa má server v obľúbených volať.
5. Kliknite **Pripojiť**. Pri prvom spojení sa appka opýta, či dôverujete kľúču servera,
   a potom na heslo (alebo heslo ku kľúču). V okne s heslom môžete zaškrtnúť
   **Uložiť do Kľúčenky** – nabudúce sa už nepýta.

Potom sa v paneli pohybujete ako v lokálnom priečinku: `Enter` vojde do priečinka, `⌫` ide
o úroveň vyššie.

- **Nahrať na server:** v druhom paneli označte lokálne súbory a kliknite **Kopírovať →**.
- **Stiahnuť zo servera:** označte súbory v paneli so serverom a kliknite **Kopírovať →**
  smerom do lokálneho panela.
- Fungujú aj Presunúť, Zrkadliť a Overiť, v oboch smeroch.
- **Nový priečinok, Premenovať, Zmazať** fungujú aj na serveri. Na serveri nie je Kôš,
  zmazanie je vždy natrvalo.
- Server v obľúbených má ikonu siete; kliknutím sa naň znova pripojíte.

Dobré vedieť:

- **Heslo sa pýta raz.** Spojenie ostáva otvorené ešte 10 minút po poslednom použití, takže
  prechádzanie priečinkov ani viac prenosov po sebe sa na heslo znova nepýta.
- **Heslá sú v Kľúčenke macOS**, ak ich tam uložíte (služba „Rsync Commander“). Zmazať alebo
  zmeniť ich môžete v aplikácii Kľúčenka. Ak server uložené heslo odmietne, appka sa opýta
  znova.
- **Kľúče z PuTTY (.ppk)** ssh v macOS nevie čítať. Preveďte ich:
  `brew install putty` a `puttygen kluc.ppk -O private-openssh -o ~/.ssh/kluc`.
- **Prenos z FileZilly:** v dialógu na pripojenie kliknite **Importovať z FileZilly…**. Miesta
  typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom,
  voliteľne aj s heslami (do Kľúčenky). Miesta typu FTP sa preskočia. Vo FileZille sa nič
  nezmení.
- **Server musí mať nainštalovaný rsync a povolený prístup cez SSH.** Na bežných linuxových
  serveroch a NAS to tak je. Hostingy, ktoré povoľujú *iba* SFTP alebo FTP bez shellu,
  s rsyncom nefungujú – na tie stále treba klienta SFTP/FTP.
- **Medzi dvoma servermi** sa prenášať nedá, jeden panel musí byť lokálny.
- Súbory na serveri sa nedajú otvoriť dvojklikom ani pozrieť v náhľade – najprv ich stiahnite.
  Upraviť sa dajú priamo cez `F4`.
- Adresu môžete napísať aj rovno do poľa s cestou: `user@server:/cesta` a `Enter`.
- Pri pomalej linke zapnite **Kompresia (-z)** v *Ďalších voľbách*.

## Pripojiť sieťový disk (SMB, AFP, NFS)

1. Kliknite na tlačidlo s ikonou siete nad panelom.
2. Vyberte typ **SMB (Windows, NAS)**, **AFP** alebo **NFS** a vyplňte server, prípadne
   používateľa a zdieľaný priečinok.
3. Kliknite **Pripojiť**. Disk pripojí Finder (vypýta si heslo) a po pripojení ho nájdete
   v ponuke pod tlačidlom s priečinkom → **Disky**.

**Vysunúť disk:** tlačidlo s priečinkom → kliknite na ikonku ⏏ vpravo pri názve disku. Funguje pre
externé aj sieťové disky a obrazy diskov, rovnako ako vo Finderi. Panel, ktorý je na tom disku
otvorený, sa najprv vráti do domovského priečinka.

Pripojený disk sa správa ako lokálny priečinok, takže na ňom funguje všetko vrátane náhľadu
a Koša (ak ho disk podporuje). Priečinok na ňom si môžete pridať do obľúbených.

## Obľúbené priečinky

**Pridať:** pravý klik na priečinok v paneli → **Pridať do obľúbených**. Dá sa označiť aj
viac priečinkov naraz. Ak tam priečinok už je, menu ukáže *✓ Už je medzi obľúbenými*.

**Otvoriť:** tlačidlo s priečinkom vľavo od cesty → časť **Obľúbené**.

**Odobrať:** pravý klik na priečinok → **Odobrať z obľúbených**.

V zozname sú najprv priečinky a pod tenkou čiarou servery.

**Upraviť, usporiadať, odobrať:** tlačidlo s priečinkom → **Upraviť obľúbené…**
Otvorí sa okno so zoznamom rozdeleným na Priečinky a Servery:

- **Vlastné poradie / Podľa abecedy** – prepínač hore. Pri vlastnom poradí označte položku
  a šípkami ▲ ▼ ju posuňte; položka sa hýbe len v rámci svojej skupiny.
- **Upraviť…** (alebo dvojklik) – zmení názov v zozname, napr. `mini:local` namiesto adresy
  servera (adresu potom ukáže bublina po nabehnutí myšou), a aj kam položka vedie. Pri
  priečinku je to cesta, pri serveri adresa, používateľ, port, kľúčový súbor a priečinok –
  keď sa na serveri niečo zmení, netreba položku vytvárať nanovo. Port a kľúčový súbor patria
  k serveru a používateľovi, takže platia pre všetky obľúbené položky na ňom. Na disku ani na
  serveri sa nič nepremenuje ani nepresunie. Heslo v Kľúčenke je uložené pre dvojicu
  používateľ a server; po ich zmene si ho appka pri prvom pripojení vypýta znova.
  V tom istom formulári je aj **Farba** (sedem farieb ako značky vo Finderi; ukáže sa ako
  bodka v rohu ikony) a **Ikona** – vyberte emoji zo zoznamu alebo napíšte vlastné
  (⌃⌘medzerník). Predvolene ostáva pôvodná ikona bez farby. Ikony sú bežné znaky emoji, ktoré
  kreslí macOS; appka so sebou nenesie žiadne obrázky.
- **Odobrať** – odoberie položku z obľúbených.
- **Obnoviť predvolené…** – nechá len Domov, Plochu, Dokumenty a Stiahnuté; servery odoberie.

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

## Upraviť súbor v editore

Označte súbor a stlačte `F4` (alebo tlačidlo **Upraviť**, prípadne pravý klik →
*Upraviť v editore*). Hodí sa na konfiguráky a skripty.

- **Lokálny súbor** sa otvorí priamo v editore.
- **Súbor na serveri** sa stiahne do dočasného priečinka a otvorí. Vždy keď ho v editore
  uložíte, appka ho sama nahrá späť na server; stav vidno v spodnom riadku okna
  (*✓ názov nahrané na server*). Ak nahratie zlyhá, appka to oznámi a skúsi to znova pri
  ďalšom uložení. Sledovanie trvá, kým appka beží – editor preto nechajte dopísať a uložiť
  skôr, než Rsync Commander ukončíte.
- **Ktorý editor:** menu appky → **Nastavenia…** → *Editor (F4)*. V ponuke sú nájdené editory
  (napr. Nextpad++, Visual Studio Code, BBEdit), TextEdit a *Iná aplikácia…*.

Nahrávanie späť prepisuje súbor na serveri hneď po uložení, bez pýtania. Pri dôležitých
konfigurákoch si najprv spravte kópiu (na serveri: označiť → Kopírovať do lokálneho panela).

## Nový priečinok, premenovanie, mazanie

Všetko sa týka aktívneho panela. Tie isté akcie sú aj v menu po pravom kliku.

| Akcia | Ako | Poznámka |
| --- | --- | --- |
| Nový priečinok | `F7` alebo `⇧⌘N` | názov `2026/december` vytvorí vnorené priečinky |
| Premenovať | `F2` alebo `⇧F6` | označená musí byť práve jedna položka |
| Zmazať | `F8` alebo `⌘⌫` | priečinky sa mažú aj s obsahom |

Pri mazaní si vyberiete **Presunúť do Koša** (dá sa vrátiť) alebo **Zmazať natrvalo** (nedá
sa vrátiť). Na niektorých sieťových diskoch Kôš nie je – tam funguje len mazanie natrvalo.

## Porovnať dva priečinky a preniesť len rozdiely

1. V jednom paneli otvorte prvý priečinok, v druhom druhý (jeden z nich môže byť na serveri).
2. Kliknite na **Porovnať…** (alebo `⌘D`).
3. Otvorí sa zoznam súborov, ktoré sa líšia. Pri každom vidíte smer a stav:
   - **→ len vľavo** / **← len vpravo** – súbor je len na jednej strane,
   - **→ novší vľavo** / **← novší vpravo** – súbor je na oboch stranách, jeden je novší,
   - **≠ líši sa, rovnaký čas** – appka nevie, ktorý je správny; nie je zaškrtnutý a rozhodnete vy.
4. Odškrtnite, čo preniesť nechcete. Klikom na šípku pri zmenenom súbore otočíte smer.
   `Medzerník` zaškrtne alebo odškrtne označené riadky.
5. **Synchronizovať označené** spustí prenos – jeden zľava doprava a jeden sprava doľava.

Porovnanie nič nemení a pri synchronizácii sa **nič nemaže**; na mazanie v cieli slúži
Zrkadliť. Bežne sa porovnáva veľkosť a čas zmeny. Voľba **Porovnať aj obsah súborov**
počíta kontrolné súčty – je pomalšia, ale odhalí aj súbory s rovnakou veľkosťou a časom.
Vzory z poľa *Vynechať* platia aj tu.

## Uložiť si prenos ako úlohu

Hodí sa na to, čo robíte opakovane – napríklad zálohu fotiek na externý disk.

1. Nastavte panely ako pri bežnom prenose: zdroj v aktívnom paneli, cieľ v druhom.
   Označte položky, alebo neoznačte nič a úloha bude pracovať s celým priečinkom.
2. Menu **Úlohy → Uložiť ako úlohu…** (`⌘S`), zadajte názov a režim (Kopírovať, Presunúť,
   Zrkadliť, Overiť). Uložia sa aj voľby pod panelmi (overenie, limit, vynechané súbory…).
3. Úlohu spustíte z menu **Úlohy**, alebo z ikony v menu lište → **Uložené úlohy**.
   Pred spustením sa appka opýta; pri zrkadlení a presune platia rovnaké potvrdenia ako inde.

**Úlohy → Spravovať úlohy…** úlohu premenuje alebo odoberie.

## Schránka a ťahanie myšou

- `⌘C` skopíruje označené položky do schránky, `⌘V` ich vloží do priečinka v aktívnom
  paneli, `⌥⌘V` ich tam presunie. Funguje to aj medzi Finderom a appkou.
- Položky môžete ťahať myšou z panela do panela, na priečinok v zozname, z Findera do
  panela aj z panela do Findera. Pustenie znamená **kópiu**; s podržaným `⌘` presun.
- Vloženie aj pustenie spustí bežný prenos cez rsync s nastavenými voľbami, presun si pýta
  potvrdenie.

## Karty, história, filter a veľkosť priečinkov

- **Riadok `..`** navrchu zoznamu vedie o úroveň vyššie – `Enter` alebo dvojklik. Po otvorení
  priečinka je kurzor na ňom, takže sa dá chodiť len klávesnicou.
- **História:** `⌘[` vráti do predošlého priečinka, `⌘]` späť dopredu.
- **Karty:** `⌘T` otvorí v paneli novú kartu, `⌘W` alebo malé „x“ na karte ju zavrie, `⌃Tab` prepína. Lišta s kartami
  sa ukáže, keď je v paneli viac než jedna. Karty s lokálnymi priečinkami sa pamätajú.
- **Filter:** `⌘F` (alebo tlačidlo vedľa cesty) ukáže pole; zoznam sa zužuje počas písania,
  bez ohľadu na veľké písmená a diakritiku. `Enter` vráti kurzor do zoznamu, `Esc` filter zruší.
- **Skryté súbory** (názov sa začína bodkou): `⇧⌘.` ako vo Finderi, menu **Panel → Zobraziť
  skryté súbory**, alebo zaškrtávacie políčko *Skryté súbory* pod panelmi. Platí pre oba
  panely, aj na serveri, a pamätá sa.
- **Veľkosť priečinkov:** `⌥⌘I` alebo pravý klik → *Spočítať veľkosť priečinka*. Spočíta
  označené priečinky; ak nie je označený žiadny, všetky v paneli. Na serveri sa na to
  spustí príkaz `du`.

## Hľadať súbory

Menu **Nástroje → Hľadať súbory…** (`⇧⌘F`) hľadá podľa názvu v priečinku aktívneho panela
a vo všetkých jeho podpriečinkoch. Napíšte časť názvu, alebo masku s `*` a `?`
(napr. `*.jpg`). Dvojklik na výsledok (alebo **Prejsť na súbor**) otvorí jeho priečinok
v paneli a súbor označí. Na serveri sa na hľadanie spustí príkaz `find`.

## Premenovať viac položiek naraz

1. Označte položky a zvoľte **Nástroje → Hromadne premenovať…** (`⇧⌘R`).
2. Najjednoduchšie je vybrať hotový postup z ponuky **Príklady** – pri každom je ukážka,
   čo z čoho vznikne (očíslovanie, text pred alebo za názov, nahradenie časti názvu,
   podčiarkovníky na medzery, len číslo z názvu, doplnenie nuly pred jednociferné číslo).
   Výber vyplní polia a tabuľka hneď ukáže výsledok na vašich súboroch; vzorový text potom
   len prepíšete vlastným. Posledná položka **Vlastné príklady…** otvorí súbor
   `~/Library/Application Support/RsyncCommander/rename-presets.json`, do ktorého si môžete
   dopísať vlastné postupy (`title`, `example`, `mask`, `find`, `replace`, `regex`,
   `digits`, `letterCase`; povinný je len `title`). V ponuke sa objavia pri ďalšom otvorení okna.
3. Pravidlá môžete nastaviť aj ručne; tabuľka stále ukazuje pôvodný a nový názov:
   - **Maska názvu** – `[N]` je pôvodný názov bez prípony, `[C]` počítadlo.
     Napr. `Dovolenka [C]` urobí *Dovolenka 01.jpg, Dovolenka 02.jpg…*
   - **Hľadať / Nahradiť** – nahradí text v názve; prázdne *Nahradiť* ho odstráni.
     S voľbou *Regulárny výraz* sa hľadá vzor a v nahradení fungujú `$1`, `$2`.
   - **Počítadlo od** a **číslic** – od čoho počíta a na koľko miest dopĺňa nuly.
   - **Písmená** – bez zmeny, malé alebo veľké.
4. **Premenovať**. Prípona súboru sa zachová. Kolízie (rovnaký názov dvakrát, názov, ktorý
   už v priečinku je) sú červené a premenovanie nepovolia.

Hromadné premenovanie sa nedá vrátiť späť.

## Terminál v otvorenom priečinku

**Nástroje → Otvoriť Terminál v tomto priečinku** (`⌥⌘T`). V lokálnom priečinku otvorí
Terminál rovno tam; na serveri sa prihlási cez SSH s rovnakým portom a kľúčom a prejde do
otvoreného priečinka.

## Fronta prenosov

Bežne beží každý prenos hneď, aj viac naraz. V **Nastaveniach** sa dá zapnúť
**Prenosy spúšťať po jednom (fronta)**: nový prenos potom čaká, kým dobehne predošlý.
Čakajúci prenos spustíte hneď cez *Ďalšie možnosti* (⋯) v okne Prenosy → **Spustiť hneď**.

## Svetlý a tmavý vzhľad

**Nastavenia → Vzhľad**: *Podľa systému*, *Svetlý* alebo *Tmavý*.

## Témy: Norton / Volkov Commander a vlastné farby

**Nastavenia → Téma okna** prefarbí okno s panelmi:

- **Bežný vzhľad macOS** – predvolený.
- **Norton / Volkov Commander** – vzhľad správcov súborov z čias DOS-u: modré panely
  s dvojitým rámikom, žlté hlavičky stĺpcov, zvislé čiary medzi stĺpcami, tyrkysový kurzor,
  `▶SUB-DIR◀` pri priečinkoch, cesta aktívneho panela vo farbe kurzora a tlačidlá pod
  panelmi ako lišta kláves. (Do verzie 2.3 to boli dve témy.)
- **Zelený terminál**, **Jantárový terminál**, **Papier** – ďalšie hotové témy.
- **Vlastné farby** – sprístupní šesť farieb (pozadie, súbory, priečinky, kurzor, text
  v kurzore, veľkosť a dátum) a voľbu neproporcionálneho písma. Začína sa z témy, ktorá bola
  zvolená predtým, takže stačí upraviť, čo vám nesedí.

Zmena sa prejaví hneď. Téma mení farby panelov, hlavičky stĺpcov, pozadie okna a titulok;
tlačidlá a polia ostávajú (okrem témy Norton / Volkov Commander) systémové, len sa prepnú na svetlý alebo tmavý variant podľa pozadia. Pomocné okná
(porovnanie, hľadanie, premenovanie) ostávajú v bežnom vzhľade.

## Vynechať niektoré súbory

Rozbaľte **Ďalšie voľby** pod panelmi:

- **Vynechať .DS_Store** – predvolene zapnuté, súbory Findera sa neprenášajú.
- **Vynechať** – vzory oddelené čiarkou, napr. `*.tmp, node_modules, .git`.
- **Vlastné parametre** – čokoľvek ďalšie z rsyncu, napr. `--max-size=2G`.

Pod voľbami je náhľad príkazu, ktorý sa spustí pri kopírovaní.

## Ikona v menu lište alebo v Docku

Menu appky → **Nastavenia…** (`⌘,`) → **Zobrazovať ikonu v menu lište**.

- **Zapnuté** (predvolené): kým je okno otvorené, appka je v Docku. Po zatvorení okna sa
  stiahne do menu lišty, kde vidno aj priebeh prenosov.
- **Vypnuté**: appka je stále v Docku ako bežná aplikácia, aj po zatvorení okna. Okno znova
  otvoríte kliknutím na ikonu v Docku. Priebeh ukazuje odznak na ikone a okno **Prenosy**,
  ktoré sa pri spustení prenosu otvorí samo.

V oboch prípadoch prenosy po zatvorení okna bežia ďalej.

## Zmeniť jazyk

Menu appky → **Nastavenia…** → *Jazyk / Language*, alebo ikona v menu lište →
**Jazyk / Language** → *Podľa systému*, *Slovenčina* alebo *English*. Okná sa hneď prestavia.
Položky v kontextovom menu Findera sa riadia jazykom systému.

## Keď niečo nejde

**Appka sa nedá otvoriť („nedá sa overiť vývojár").** Nie je podpísaná certifikátom Apple.
Nastavenia systému → Súkromie a bezpečnosť → **Otvoriť aj tak**, alebo v Termináli:
`xattr -dr com.apple.quarantine "/Applications/Rsync Commander.app"`

**Vo Finderi nie sú položky Rsync.** Nastavenia systému → Klávesnica → Klávesové skratky →
Služby → Súbory a priečinky a zaškrtnite ich. Prípadne v Termináli `killall Finder`.

**Panel hlási „Priečinok sa nedá načítať".** macOS appke nepovolil prístup. Nastavenia
systému → Súkromie a bezpečnosť → Súbory a priečinky (alebo Plný prístup k disku) → povoľte
Rsync Commander.

**Systém sa na povolenia pýta znova a znova.** Stáva sa to po každom novom zostavení zo
zdrojového kódu – appka nie je podpísaná, takže ju macOS berie ako novú.

**Percentá sú nepresné alebo chýba zostávajúci čas.** Používa sa rsync vstavaný v macOS.
Nainštalujte novší: ikona → **Nainštalovať novší rsync…**

**„rsync skončil s kódom 23".** Niektoré súbory sa nepodarilo preniesť, najčastejšie pre
chýbajúce práva alebo plný disk. Otvorte log – presný dôvod je v riadkoch začínajúcich
`rsync:`.

**„Vstavaný rsync v macOS nevie bezpečne pracovať s názvami…".** Používate rsync vstavaný
v macOS a cesta na serveri obsahuje medzeru alebo špeciálny znak. Je to ochrana: starý rsync
by taký názov odovzdal shellu na serveri. Nainštalujte novší rsync (ikona →
**Nainštalovať novší rsync…**), s ním to funguje bez obmedzení.

**Pripojenie k serveru zlyhá.** Skúste v Termináli `ssh user@server` – ak nejde ani tam,
problém je v adrese, porte alebo prihlasovacích údajoch. Ak ssh ide, ale panel hlási chybu
s `rsync`, na serveri pravdepodobne rsync nie je nainštalovaný.

**Okno na heslo sa neobjaví alebo je schované.** Pozrite sa za ostatné okná – dialóg patrí
systému, nie appke. Pohodlnejšie je prihlásenie kľúčom: `ssh-copy-id user@server`.

**Kde sú logy?** Ikona → **Otvoriť priečinok s logmi**, alebo `~/Library/Logs/RsyncCommander/`.

Nenašli ste odpoveď? Napíšte do [Discussions](https://github.com/Lacike007/rsync-commander/discussions)
alebo založte [issue](https://github.com/Lacike007/rsync-commander/issues/new/choose).
