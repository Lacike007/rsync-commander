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
- [Pozrieť si údaje o videu alebo veľkosť priečinka](#pozrieť-si-údaje-o-videu-alebo-veľkosť-priečinka)
- [Odstrániť z videa zvukové stopy či titulky, alebo uložiť titulky zvlášť](#odstrániť-z-videa-zvukové-stopy-či-titulky-alebo-uložiť-titulky-zvlášť)
- [Upraviť súbor v editore](#upraviť-súbor-v-editore)
- [Nový priečinok, premenovanie, mazanie](#nový-priečinok-premenovanie-mazanie)
- [Porovnať dva priečinky a preniesť len rozdiely](#porovnať-dva-priečinky-a-preniesť-len-rozdiely)
- [Porovnať dva súbory podľa obsahu](#porovnať-dva-súbory-podľa-obsahu)
- [Uložiť si prenos ako úlohu](#uložiť-si-prenos-ako-úlohu)
- [Naplánované prenosy a zálohy](#naplánované-prenosy-a-zálohy)
- [Zálohy na disk](#zálohy-na-disk)
- [Schránka a ťahanie myšou](#schránka-a-ťahanie-myšou)
- [Karty, história, filter a veľkosť priečinkov](#karty-história-filter-a-veľkosť-priečinkov)
- [Hľadať súbory](#hľadať-súbory)
- [Hľadať duplicity](#hľadať-duplicity)
- [Čo zaberá miesto](#čo-zaberá-miesto)
- [Zmeniť dátum a atribúty](#zmeniť-dátum-a-atribúty)
- [Kontrolné súčty (SHA-256, MD5 …) a VirusTotal](#kontrolné-súčty-sha-256-md5--a-virustotal)
- [AI: Claude, ChatGPT, Gemini, Copilot a AI agent](#ai-claude-chatgpt-gemini-copilot-a-ai-agent)
  - [Rsync Commander ako nástroj pre AI (MCP)](#rsync-commander-ako-nástroj-pre-ai-mcp)
- [Otvoriť archív ako priečinok](#otvoriť-archív-ako-priečinok)
- [Funkcie a doplnky](#funkcie-a-doplnky)
- [Pomocné nástroje](#pomocné-nástroje)
- [Premenovať viac položiek naraz](#premenovať-viac-položiek-naraz)
- [Terminál v otvorenom priečinku](#terminál-v-otvorenom-priečinku)
- [TFTP: firmvér do switcha či routera](#tftp-firmvér-do-switcha-či-routera)
- [Sériová konzola switcha či routera](#sériová-konzola-switcha-či-routera)
- [Prezentovať na TV alebo projektore bez kábla](#prezentovať-na-tv-alebo-projektore-bez-kábla)
- [Fronta prenosov](#fronta-prenosov)
- [Svetlý a tmavý vzhľad](#svetlý-a-tmavý-vzhľad)
- [Témy: Norton / Volkov Commander a vlastné farby](#témy-norton--volkov-commander-a-vlastné-farby)
- [Vynechať niektoré súbory](#vynechať-niektoré-súbory)
- [Ikona v menu lište alebo v Docku](#ikona-v-menu-lište-alebo-v-docku)
- [Zmeniť jazyk](#zmeniť-jazyk)
- [Skontrolovať aktualizácie](#skontrolovať-aktualizácie)
- [Terminál a skripty (rscc)](#terminál-a-skripty-rscc)
- [Keď niečo nejde](#keď-niečo-nejde)

## Prvé spustenie

1. Spustite `Rsync Commander.app`. Hneď sa otvorí okno s dvoma panelmi a appka je v Docku ako
   každá iná.
2. Netreba nič ďalšie inštalovať: appka má vlastný GNU rsync. Podrobnosti sú v
   [Inštalácia](INSTALL.sk.md#inštalácia-rsyncu).
3. Keď prvýkrát otvoríte Dokumenty, Plochu alebo externý disk, macOS sa opýta na povolenie.
   Potvrďte ho – okno sa potom samo vráti dopredu.
4. Keď okno zavriete, appka sa stiahne do menu lišty (ikona s dvoma panelmi a šípkou) a z Docku
   zmizne. Okno znova otvoríte z tej ikony. Ak ju v lište nechcete, pozrite
   [Ikona v menu lište alebo v Docku](#ikona-v-menu-lište-alebo-v-docku). Pri prvom spustení sa appka raz opýta,
   či má po zatvorení okna bežať ďalej na pozadí.

Okno otvoríte aj z Findera: označte súbory alebo priečinky → pravý klik → **Služby** →
*Rsync: Kopírovať do…* Priečinok sa otvorí v ľavom paneli a položky budú už označené.

## Ako sa v okne orientovať

- **Dva panely** vedľa seba, každý ukazuje jeden priečinok.
- **Aktívny panel** je ten, v ktorom ste naposledy klikli; jeho cesta hore je tučným písmom. Je to **zdroj**. Druhý panel je **cieľ**.
- Šípka na tlačidlách (napr. *Kopírovať →*) ukazuje, ktorým smerom sa bude prenášať.
- Panel prepnete klávesom `Tab` alebo kliknutím doň.
- Do priečinka vojdete klávesom `Enter` alebo dvojklikom, o úroveň vyššie klávesom `⌫` alebo cez riadok `..` navrchu zoznamu.
- Súbor sa klávesom `Enter` alebo dvojklikom otvorí v predvolenej aplikácii, `medzerník` ukáže náhľad, `⌘I` informácie.
- Viac položiek označíte s `⌘` alebo `⇧`, ako vo Finderi.
- **Dialógy sa dajú ovládať klávesnicou:** šípky alebo `Tab` presúvajú zvýraznené tlačidlo, `Enter` ho stlačí, `Esc` dialóg zruší.
- Spodný riadok okna ukazuje stav poslednej úlohy. Šípka na jeho začiatku rozbalí výpis rsyncu.
- **Východzie priečinky:** v **Nastaveniach → Súbory a prenosy → Súbory → Východzie priečinky panelov** zvoľte pre ľavý
  a pravý panel zvlášť buď *Naposledy otvorený priečinok* (predvolené), alebo *Vždy tento priečinok* (tlačidlo *Vybrať…*).
  Panel sa tam otvorí pri štarte. Rovnaký priečinok sa použije, keď disk otvoreného panela zmizne: po vytiahnutí
  USB kľúča sa panel o chvíľu presunie do svojho východzieho priečinka (alebo do domovského, ak nie je nastavený či je
  na zmiznutom disku) a spodný riadok oznámi, že priečinok už nie je dostupný. Ak zmizol len priečinok a disk je na
  mieste, panel sa presunie do najbližšieho existujúceho nadradeného priečinka. Servery a sieťové disky sa nikdy neposúvajú.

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
**Nastaveniach → Súbory a prenosy → Súbory** (*Pred prepísaním súborov v cieli sa opýtať*) – potom sa odlišné súbory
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

**Viac prenosov naraz:** každé kopírovanie či presun (F5, F6) je samostatný prenos, aj keď ho
spustíte počas iného. Keď ich beží viac, tlačidlo **Zrušiť prenos ▾** ukáže zoznam v poradí,
v akom ste ich spustili – vyberte ten, ktorý chcete zrušiť (prvý, druhý, tretí…), ostatné bežia
ďalej. Na konci zoznamu je **Zrušiť všetky**. Každý prenos sa dá zrušiť aj v okne **Prenosy…**.

Výpis rsyncu pod panelmi sa dá zväčšiť: **chyťte čiaru** medzi lištou tlačidiel a voľbami
a ťahajte ju nahor (panely sa zmenšia) alebo nadol. Ťahanie nahor výpis aj otvorí, keď je
skrytý; stiahnutie úplne nadol ho skryje. Výška sa pamätá.

Priebeh vidno na viacerých miestach:

- **Spodný riadok okna:** fáza, percentá, rýchlosť a zostávajúci čas. Zostávajúci čas si Rsync Commander počíta
  sám z prenesených bajtov a rýchlosti posledných sekúnd (čas, ktorý píše rsync, sa nepoužíva: skáče a na konci
  súboru ukazuje už uplynulý čas). Objaví sa po pár sekundách a od približne 1 %. **Známa hranica:** keď časť cieľa
  už existuje (napr. po prerušenom behu), je odhad spočiatku pesimistický a počas prenosu sa spresňuje. Rovnaký text
  ukazuje okno Prenosy (aj na Linuxe a vo Windowse) a na Macu menu ikony v lište.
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
| Zrušiť prenos | ukončí prenos |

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
   Tlačidlo **V sieti…** vedľa poľa Server nájde počítače v miestnej sieti, ktoré ohlasujú SSH
   alebo zdieľanie súborov (Bonjour / mDNS – Macy so zapnutým Vzdialeným prihlásením, NAS, Linux
   s avahi); výber vyplní server, port a typ. Na Macu sa systém prvýkrát spýta na prístup k miestnej sieti.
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

**Keď sa server neozve** (je vypnutý, mimo siete, zlý port, odmietne heslo), vyskočí okno,
ktoré po ľudsky povie, čo sa stalo, a ukáže aj presnú správu ssh. **Skúsiť znova** sa pokúsi
pripojiť ešte raz. Ak okno hlási, že sa kľúč servera nezhoduje, a server ste nemenili,
nepripájajte sa, kým to neoveríte – môže ísť o podvrhnutý server.

- **Odpovedá server?** Pod poľom Server vidno farebnú bodku, či port SSH servera odpovedá
  (odpovedá / neodpovedá / overuje sa…). Je to obyčajné TCP spojenie (2 sekundy, bez prihlásenia,
  nič sa neposiela), urobí sa pri otvorení okna, pri zmene servera alebo portu a po kliknutí na
  **Overiť znova**. Adresa a port sú tie, ktoré by použilo ssh, takže fungujú aj názvy
  z `~/.ssh/config`; server za skokovým serverom (ProxyJump/ProxyCommand) sa neoveruje.
- **Voľné miesto:** v pätičke panela so serverom je „voľné …“ ako pri lokálnom priečinku. Appka sa
  na pozadí spýta servera (`df`) cez už otvorené spojenie, nikdy sa kvôli tomu nepýta na heslo
  a nič neukáže, ak server `df` nemá alebo neodpovie do 5 sekúnd. Ak nahrávate viac, než server
  hlási ako voľné, upozorní vás okno s voľbou **Pokračovať aj tak** (údaj je približný: kvóty,
  prepisované súbory). Na Windowse každý príkaz používa vlastné spojenie, preto server, ktorý
  prijíma len heslo (bez kľúča), tam voľné miesto neukáže. Voľné miesto sa ukazuje aj pri USB
  kľúčoch, sieťových diskoch a disku, na ktorom leží otvorený archív.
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
- **Import z FileZilly:** v dialógu na pripojenie kliknite **Importovať z FileZilly…**. Miesta
  typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom,
  voliteľne aj s heslami (do Kľúčenky). Miesta typu FTP sa preskočia. Vo FileZille sa nič
  nezmení.
- **Server bez rsyncu:** prehliadať sa dá aj tak (výpis ide obyčajným príkazom cez SSH).
  Pri kopírovaní alebo presune sa appka opýta, či súbory preniesť **cez SSH** – na jednej
  strane ich zbalí do archívu tar, na druhej rozbalí; na serveri stačí `sh` a `tar`. Oproti
  rsyncu sa prenesie všetko (nielen zmeny), rovnomenné súbory v cieli sa prepíšu a prenos sa
  neoveruje. Pri presune sa zdroj zmaže hneď po úspešnom prenose. Zrkadlenie a overenie bez
  rsyncu nejdú – nainštalujte ho na server (napr. `sudo apt install rsync`).
- **Prístup cez SSH so shellom** je nutný. Hostingy, ktoré povoľujú *iba* SFTP alebo FTP bez
  shellu, nefungujú – na tie stále treba klienta SFTP/FTP.
- **Medzi dvoma servermi** sa prenášať dá – pozri [Preniesť zo servera na iný server](#preniesť-zo-servera-na-iný-server).
- Súbory na serveri sa nedajú otvoriť dvojklikom ani pozrieť v náhľade – najprv ich stiahnite.
  Upraviť sa dajú priamo cez `F4`.
- Adresu môžete napísať aj rovno do poľa s cestou: `user@server:/cesta` a `Enter`.
- Pri pomalej linke zapnite **Kompresia (-z)** v *Ďalších voľbách*.

## Preniesť zo servera na iný server

Otvorte v jednom paneli server A a v druhom server B a stlačte `F5` (kopírovať), `F6` (presunúť),
alebo zvoľte zrkadlenie či overenie – ako pri bežnom prenose. Funguje to aj s ťahaním myšou, uloženými
úlohami a naplánovanými prenosmi.

Appka najprv skontroluje, či sa server A vie prihlásiť na server B:

- **Ide to** – rsync beží priamo na serveri A a posiela na B. Dáta nejdú cez váš počítač.
- **A sa na B neprihlási** – appka ponúkne *Nastaviť prístup*: na serveri A vytvorí kľúč
  `~/.ssh/rsync-commander-…` (bez hesla) a jeho verejnú časť pridá na server B do `~/.ssh/authorized_keys`
  s obmedzením `restrict` (žiadny terminál ani presmerovania). Stačí raz. Pozor: kľúč neobmedzuje, čo sa
  na B dá spustiť – kto ovládne server A alebo získa tento kľúč, dostane sa ním aj k vášmu účtu na B.
  Ak serveru A nedôverujete rovnako ako B, použite radšej prenos cez tento počítač.
- **Priamo to nejde** (A nevidí B, B je dostupný len cez skok/proxy, na A chýba rsync) – appka ponúkne
  *Preniesť cez tento počítač*: najprv sa stiahne do dočasného priečinka, potom sa nahrá na B a dočasná
  kópia sa zmaže (aj pri chybe či zrušení). Pred začatím sa skontroluje voľné miesto.
- **Kľúč servera B nesedí** – priamy prenos sa nespustí (server mohol byť podvrhnutý). Kontrola kľúča
  sa nikdy nevypína; prenos cez tento počítač je bezpečný, lebo B overí váš počítač sám.

Kľúč servera B sa na A nikdy neprijíma naslepo: appka mu pošle ten, ktorý pozná váš počítač. Ak ste
sa na B ešte nepripojili, najprv sa pripojte bežne a kľúč potvrďte.

Pozastavenie a zrušenie fungujú ako pri bežnom prenose – rsync na serveri A sa zastaví, resp. ukončí.
Pri presune sa zdroj na A maže až po overení kópie na B.

**Zrušiť prístup:** otvorte v paneloch oba servery a zvoľte *Panel → Zrušiť prístup medzi servermi…*
(Linux a Windows: menu *Súbor*). Zo servera B sa odstráni riadok kľúča a na A sa zmaže kľúč; iné kľúče ostanú.

Porovnať priečinky na dvoch serveroch zatiaľ nejde a AI cez MCP prenos medzi servermi spustiť nevie.

## Pripojiť sieťový disk (SMB, AFP, NFS)

1. Kliknite na tlačidlo s ikonou siete nad panelom.
2. Vyberte typ **SMB (Windows, NAS)**, **AFP** alebo **NFS** a vyplňte server, prípadne
   používateľa a zdieľaný priečinok.
3. Kliknite **Pripojiť**. Disk pripojí Finder (vypýta si heslo) a po pripojení ho nájdete
   v ponuke pod tlačidlom s priečinkom → **Disky**.

**Disky Time Machine (len macOS):** pripojený disk, ktorý je cieľom Time Machine, má v ponuke tlačidla s priečinkom →
**Disky** ikonku hodín a pod ním podponuku **Time Machine: názov**. Ukáže čas poslednej zálohy (alebo priebeh, keď
práve beží) a ponúka **Zálohovať teraz** (obyčajná záloha Time Machine na ten disk), **Zastaviť zálohovanie** a
**Otvoriť zálohy** (prezeranie záloh v paneli; súbory sa dajú z nich kopírovať von, nie do nich - macOS ich chráni).
Všetko ide cez systémový nástroj `tmutil`. Keď to macOS odmietne, appka to povie; čítanie poslednej zálohy alebo
priečinka so zálohami môže potrebovať **Úplný prístup k disku** pre Rsync Commander (Nastavenia systému → Súkromie
a bezpečnosť → Úplný prístup k disku, potom appku znova spustiť). Vymazanie takého disku zostáva odmietnuté.

**Vysunúť disk:** tlačidlo s priečinkom → kliknite na ikonku ⏏ vpravo pri názve disku (v okne pre Linux a Windows ide aj klávesnicou:
v ponuke vyberte riadok disku a stlačte Ctrl+E; kliknutie na zvyšok riadku disk otvorí). Funguje pre
externé aj sieťové disky a obrazy diskov, rovnako ako vo Finderi. Panel, ktorý je na tom disku
otvorený, sa najprv vráti do domovského priečinka. Ak sú na tom istom fyzickom disku ďalšie pripojené
zväzky (napríklad USB SSD s niekoľkými oddielmi), zobrazí sa ich krátky zoznam s tlačidlami **Vysunúť všetky**
(predvolené), **Len „názov“** a **Zrušiť**, ako vo Finderi. Vysunúť všetky odpojí všetky zväzky disku bez sily
a pomenuje zväzok, ktorý niečo ešte používa (disk potom zostane pripojený). Interné a sieťové disky sa takto
nikdy neponúkajú. Na Linuxe sa používa `udisksctl` (odpojenie, potom vypnutie). Na Windowse majú ikonku ⏏ USB kľúče, karty a USB disky (nie pripojené VHD/ISO); Windows vysúva vždy celé zariadenie, preto sa pri viacerých písmenách na jednom disku ponúkne len **Vysunúť všetky** alebo **Zrušiť**. Ak na niektorom zväzku disku beží úloha, alebo sa zoznam zväzkov po potvrdení zmenil, nevysunie sa nič a povie sa to. Po vysunutí appka zeleným pásom v paneli jasne povie, ktoré zväzky sa úspešne odpojili.

Keď sa disk nedá vysunúť, lebo s ním pracuje iná aplikácia (otvorený súbor, virtuálny počítač, terminál v priečinku na disku), appka to povie a podľa možnosti aj pomenuje, ktorá aplikácia to je (macOS: podľa `diskutil` a `lsof`, Linux: podľa `/proc`, Windows: podľa hlásenia systému). Ak už vopred vidno, že niektorý zväzok je používaný, neodpojí sa ani jeden. Systémové procesy iných používateľov (napr. Spotlight) appka pomenovať nevie.

Pripojený disk sa správa ako lokálny priečinok, takže na ňom funguje všetko vrátane náhľadu
a Koša (ak ho disk podporuje). Priečinok na ňom si môžete pridať do obľúbených.
Sieťový disk pri prvom otvorení niekedy chvíľu nič neukáže (spojenie sa ešte dokončuje alebo
macOS čaká na povolenie prístupu). Panel to skúsi znova sám ešte niekoľkokrát počas pár sekúnd,
netreba ho obnovovať ručne.

**Poistky pre sieťové disky:**

- **Prenos nikdy nezapíše na tento počítač namiesto sieťového disku.** Keď spustíte, zaradíte do
  fronty alebo naplánujete prenos, ktorého zdroj alebo cieľ je na sieťovom disku, appka si ten disk
  zapamätá (naplánovaný prenos ho má uložený). Tesne pred spustením rsyncu overí, že je disk stále
  pripojený ako sieťový. Ak nie je (alebo je na jeho mieste obyčajný priečinok s rovnakým menom),
  prenos zlyhá so zrozumiteľnou správou a nič sa nezapíše; naplánovaný prenos to skúsi znova o 5 minút.
- **Disky, ktoré pripojila appka, sa odpoja pred uspaním a pri zmene siete** (iná Wi-Fi, kábel,
  brána). Inak by sa macOS v cudzej sieti mohol pripojiť k serveru s rovnakým menom či adresou
  a poslať mu vaše prihlásenie (NTLM odtlačok hesla). Disk, ktorý používa bežiaci alebo čakajúci
  prenos, sa odpojí až po jeho skončení. Panely na disku sa vrátia do domovského priečinka a stavový
  riadok to oznámi. Disky pripojené vo Finderi alebo inak appka nikdy neodpája.
- **Appka sa nikdy sama nepripája.** V ponuke pod tlačidlom s priečinkom → **Disky** nájdete
  **Pripojiť znova: server/zdieľanie** pre každý disk, ktorý appka pripojila a už nie je pripojený;
  jedným klikom sa otvorí zapamätaná adresa. Zoznam ostáva aj po reštarte appky (bez hesiel), ale
  bez vášho kliknutia sa nič nestane. Disk, ktorý vysuniete sami, z neho zmizne.
- **Ponuka vysunutia pri odchode** (Nastavenia → Súbory a prenosy → Prenosy, predvolene vypnutá): keď panel odíde zo sieťového
  disku a nepoužíva ho druhý panel ani prenos, appka sa opýta **Vysunúť** / **Nechať pripojený**;
  **Nepýtať sa** voľbu vypne.

V sieťach, ktorým nedôverujete (hotel, kaviareň, konferencia), sa k súborovému serveru pripájajte
cez VPN a na serveri zapnite podpisovanie SMB (a na Macu `signing_required=yes` v `/etc/nsmb.conf`).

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
  bodka v rohu ikony) a **Ikona** – kliknite na jednu z 50 ikon v palete alebo napíšte vlastné
  emoji (⌃⌘medzerník). Predvolene ostáva pôvodná ikona bez farby. Ikony z palety sú Microsoft
  Fluent Emoji (štýl 3D, licencia MIT) pribalené k appke; iné emoji, ktoré napíšete, kreslí
  macOS.
- **Odobrať** – odoberie položku z obľúbených.
- **Obnoviť predvolené…** – nechá len Domov, Plochu, Dokumenty a Stiahnuté; servery odoberie.
- **Exportovať…** – uloží všetky obľúbené (priečinky a servery s názvami, farbami, ikonami,
  portmi a cestami ku kľúčom) do jedného súboru `.rscfav`. Zvolíte si heslo alebo číselný kód
  s aspoň 6 znakmi a súbor sa ním zašifruje. Voliteľne môže súbor niesť aj heslá k serverom
  uložené v Kľúčenke; vtedy musí mať heslo aspoň 8 znakov. Krátky číselný kód sa dá uhádnuť
  skúšaním, takže keď súbor dáte z ruky, použite dlhšie heslo.
- **Importovať…** – vyberte taký súbor a zadajte jeho heslo. Pridajú sa položky, ktoré ešte
  nemáte; nič, čo už máte (položky, porty, kľúče, heslá), sa neprepíše. Ak súbor nesie heslá
  k serverom, zaškrtávacie políčko rozhodne, či sa uložia do Kľúčenky.

Spodná časť ponuky pod tlačidlom s priečinkom pracuje s priečinkom **označeným v paneli**.
Ak nie je označený žiadny, týka sa priečinka, v ktorom práve ste. Názov je vždy uvedený
v texte položky.

V tej istej ponuke sú aj **Disky** (pripojené disky, automaticky), **Cloudové úložiská**
(Proton Drive, iCloud Drive, Google Drive, OneDrive, Dropbox… – tie, ktoré máte v systéme prihlásené
a vidíte ich aj vo Finderi či v Prieskumníkovi; na Linuxe sú účty pripojené cez systém medzi diskami)
a **Naposledy použité ciele**. Koľko ich ukazovať (predvolene 5, najviac 20), sa nastaví v **Nastaveniach → Súbory a prenosy → Súbory** v riadku
*Naposledy použité ciele*; *Nezobrazovať* ich vypne a appka si ich ani nepamätá. Tlačidlo
**Vymazať** vedľa zoznam vyprázdni.

## Otvoriť súbor alebo si pozrieť náhľad

**Náhľad ako vo Finderi:** označte súbor a stlačte `medzerník` (alebo `⌘Y`). Otvorí sa okno
Quick Look – funguje na PDF, obrázky, videá, textové súbory a všetko, čo vie zobraziť Finder.
Šípkami hore a dole prechádzate ďalšie súbory bez zatvárania náhľadu, `medzerník` alebo `Esc`
ho zavrie. Pri viacerých označených súboroch sa dá v náhľade medzi nimi listovať.

**Otvoriť v predvolenej aplikácii:** dvojklik na súbor, `Enter` alebo `⌘O`. Pri viacerých
označených súboroch sa otvoria všetky (najviac 20 naraz).

**Otvoriť v inej aplikácii:** pravý klik → *Otvoriť pomocou* ukáže aplikácie, ktoré typ súboru
poznajú (predvolená je navrchu), a *Iná aplikácia…*. Na Windowse otvorí okno systému
„Otvoriť pomocou“.

**Ukázať vo Finderi:** pravý klik → *Ukázať vo Finderi*.

**Odoslať na server:** pravý klik na súbory alebo priečinky → *Odoslať na server* → server z obľúbených.
Skopírujú sa do priečinka, ktorý má obľúbená uložený (bez priečinka do domovského na serveri), bez toho,
aby ste server otvárali v paneli. Appka sa prihlási ako pri otvorení servera (uložené heslo, kľúč, port);
keď sa spojiť nedá, ukáže okno s dôvodom a tlačidlom *Skúsiť znova*.

Všetky tri možnosti sú aj v menu po pravom kliku.

## Pozrieť si údaje o videu alebo veľkosť priečinka

Označte súbor alebo priečinok a stlačte `⌘I` (na Linuxe, Windowse a v `rscc ui` `Alt+Enter`), alebo v menu Panel
zvoľte **Informácie**. Okno ukáže cestu, typ, presnú veľkosť v bajtoch, dátumy, oprávnenia a vlastníka (na Windowse
atribúty), kam ukazuje odkaz a disk s voľným miestom.

- **Priečinok:** celková veľkosť a počty súborov a podpriečinkov sa počítajú na pozadí, takže okno sa otvorí hneď a
  čísla sa dopĺňajú počas počítania. Počítanie ostáva na tom istom disku a nenasleduje odkazy, takže archív prednášok
  na sieťovom disku sa neprejde dvakrát.
- **Video alebo zvukový záznam** (napríklad záznam prednášky): dĺžka, stopy videa a zvuku a titulky. Číta ich
  `ffprobe`, ktorý je súčasťou `ffmpeg` – bez ffmpeg tieto riadky chýbajú (**Pomocník → Pomocné nástroje…** ukáže,
  ako ho nainštalovať).
- **Fotka alebo sken:** rozmery v pixeloch a, ak ho súbor má, dátum nasnímania.
- **Na serveri alebo v archíve** sa ukáže len to, čo už vie výpis – nič sa nesťahuje.

Na Macu okno počas otvorenia sleduje výber: pohybujte sa šípkami a ukáže ďalšiu položku. Ukáže ho aj `medzerník`
namiesto Quick Look pri položkách, ktoré Quick Look nezobrazí (priečinky, súbory MKV, súbory neznámeho typu). Na
Linuxe a Windowse ukáže náhľad takých položiek tie isté riadky.

## Odstrániť z videa zvukové stopy či titulky, alebo uložiť titulky zvlášť

Video stiahnuté ako MKV často nesie päť dabingov a dvadsať jazykov titulkov. Označte video (jeden súbor; MKV, MKA,
MKS alebo WebM) → pravé tlačidlo → **Rýchle akcie → Zvukové stopy a titulky…**.

1. Okno vypíše všetky stopy: typ, jazyk, kodek, názov a príznaky *predvolená* a *vynútená*. Video ostáva vždy.
2. Odškrtnite dabingy a titulky, ktoré nechcete. V stĺpci *Predvolená* vyberte zvuk a titulky, s ktorými má
   prehrávač začať (titulky môžu byť aj bez predvolených).
3. **Uložiť upravený súbor** vytvorí vedľa videa nový súbor „názov (upravené).mkv“. Originál sa nikdy nezmení ani
   neprepíše; ak je meno obsadené, nový súbor je „(upravené 2)“ a tak ďalej. Stopy sa kopírujú, neprekódujú, takže je to
   rýchle a nič sa nestratí. Práca beží v okne **Prenosy** (na všetkých systémoch): riadok s pruhom priebehu, **Stop**
   ju zruší a nedokončený súbor zmaže, hlavné okno ostáva použiteľné. Ak medzitým appku ukončíte alebo skúsite
   vysunúť disk, appka na ňu počká (pri ukončení sa najprv opýta).
4. **Uložiť titulky zvlášť** namiesto toho vytiahne zaškrtnuté titulky do súborov vedľa videa – „názov.cs.srt“,
   „názov.en.srt“, „názov.cs.forced.srt“; obrázkové titulky sú „.sup“, štýlované „.ass“. Existujúci súbor sa nikdy
   neprepíše („názov.cs.2.srt“).

Prácu robí **MKVToolNix** (GPL, zadarmo; appka ho len volá a nepribaľuje). Ak chýba, položka menu to povie a
ponúkne inštaláciu: macOS `brew install mkvtoolnix` (tlačidlo otvorí Terminál), Linux `sudo apt install mkvtoolnix`,
Windows `winget install -e --id MoritzBunkus.MKVToolNix` (appka hľadá aj v `%ProgramFiles%\MKVToolNix`). **Pomocník →
Pomocné nástroje…** ukáže, či je nainštalovaný.

**Viac videí naraz.** Označte viac súborov MKV, MKA, MKS alebo WebM (nič iné v označení) → pravé tlačidlo →
**Rýchle akcie → Zvukové stopy a titulky (n)…**.

1. Okno prečíta stopy všetkých videí a vypíše **nájdené jazyky** zvuku a titulkov, každý s počtom videí, ktoré ho
   majú („en (4 z 5 videí)“). Zaškrtnite jazyky, ktoré sa majú ponechať.
2. Vyberte **predvolený jazyk zvuku** (alebo „podľa súboru“) a rozhodnite, či **ponechať video** a či **uložiť titulky
   aj zvlášť**.
3. Náhľad pod voľbami povie, koľko videí sa spracuje. Video, z ktorého by neostala **žiadna zvuková stopa**, sa
   preskočí (rovnako video, na ktorom by sa nič nezmenilo); riadok v Prenosoch vypíše, ktoré a prečo.
4. **Spustiť** spracuje videá jedno po druhom v jednom riadku **Prenosov** („Video 2/5: názov – 40 %“). Každé video
   dostane vlastný „názov (upravené).mkv“, presne ako pri jednom videu. **Stop** ukončí aktuálne video (jeho nedokončený
   súbor sa zmaže) aj zvyšné; už hotové videá ostanú. Video, ktoré zlyhá, ostatné nezastaví.

V termináli to isté robí `rscc mkv info|keep|subs` (pozri [Terminál a skripty](#terminal-a-skripty-rscc)), v `rscc ui` F9 → *Zvukové stopy a titulky…*.

## Zbaliť do ZIP / 7z / tar.gz, konvertovať obrázok, otočiť ho alebo vytvoriť PDF

Ako *Rýchle akcie* vo Finderi: označte súbory alebo priečinky (napríklad fotky HEIC z iPhonu) → pravý klik →
**Rýchle akcie**:

- **Zbaliť do ZIP** zbalí označené súbory a priečinky (aj s obsahom) do ZIP vedľa nich: jedna
  položka dá „meno.zip“, viac položiek „Archív.zip“; ak taký už je, dostane číslo („Archív 2.zip“).
  Mená s diakritikou sa uložia v UTF-8, takže ich správne rozbalí Windows, Linux aj macOS; súbory
  `._meno` ani priečinok `__MACOSX` sa nepribalia. Funguje na každom systéme bez inštalácie.
- **Zbaliť do 7z** a **Zbaliť do tar.gz** robia to isté, len v inom formáte: 7z menej miesta
  (LZMA2), tar.gz pre Linux a servery. Na macOS ich vie systém sám; na Linuxe tar.gz tiež, 7z cez
  7-Zip alebo bsdtar (ak ani jeden nie je, appka ponúkne doinštalovať balík `7zip`); na Windowse
  cez nainštalovaný 7-Zip, inak cez nástroj pribalený k appke.
- **Konvertovať obrázok…** otvorí okno s voľbou formátu (JPEG, PNG, HEIC, TIFF, PDF), kvality
  (posuvník 10–100 % pre JPEG a HEIC; 85 % je bežná kvalita, pod 70 % už môže byť vidieť straty)
  a veľkosti (pôvodná alebo najviac 3000 / 1600 / 800 px na dlhšej strane; menší obrázok sa
  nezväčšuje). Posledné voľby si appka pamätá. Nový súbor vznikne vedľa originálu s rovnakým menom
  a novou príponou; ak taký už je, dostane číslo („fotka 2.jpg“). Originál ostáva, takže sa dá
  aj JPEG len zmenšiť alebo viac skomprimovať.
- **Vytvoriť PDF** spojí označené obrázky a PDF do jedného súboru v poradí, v akom sú v paneli;
  pomenuje ho po prvom z nich. Prevedie aj dokumenty (docx, xlsx, pptx, odt, rtf, csv…): na macOS
  a Linuxe cez LibreOffice (balík systému, Flatpak, Snap alebo AppImage), na Windowse cez
  Microsoft Word, Excel a PowerPoint alebo cez LibreOffice. Keď nič z toho nie je nainštalované,
  položka je zošednutá a hovorí, čo treba; príkaz na inštaláciu je v *Pomocných nástrojoch*.
  WPS Office a ONLYOFFICE bez okna prevádzať nevedia, preto sa nepoužívajú.
- <a id="nastroje-pdf"></a>**PDF** (podmenu, len keď je označené PDF; viac PDF sa spracuje postupne) – výsledok je vždy nový
  súbor vedľa originálu, nič sa neprepíše (obsadené meno dostane číslo: `zmluva (strany 1-3) 2.pdf`).
  Dlhá práca beží na pozadí ako ostatné rýchle akcie.
  - **Rozdeliť na strany** vytvorí priečinok `zmluva – strany` so súbormi `zmluva 01.pdf`, `zmluva 02.pdf`…
  - **Vybrať strany…** sa opýta na strany ako `1-3,7` a uloží `zmluva (strany 1-3,7).pdf`. Zoznam sa kontroluje
    prísne: nula, strana za koncom, opačný rozsah (`5-2`) ani nič iné než číslice, čiarky a pomlčky neprejde;
    pri viacerých PDF sa overia všetky skôr, než sa čokoľvek zapíše.
  - **Otočiť strany…** otočí všetky strany (prázdne pole) alebo vybrané o 90 ° doprava, 180 ° alebo 90 °
    doľava → `zmluva (otočené).pdf`.
  - **Zmenšiť: Malé / Stredné / Na tlač** → `zmluva (zmenšené).pdf` cez Ghostscript (`-dPDFSETTINGS`
    `/screen`, `/ebook`, `/printer`). Ghostscript (AGPL) je voliteľný a nie je pribalený; appka ho len volá,
    ak ste ho nainštalovali (`brew install ghostscript`, `sudo apt install ghostscript`,
    `winget install ArtifexSoftware.GhostScript`), inak sú položky zošednuté a povedia to. Keď by výsledok
    nebol menší, nevznikne nič a appka to ohlási. Na Linuxe sa systémový Ghostscript (`/usr/bin/gs`) prijme od 9.55; odporúča sa novší (10.03.1 alebo vyšší) a appka to po zmenšení so starším povie.
  - **Zamknúť heslom…** (heslo sa pýta dvakrát, polia sú maskované) → `zmluva (zamknuté).pdf`;
    **Odomknúť…** sa opýta na aktuálne heslo → `zmluva (odomknuté).pdf` bez hesla. Zabudnuté heslo sa
    obnoviť nedá. Heslo s koncom riadka appka odmietne. Rozdelenie, výber strán, otočenie a zmenšenie
    zamknuté PDF odmietnu a povedia, že ho treba najprv odomknúť.
  - Ako sa to robí: na Macu cez PDFKit (žiadny ďalší nástroj); na Linuxe a Windowse cez knižnicu pypdf
    (na Windowse pribalená), inak cez `qpdf` (`sudo apt install qpdf`; appka ponúkne doinštalovanie).
    Heslo nikdy nejde cez príkazový riadok: pypdf ho berie priamo v appke, qpdf zo dočasného súboru
    čitateľného len vami, ktorý sa hneď zmaže. Zamknutie používa na Linuxe a Windowse AES-256
    (na Macu silu šifry určí systémový PDFKit).
  - V termináli to isté robí `rscc pdf split|pages|rotate|compress|lock|unlock|info` (pozri [Terminál a skripty](#terminal-a-skripty-rscc)), v `rscc ui` F9 → *PDF…*; aj tam sa heslo pýta bez ozveny a nikdy sa nedáva ako argument.
- **Otočiť doľava / doprava** otočí obrázky priamo (ako vo Finderi).
- **Rozpoznať text** prečíta text z obrázkov a skenov PDF (OCR) a uloží ho vedľa ako `meno.txt`.
  Beží len na tomto počítači, nič sa neodosiela: na Macu cez systém (Vision), na Windowse cez OCR Windowsu
  (jazyky podľa jazykových balíkov systému), na Linuxe cez `tesseract`
  (`sudo apt install tesseract-ocr tesseract-ocr-slk`; bez neho je položka zošednutá). Strany PDF, ktoré
  už text majú, sa len prepíšu.
- **Prepísať reč na text** prepíše zvuk a video (mp3, m4a, wav, ogg, opus, flac, mp4, mov, mkv…) do `meno.txt`
  vedľa súboru (existujúci súbor sa nikdy neprepíše, vznikne `meno 2.txt`). Beží celé na tomto počítači a nič sa
  neodosiela. Appka whisper nepribaľuje, použije ho, len keď je nainštalovaný: buď whisper.cpp (`whisper-cli`;
  macOS: `brew install whisper-cpp`; Linux: balík distribúcie alebo https://github.com/ggml-org/whisper.cpp;
  Windows: zostavenie z toho istého projektu) s modelom `ggml-*.bin` (napr. `ggml-large-v3-turbo-q5_0.bin` z
  https://huggingface.co/ggerganov/whisper.cpp do `~/.cache/whisper.cpp`, na Windowse `%LOCALAPPDATA%\whisper.cpp`;
  inú cestu určí `RSC_WHISPER_MODEL`), alebo OpenAI Whisper (`pip install openai-whisper`). Iné formáty než WAV
  whisper.cpp dostane cez `ffmpeg`. whisper.cpp aj OpenAI Whisper majú licenciu MIT (ffmpeg LGPL/GPL); žiadny z nich nie je súčasťou appky. Prepis môže trvať minúty.

  **Windows, dve tlačidlá:** v **Nastavenia → AI → Prepis reči** tlačidlo **Nainštalovať whisper.cpp** stiahne
  pripnuté zostavenie whisper.cpp (vydanie b5907 z GitHubu, 22 MB pre x64, 4 MB pre ARM64; vyberie sa podľa
  procesora), overí veľkosť a SHA-256, bezpečne ho rozbalí a `whisper-cli.exe` s knižnicami DLL uloží do
  `%LOCALAPPDATA%\whisper.cpp\rsync-commander` (priečinok patrí appke; vaša vlastná `bin` vedľa sa nikdy nemení a vyhráva, ak má `whisper-cli.exe`). **Nainštalovať ffmpeg** (aj v **Pomocník → Pomocné nástroje**) spustí
  `winget install Gyan.FFmpeg` v okne konzoly; po skončení ho appka nájde bez reštartu. pip na Windowse netreba.

  **Ktorý model:** appka vezme najlepší nainštalovaný (turbo → large-v3 → medium → small → base → tiny).

  | Model (súbor) | Veľkosť | Kedy |
  |---|---|---|
  | `ggml-large-v3-turbo-q5_0.bin` | 574 MB | **odporúčaný** – takmer presnosť large-v3, niekoľkokrát rýchlejší; na Macu s M1–M4 zvyčajne rýchlejší ako reálny čas |
  | `ggml-large-v3-turbo.bin` | 1,6 GB | to isté bez kompresie (o chlp presnejší, viac pamäte) |
  | `ggml-large-v3.bin` | 3,1 GB | najpresnejší, ale výrazne pomalší – na dlhé nahrávky len so silným počítačom |
  | `ggml-small.bin` | 488 MB | slabší počítač bez grafiky; angličtina dobre, slovenčina a čeština s viditeľnými chybami |
  | `ggml-base.bin`, `ggml-tiny.bin` | 148 / 78 MB | len na vyskúšanie |

  **Podľa jazyka:**
  - **slovenčina, čeština, poľština a ostatné jazyky okrem angličtiny:** len **viacjazyčné** modely – súbory **bez**
    `.en` v názve. Najlepšie `large-v3-turbo` alebo `large-v3`; `small` funguje, ale s viditeľnými chybami
    (diakritika, mená, čísla). Jazyk sa zistí sám z nahrávky.
  - **angličtina:** stačí aj menší model; existujú aj anglické modely `*.en.bin` (napr. `ggml-small.en.bin`), ktoré
    sú v angličtine o niečo presnejšie – **slovenčinu ani češtinu ale neprepíšu** (z nahrávky urobia anglický
    nezmysel). Appka preto viacjazyčný model uprednostní a Pomocné nástroje upozornia, ak je k dispozícii len `.en`.

  Pre slovenčinu a češtinu sa oplatí turbo alebo large-v3 – malé modely v nich robia citeľne viac chýb. Inštalácia
  na Macu (Apple Silicon):

  ```sh
  brew install whisper-cpp ffmpeg
  mkdir -p ~/.cache/whisper.cpp
  curl -L -o ~/.cache/whisper.cpp/ggml-large-v3-turbo-q5_0.bin \
    https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin
  ```

  **Modely v appke:** v **Nastavenia → AI → Prepis reči** sa modely dajú stiahnuť jedným klikom, vybrať ako
  predvolený (krúžok), zmazať a môžete zvoliť aj **vlastný model** (**Vybrať vlastný model…**; appka skontroluje, že ide
  o model ggml). Stiahnutie ide len z oficiálneho zdroja whisper.cpp na Hugging Face, ukazuje priebeh, dá sa zrušiť a
  hotový súbor sa pred použitím **overí podľa veľkosti a kontrolného súčtu SHA-256** – keď nesedí, zmaže sa. Zmazať sa
  dajú len modely v priečinku modelov appky (`~/.cache/whisper.cpp`, na Windowse `%LOCALAPPDATA%\whisper.cpp`).
  Vlastný model `ggml-*.bin` stačí aj **jednoducho vložiť do priečinka modelov** (tlačidlo **Otvoriť priečinok
  modelov**) – objaví sa v zozname. Keď predvolený model nie je vybraný, použije sa najlepší nainštalovaný viacjazyčný.

  **Hardvér** (pamäť je približná, počas prepisu):

  | Počítač | Čo stačí | Odporúčaný model |
  |---|---|---|
  | Mac s Apple Silicon (M1 a novší), 8 GB RAM a viac | whisper.cpp používa grafiku (Metal) sám | `large-v3-turbo-q5_0` (~1 GB RAM), pri 16 GB aj `large-v3` |
  | Mac s Intel procesorom | len procesor – pomalšie | `small`, na krátke nahrávky turbo |
  | Linux / Windows s grafikou NVIDIA | whisper.cpp zostavený s CUDA (väčšina balíkov to nemá) | `large-v3-turbo` alebo `large-v3` |
  | Linux / Windows len s procesorom (4–8 jadier) | funguje, ale pomalšie ako reálny čas | `small`; turbo ak nevadí čakať |

  Pamäť podľa modelu: tiny ~0,3 GB, base ~0,4 GB, small ~1 GB, turbo-q5_0 ~1 GB, turbo ~2 GB, large-v3 ~4 GB.
  Prvý prepis trvá dlhšie (model sa načíta do pamäte).

  **Kde sledovať, čo je aktuálne:**
  - zoznam modelov pre whisper.cpp a ich veľkosti: https://huggingface.co/ggerganov/whisper.cpp
  - návod a nároky whisper.cpp (sekcia Memory usage, podpora Metal/CUDA): https://github.com/ggml-org/whisper.cpp
  - porovnanie presnosti modelov (len angličtina): https://huggingface.co/spaces/hf-audio/open_asr_leaderboard
  - nezávislé porovnanie pre slovenčinu (Whisper, slovenské doladené modely, komerčné služby):
    https://github.com/ltchurik/sk-asr-bench

  Pokročilé: existujú aj modely doladené na slovenčinu (napr. `NaiveNeuron/whisper-large-v3-sk` na Hugging Face),
  ktoré sú v slovenčine presnejšie; pre whisper.cpp ich treba najprv previesť do formátu ggml (skript
  `models/convert-h5-to-ggml.py` v projekte whisper.cpp) a cestu nastaviť cez `RSC_WHISPER_MODEL`.

Nové súbory sa po dokončení v paneli označia (ZIP, PDF aj skonvertované obrázky). Konvertuje systémový nástroj `sips`, nič netreba
inštalovať.

## Upraviť súbor v editore

Označte súbor a stlačte `F4` (alebo tlačidlo **Upraviť**, prípadne pravý klik →
*Upraviť v editore*). Hodí sa na konfiguráky a skripty.

- **Lokálny súbor** sa otvorí priamo v editore.
- **Súbor na serveri** sa stiahne do dočasného priečinka a otvorí. Vždy keď ho v editore
  uložíte, appka ho sama nahrá späť na server; stav vidno v spodnom riadku okna
  (*✓ názov nahrané na server*). Ak nahratie zlyhá, appka to oznámi a skúsi to znova pri
  ďalšom uložení. Sledovanie trvá, kým appka beží – editor preto nechajte dopísať a uložiť
  skôr, než Rsync Commander ukončíte.
- **Ktorý editor:** menu appky → **Nastavenia…** → Súbory a prenosy → Súbory → *Editor (F4)*. V ponuke sú nájdené editory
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
Keď sa presun do Koša nepodarí, appka sa na zmazanie natrvalo spýta znova. Bežné klávesy túto otázku nepotvrdia (Enter a Esc
ju zrušia): potvrďte ju myšou, alebo z klávesnice skratkou **⌥⌘⌫** (Linux a Windows **Ctrl+Shift+Delete**).
Mazanie beží na pozadí a panely sa dajú ďalej prechádzať; keď trvá dlhšie, ukáže sa malé okno s priebehom, tlačidlom **Zastaviť** (čo sa ešte nespracovalo, ostane) a **Skryť** (priebeh ostáva v stavovom riadku).

### Prepísať a zmazať

Posledná voľba v dialógu mazania je **Prepísať a zmazať…**. Hodí sa pri USB kľúči alebo pamäťovej
karte, z ktorých sa má súbor (napríklad sken zmluvy) stratiť tak, aby ho bežné záchranné programy
neobnovili. Druhý dialóg povie na rovinu, aký disk to je:

- **USB kľúč, pamäťová karta, HDD:** prepísanie funguje. Bežné programy na obnovu súbor nevrátia;
  čítanie čipov v laboratóriu sa pri pamäti flash úplne vylúčiť nedá.
- **SSD, súborové systémy s kopírovaním pri zápise (APFS, btrfs, ZFS), sieťové disky a priečinky
  synchronizované s cloudom:** appka upozorní, že prepísanie nič nezaručuje (disk môže ponechať staré
  bloky, snímky či kópie inde). Ponúkne **Len zmazať natrvalo**.
- **Šifrovaný disk (FileVault, LUKS, BitLocker):** stačí bežné zmazanie natrvalo, appka to povie.

Dialóg ukáže počet položiek a veľkosť. Na FAT a exFAT sa prepíšu aj skryté súbory `._názov`, ktoré tam
vytvára macOS, ale len tie, ktoré podľa hlavičky naozaj sú takými sprievodnými súbormi (nie každý súbor, ktorého názov začína `._`). Voliteľné políčko prepíše aj položky v Koši samotného kľúča (`.Trashes`, `.Trash-1000`).
Zmazanie potvrdíte tak, že napíšete výsledok malého súčtu (napr. 4 + 7). Priebeh sa ukáže ako riadok v okne **Prenosy**
s tlačidlom **Zrušiť** (v `rscc ui` na obrazovke Prenosy, `Ctrl+T`; panely zatiaľ zostanú použiteľné). Ak zrušíte uprostred súboru,
ten jeden je už poškodený, ale zostane pod svojím menom. Ak appku ukončíte počas prepisovania, najprv sa opýta
(**Počkať** / **Zrušiť a ukončiť**), lebo prepisovaný súbor by zostal poškodený.

Tú istú voľbu nájdete aj v okne **Čo zaberá miesto** a **Hľadať duplicity** (v `rscc ui` pri duplicitách cez F8).

Pravidlá: jeden priechod náhodných dát a vyprázdnenie vyrovnávacej pamäte na disk, skrátenie súboru, premenovanie na
náhodný názov a zmazanie; priečinky rekurzívne. Odkazy (symlinky) sa nikdy nesledujú – zmaže sa len
odkaz. Súbor, ktorý má ešte iné meno (pevný odkaz), sa neprepíše, odstráni sa len toto meno. Iné pripojené
disky vnútri priečinka sa preskočia. Prepisujú sa len miestne súbory, nikdy súbory na serveri.

Ponuka je predvolene zapnutá. Vypnete ju v **Nastaveniach → Súbory a prenosy → Súbory**
(*Pri mazaní ponúkať aj „Prepísať a zmazať“*) alebo v `rscc ui` cez F9. Nastavenie je spoločné pre appku,
`rscc` aj `rscc ui`. Z terminálu: `rscc rm --overwrite súbor`
(pozri [Terminál a skripty](#terminál-a-skripty-rscc)).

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

## Porovnať dva súbory podľa obsahu

Označte dva súbory v jednom paneli, alebo súbor v aktívnom paneli a druhý v druhom paneli (stačí,
keď má rovnaký názov), a zvoľte pravý klik → **Porovnať tieto dva súbory** / **Porovnať s druhým
panelom** (alebo **Nástroje → Porovnať súbory…**, `⌥⌘D`, na Linuxe a Windowse `Ctrl+Alt+D`).
Pri textových súboroch okno ukáže rozdielne riadky farebne (zelené pribudli, červené chýbajú),
pri binárnych povie, či sú rovnaké a kde je prvý rozdiel. Ak máte nástroj na porovnávanie
(VS Code, BBEdit, Kaleidoscope, Meld, KDiff3, WinMerge …), tlačidlo **Otvoriť v…** otvorí súbory v ňom.

## Uložiť si prenos ako úlohu

Hodí sa na to, čo robíte opakovane – napríklad zálohu fotiek na externý disk.

1. Nastavte panely ako pri bežnom prenose: zdroj v aktívnom paneli, cieľ v druhom.
   Označte položky, alebo neoznačte nič a úloha bude pracovať s celým priečinkom.
2. Menu **Úlohy → Uložiť ako úlohu…** (`⌘S`), zadajte názov a režim (Kopírovať, Presunúť,
   Zrkadliť, Overiť). Uložia sa aj voľby pod panelmi (overenie, limit, vynechané súbory…).
3. Úlohu spustíte z menu **Úlohy**, alebo z ikony v menu lište → **Uložené úlohy**.
   Pred spustením sa appka opýta; pri zrkadlení a presune platia rovnaké potvrdenia ako inde.

**Úlohy → Spravovať úlohy…** úlohu premenuje alebo odoberie.

## Naplánované prenosy a zálohy

„Toto skopíruj na server o 10 minút“, „Dokumenty zálohuj každý večer o 22:00“ – appka to spustí sama, kým
beží (stačí ikona v menu lište alebo v oznamovacej oblasti; netreba cron, launchd ani Plánovač úloh).

1. Nastavte panely ako pri bežnom prenose (označte položky, alebo nič pre celý priečinok) a dajte
   **Úlohy → Naplánovať prenos…**. Naplánovať sa dá aj uložená úloha: **Úlohy → Spravovať úlohy… → Naplánovať…**.
2. **Cieľ:** priečinok z druhého panela alebo ktorýkoľvek obľúbený priečinok či server. **Vyskúšať
   spojenie** hneď overí, že server odpovedá a do priečinka sa dá zapisovať (disk je pripojený).
3. **Kedy:** o N minút, jednorazovo v čase, každý deň, vo vybrané dni alebo každých N hodín. Okno ukáže,
   kedy sa spustí prvýkrát. Jednorazový prenos po úspešnom behu zo zoznamu naplánovaných zmizne
   (výsledok ostane v riadku prenosu); zlyhaný ostane s ✗ a dá sa spustiť znova.
4. **Ako ukladať:**
   - **Jedna aktuálna kópia – zmenené súbory sa prepíšu** (predvolené). Nedokončený súbor sa pri ďalšom
     behu dokončí.
   - **Kópia + staré verzie bokom:** pred prepísaním alebo zmazaním sa stará verzia súboru presunie do
     `_verzie/dátum` v cieli – nič sa nestratí. Staré verzie môžete kedykoľvek zmazať.
   - **Každý beh do nového priečinka s dátumom (snímky):** ako Time Machine. Nezmenené súbory sa len prepoja
     s predošlou zálohou (pevné odkazy), takže nezaberajú miesto znova. Ponechá sa posledných N snímok
     (predvolene 10), staršie sa zmažú – len tie, ktoré appka sama vytvorila. Funguje na APFS, ext4, NTFS
     a na serveroch; na FAT/exFAT sa kopíruje všetko znova.
   - **Súbory v cieli:** prepísať len staršie, alebo neprepisovať existujúce; overiť kontrolnými súčtami
     (predvolene zapnuté).
5. Naplánovaný prenos je navrchu okna **Prenosy** („⏰ Naplánované na 22:00“) s tlačidlami **Spustiť teraz**,
   **Zmeniť čas** a **Zrušiť**; najbližší čas vidno pri ikone v menu lište (na Linuxe a vo Windowse v bublinke
   ikony v oznamovacej oblasti).

Čo appka robí okolo toho:
- Kým je niečo naplánované a kým beží prenos, vymazanie celého kľúča alebo „Prepísať a zmazať“, počítač pri
  nečinnosti nezaspí (obrazovka zhasnúť môže; zatvorenie veka notebooku ho uspí aj tak). To isté robí `rscc`
  pri prenose, `rm --overwrite` a `wipe-device`.
- Dve minúty pred štartom a po skončení príde oznámenie. V tom čase sa na nič nepýta – zrkadlenie potvrdíte
  už pri plánovaní.
- Keď server nie je dostupný alebo disk nie je pripojený, skúsi to znova 3-krát po 5 minútach.
- Pri ukončení pripomenie, že kým je appka vypnutá, naplánované prenosy sa nespustia; zmeškaný beh ponúkne
  pri ďalšom štarte.

## Zálohy na disk

Priečinky (napr. Dokumenty a Fotky) sa zálohujú na externý disk, USB kľúč alebo SD kartu hneď po pripojení.
Nastavíte to raz.

1. Pripojte disk a dajte **Úlohy → Zálohy na disk…** → **Pridať disk…**. Pri prvom pripojení nového disku sa
   appka spýta aj sama (**Nastaviť zálohu…** / **Teraz nie**). Pri jednom disku otázku vypnete zaškrtnutím
   **Pri tomto disku sa už nepýtať** a **Teraz nie**; pre všetky disky v **Nastavenia → Zálohy**
   (**Pri prvom pripojení disku sa opýtať, či naň zálohovať**).
2. **Čo sa zálohuje:** **Pridať priečinok…**. Celý disk pridať nemožno. Nepridajú sa ani dva priečinky s rovnakým
   názvom (napr. `Dokumenty/Fotky` a `Obrázky/Fotky`), lebo na disku by sa zmiešali.
3. **Keď sa disk pripojí:** **Zálohovať automaticky na pozadí** (predvolené), **Najprv sa opýtať**, alebo
   **Nerobiť nič, spustím ju ručne**. Voliteľne **Po úspešnej zálohe disk vysunúť**.
4. **Uložiť**. Prvú zálohu spustíte tlačidlom **Zálohovať teraz**.

Záloha beží v okne **Prenosy**, kde ju môžete pozastaviť alebo zrušiť. Po skončení príde oznámenie.

Appka musí bežať (stačí ikona v menu lište alebo v oznamovacej oblasti). Aby bežala stále, zapnite
**Nastavenia → Zálohy → Spúšťať Rsync Commander po prihlásení** (prenosná verzia a Flatpak túto voľbu nemajú).
Pri štarte appky sa na už pripojený disk automatická záloha spustí, len ak je nedokončená alebo staršia než
12 hodín.

**Kde sú súbory:** na disku v `Rsync Commander/<názov počítača>/`, napr.
`Rsync Commander/<počítač>/Dokumenty/`. Sú to obyčajné súbory – otvoríte a skopírujete ich aj bez appky.
Ak na disku už je záloha iného počítača s rovnakým názvom, appka ju neprepíše a použije priečinok `<názov počítača> (2)`.
Disk odpojte až po oznámení „Záloha je hotová“.

- **Obnova:** skopírujte súbor alebo priečinok z disku späť do počítača.
- **Zmazané súbory:** čo zmažete v počítači, v zálohe ostane.
- **Staršie verzie:** pred prepísaním zmeneného súboru sa jeho predošlá verzia presunie do
  `_verzie/<dátum_čas>/` v priečinku zálohy. Obnovíte ju tak isto – skopírovaním späť.
- **Koľko verzií:** **Staršie verzie každého súboru** – pri **Všetky** (predvolené) sa žiadna staršia verzia
  sama nezmaže. Pri obmedzenom počte appka po úspešnej zálohe zmaže najstaršie. Pri **Žiadne** sa zmenený súbor
  prepíše. Keď dochádza miesto, appka upozorní.

**Vytiahnutý disk:** pod správnym názvom neostane napoly zapísaný súbor. Automatická záloha sa dokončí pri
ďalšom pripojení (pri ostatných voľbách ju potvrdíte alebo spustíte sami).

**„Na tomto disku zatiaľ nie je záloha z tejto appky.“** Appka si do priečinka zálohy zapíše značku. Ak na disku
chýba (napr. disk ste preformátovali alebo priečinok zmazali), automatická záloha sa sama nespustí a appka sa
najprv spýta: samotný identifikátor disku sa dá napodobniť a vaše súbory by sa mohli skopírovať na cudzí disk.

**Na čo myslieť:**
- Záloha **nie je šifrovaná** – kto má disk v ruke, súbory si prečíta.
- Na disky FAT a exFAT sa symbolické odkazy nekopírujú. FAT32 neprijme súbor väčší ako 4 GB: také súbory sa zistia pred prenosom a nič sa nespustí; okno ponúkne preniesť ostatné, v Termináli (`rscc`) pridajte `--rsync-args "--max-size=4294967295"`. Záloha na disk prenesie ostatné a ohlási ich.
- Jeden disk doma nechráni pred požiarom ani krádežou; majte druhý disk inde.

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
(napr. `*.jpg`). Druhé pole hľadá **text vnútri súborov** (veľkosť písmen ani diakritika
nerozhodujú). Vyplňte obe, ak chcete hľadať len v súboroch s vyhovujúcim názvom, alebo nechajte
názov prázdny a prehľadajú sa všetky súbory. Binárne súbory a súbory nad 50 MB sa preskakujú.
Dvojklik na výsledok (alebo **Prejsť na súbor**) otvorí jeho priečinok
v paneli a súbor označí. Na serveri sa na hľadanie spustí príkaz `find` a na text v súboroch `grep`.

**Zoznam v paneli:** výsledky sa dajú ukázať v paneli ako zoznam (**Zobraziť v paneli**) a kopírovať, presúvať či
mazať ako v priečinku; `⌫` sa vrátite do priečinka. To isté robí **Do panelov** v okne **Porovnať priečinky**
(rozdielne položky: ľavé vľavo, pravé vpravo; strana na serveri sa preskočí) a **Otvoriť zoznam súborov…**
(menu Panel na Macu, Súbor na Linuxe a Windowse): vyberiete textový súbor v UTF-8 (najviac 16 MB, najviac 20 000 ciest)
s jednou cestou na riadok – absolútnou, s `~` alebo vzhľadom na priečinok so zoznamom, `#` začína komentár –
alebo zoznam kontrolných súčtov (`SHA256SUMS`); ukážu sa len existujúce položky na tomto počítači a stav povie, koľko ich chýba.

## Zmeniť dátum a atribúty

Pravý klik → **Zmeniť dátum a atribúty…** (alebo **Nástroje**, `⌥⌘A`, na Linuxe a Windowse `Ctrl+Alt+A`)
zmení naraz všetkým označeným položkám:

- **Dátum zmeny**: teraz, konkrétny dátum a čas, alebo **podľa EXIF** – fotky dostanú dátum, keď boli
  odfotené (hodí sa po kopírovaní z telefónu, keď majú všetky dátum kopírovania).
- **Len na čítanie**, **Skrytý** (Mac a Windows; na Linuxe je skrytý súbor ten s bodkou na začiatku názvu)
  a **Spustiteľný** (Mac a Linux) – zapnúť, vypnúť alebo nechať tak.
- **Aj všetko v označených priečinkoch** urobí to isté so všetkým vnútri.

## Čo zaberá miesto

**Nástroje → Čo zaberá miesto…** (`⌥⌘U`, na Linuxe a Windowse `Ctrl+Alt+U`, alebo pravý klik v paneli)
ukáže položky priečinka panela od najväčšej, s veľkosťou a podielom. Funguje aj na serveri (cez SSH, ako
`du`). Dvojklik na priečinok ide dovnútra, **O úroveň vyššie** späť, **Ukázať v paneli** prejde v paneli na označenú
položku. Na tomto počítači sa dajú položky rovno **presunúť do koša** (najprv sa opýta) alebo [prepísať a zmazať](#prepísať-a-zmazať). Počíta sa miesto
na disku a len na tom istom disku – pripojené disky vnútri priečinka sa nezarátajú.

## Hľadať duplicity

**Nástroje → Hľadať duplicity…** (`⌥⇧⌘F`, na Linuxe a Windowse `Ctrl+Alt+Shift+F`) nájde v priečinku
aktívneho panela a v jeho podpriečinkoch súbory s **rovnakým obsahom** (bez ohľadu na názov). Porovnáva
sa najprv veľkosť, potom začiatok súboru a nakoniec kontrolný súčet SHA-256 celého obsahu, takže
výsledok je istý. Prázdne a skryté súbory sa preskakujú.

Výsledky sú v skupinách, najväčšie plytvanie miestom navrchu. **Označiť všetky okrem najstaršieho**
nechá v každej skupine originál; jednotlivé súbory sa dajú označiť alebo odznačiť zaškrtnutím.
**Presunúť označené do koša…** ich presunie do koša (dajú sa vrátiť) – appka nedovolí označiť celú
skupinu. **Ukázať v paneli** (alebo dvojklik) otvorí priečinok súboru a súbor v ňom označí. Namiesto koša
sa dá zvoliť aj [Prepísať a zmazať](#prepísať-a-zmazať) (v `rscc ui` cez F8).

## Kontrolné súčty (SHA-256, MD5 …) a VirusTotal

Stiahli ste ISO, firmvér alebo inštalátor a stránka uvádza jeho SHA-256? Označte súbor a v menu
po pravom kliku zvoľte **Kontrolné súčty…** (alebo **Nástroje → Kontrolné súčty…**, `⌥⌘K`,
na Linuxe a Windowse `Ctrl+Alt+K`).

- Súčet zo stránky stačí skopírovať **pred** otvorením okna – appka si ho zo schránky vezme
  sama, podľa dĺžky zvolí algoritmus a hneď ukáže **✓ zhoduje sa** alebo **✗ nezhoduje sa**.
  Dá sa ho vložiť aj do poľa **Porovnať s**.
- Algoritmy: SHA-256, SHA-1, MD5, SHA-512 a CRC32. Pri označenom priečinku sa spočítajú všetky
  súbory v ňom (aj v podpriečinkoch).
- **Overiť podľa súboru…** alebo pravý klik na súbor so súčtami (`SHA256SUMS`, `x.iso.sha256`,
  `.md5` …) → **Overiť kontrolné súčty…** overí všetky súbory v ňom uvedené.
- **Uložiť…** zapíše súčty do súboru, ktorý prečíta aj `sha256sum -c`; **Kopírovať** ich dá do schránky.
- **Hľadať na VirusTotal** otvorí v prehliadači výsledok kontroly súboru podľa jeho súčtu.
  Súbor sa nikam neodosiela – ak ho VirusTotal ešte nepozná, stránka to povie.
- Na serveri sa súčty počítajú priamo na ňom cez SSH (`sha256sum`, `md5sum` …), nič sa nesťahuje.

## AI: Claude, ChatGPT, Gemini, Copilot a AI agent

Súbory sa dajú poslať do AI, ktorú už používate. Netreba kľúč ani nastavovanie – appka otvorí
okno služby v prehliadači a o odoslaní rozhodnete vy. Sama nikam nič neposiela.

Všetky AI funkcie sú v hornom menu **AI** (hneď za Nástrojmi) a pri súboroch aj v menu po pravom kliku.

1. Označte súbory → pravý klik → **AI → Spýtať sa AI…** (alebo v hornom menu **AI → Spýtať sa AI…**, `⌥⌘J`,
   na Linuxe a Windowse `Ctrl+Alt+J`).
2. Vyberte službu (Claude, ChatGPT, Gemini, Copilot) a **hotovú otázku** – zhrnutie, preklad, kontrola
   chýb, popis obrázka, vysvetlenie kódu, údaje do tabuľky, návrh názvov – alebo napíšte vlastnú.
3. **Otvoriť Claude** otvorí službu s vyplnenou otázkou. Súbory sú v schránke: v okne AI ich vložte
   (`⌘V` / `Ctrl+V`) alebo ich tam pretiahnite z panela. Krátke textové súbory (spolu do 6 000 znakov)
   môžu ísť rovno do otázky.

Gemini dostane otázku tiež v odkaze; keďže ho Google oficiálne nepopisuje, keď sú v otázke aj súbory, je celá
otázka pre istotu aj v schránke – ak by ju Gemini nevložil, stačí `⌘V` / `Ctrl+V`.
Copilot (copilot.microsoft.com) odkaz s otázkou nemá, preto sa otvorí len jeho stránka a otázka je v schránke – vložte ju
(`⌘V` / `Ctrl+V`).
Na Macu (a na Windowse) sa Claude môže otvoriť v appke Claude namiesto prehliadača.

**AI agent** (Claude Code, Gemini CLI, Codex alebo GitHub Copilot CLI) pracuje priamo so súbormi v priečinku – vie ich
čítať, upravovať, premenovať či triediť a na všetko sa najprv opýta. Pravý klik → **AI → Otvoriť AI
agenta v tomto priečinku** ho spustí v Termináli v priečinku panela. Treba ho raz nainštalovať,
napr. [Claude Code](https://code.claude.com/docs/en/quickstart) alebo
[GitHub Copilot CLI](https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/install-copilot-cli) (príkaz `copilot`, pri prvom spustení sa treba prihlásiť).

Všetko sa nastavuje v **Nastavenia → AI → Základ**: predvolená služba, vlastná adresa (napr. firemný ChatGPT),
ktorý agent sa má spúšťať (karta ukáže, či je nainštalovaný, a dá odkaz na návod), v ktorom
**termináli** sa otvorí – na Macu Terminál, iTerm, Ghostty, WezTerm, kitty alebo Alacritty, na Linuxe
Konsole, GNOME Terminal, Ghostty, kitty a ďalšie, na Windowse Windows Terminal, PowerShell alebo cmd;
ten istý terminál sa použije aj pre Otvoriť Terminál v tomto priečinku – a či sa má AI
zobrazovať v menu po pravom kliku. Čo do AI vložíte, spracuje daná služba podľa svojich podmienok –
citlivé a firemné súbory posielajte len tam, kde to smiete.

### AI v appke (odpovede priamo v appke)

AI môže odpovedať priamo v appke: cez **Lokálne AI** na tomto počítači ([Ollama](https://ollama.com), bez kľúča),
cez vlastný server (LM Studio a iné) alebo s vlastným API kľúčom (Claude, OpenAI, Gemini). Predvolene je to vypnuté.

**Lokálne AI:** v **Nastaveniach → AI → Základ** kliknite na **Nastaviť lokálne AI…**. Ak Ollama chýba, ponúkne sa
jej inštalácia. V katalógu je Gemma 4 (E2B 4,6 GB od 8 GB RAM, 12B 8 GB od 16 GB, 26B 18,7 GB od 32 GB; na Macu s čipom Apple 7,5 / 7,7 / 16,1 GB; licencia
Apache 2.0, číta text aj obrázky). **Stiahnuť** sa najprv opýta, priebeh je v okne Prenosy so Zrušiť. Do **Iný model**
môžete zadať meno z [knižnice Ollamy](https://ollama.com/library) (napr. `qwen3:8b`) alebo `hf.co/priestor/repozitár`;
jeho veľkosť, licenciu a nároky na pamäť si overte na stránke modelu. Vo výbere modelu sú všetky modely z Ollamy,
ktoré bežia na tomto počítači – cloudové a vzdialené lokálne AI nepoužije. Po stiahnutí z tejto karty sa model vyberie
a AI v appke sa zapne (ak iný nainštalovaný model vybraný nemáte).

Po zrušenom sťahovaní ostávajú v Ollame časti súborov; tlačidlo **Zmazať nedokončené sťahovanie…** (tu aj v **AI → Preklad**) ich po potvrdení zmaže, dokončené modely ostanú. Celé súbory bez modelu sa pri bežiacej Ollame, ktorú appka nespustila, mažú až po hodine (alebo po jej ukončení). V Linuxe sa tlačidlo ponúka len vtedy, keď Ollamu spúšťa sama appka (nie pri systémovej službe ani pri Ollame, ktorú ste spustili vy).

1. **Nastavenia → AI → AI v appke**: vyberte službu. Pri online službe vložte kľúč a **Uložiť** (kľúč ide do
   Kľúčenky, na Linuxe do peňaženky systému cez `secret-tool`, na Windowse do Správcu poverení). Odkaz
   **Kde získať kľúč** otvorí stránku služby. Pri vlastnom serveri zadajte adresu
   (napr. `http://localhost:1234/v1`) – kľúč netreba.
2. **Načítať zoznam** ukáže modely, ktoré služba ponúka; pre Claude je predvolený `claude-opus-5-5`.
   **Vyskúšať** pošle krátku skúšobnú otázku.
3. V okne **Spýtať sa AI** vyberte **Odpoveď tu – … (API)**. Pod otázkou vidíte, čo a kam sa odošle
   (textové súbory do 200 kB, obrázky zmenšené na 1568 px, PDF do 20 MB; ostatné sa neodošle).
   Odpoveď sa ukáže v samostatnom okne – dá sa skopírovať alebo uložiť ako `.md`.
4. **Hromadné premenovanie → Navrhnúť názvy cez AI**: AI prečíta obsah označených súborov (po 15)
   a navrhne názvy; pole vedľa tlačidla je na pokyny („dátum na začiatok“, „bez diakritiky“).
   Prípona sa zachová a návrhy vidíte v tabuľke – premenuje sa až po **Premenovať**. Pravidlá okna
   (maska, nahradenie, malé písmená) sa použijú na návrhy AI.

5. Keď prenos zlyhá alebo sa server nedá načítať, okno s chybou má tlačidlo **Vysvetliť cez AI** –
   odošle sa len text chyby (nie súbory) a AI po ľudsky povie, čo sa stalo a čo s tým.
   Zlyhaný prenos v okne **Prenosy** má tú istú položku v ponuke.
6. **Slovami** – napíšte vetu a kliknite na **Vyplniť (AI)**; odošle sa len táto veta a AI vyplní
   formulár, ktorý pred čímkoľvek skontrolujete:
   - **Hľadať súbory**: „fotky z leta 2024 väčšie ako 5 MB“ → masky `*.jpg *.heic …`, veľkosť a dátumy
     (samotné hľadanie beží na vašom počítači alebo serveri; viac masiek oddelených medzerou funguje aj
     bez AI).
   - **Voľby kopírovania → Vynechať → ✨**: „bez node_modules, dočasných súborov a videí“ →
     do poľa sa doplní `node_modules/, *.tmp, *~, *.mp4 …`.
   - **Naplánovať prenos → Slovami**: „každý pracovný deň o 22:00, nechať 5 verzií“ → kedy, čas, dni
     a spôsob ukladania. Zdroj a cieľ ostávajú z prenosu.
7. **Porovnať priečinky → Zhrnúť (AI)**: pár viet o tom, čo sa líši a čo synchronizovať. Pred odoslaním
   okno ukáže presne to, čo odíde – cesty rozdielov (najviac 300), nikdy obsah súborov – a odošle až po
   **Odoslať**.
8. **AI → Roztriediť priečinok (AI)…**: AI dostane len názvy súborov v priečinku (najviac 300)
   a navrhne podpriečinky (Faktúry, Fotky/2024 …). Návrh vidíte v tabuľke; cieľ sa dá upraviť, čo má
   ostať, odznačte, potom **Presunúť označené**. Nič sa neprepíše (súbor, ktorého meno v cieli už je,
   ostane na mieste) a kým je okno otvorené, **Vrátiť späť** všetko presunie naspäť a vytvorené priečinky
   zmaže, ak sú prázdne.
9. **AI → Čo s označenými? (AI)…**: označte v paneli (priečinok na tomto počítači) najviac 100
   položiek a AI dostane len ich **mená, či ide o priečinok alebo súbor, a veľkosti** – nikdy obsah (okno
   hovorí, na ktorý server to ide). Navrhne najviac 6 krokov z pevného zoznamu: zbaliť do ZIP, urobiť
   PDF, konvertovať na JPEG/PNG, rozpoznať text, zapísať kontrolné súčty SHA-256 (`SHA256SUMS.txt`),
   presunúť do **nového** podpriečinka, premenovať jednu položku (prípona ostane) alebo skopírovať do
   druhého panela (bežný prenos s overením). **Nič sa nemaže ani neprepisuje.** Každý krok appka sama
   prísne overí (neznáme akcie, cudzie čísla položiek a nebezpečné mená vypadnú), vy ich vidíte
   v tabuľke, môžete odznačiť a až **Vykonať označené** ich spustí jeden po druhom. Potom sa návrh
   zruší – nový si vypýtate tlačidlom **Navrhnúť**.

Platíte službe podľa spotreby. Vlastný server (napr. Ollama na tomto počítači) nechá súbory doma.
Adresa vlastného servera musí byť `https://`, `http://` je povolené len pre tento počítač a miestnu sieť.

### Rsync Commander ako nástroj pre AI (MCP)

Claude Desktop, Claude Code a ďalšie aplikácie s podporou **MCP** (Model Context Protocol) môžu Rsync
Commander používať ako nástroj. Napíšete AI, čo chcete, a ona si sama pozrie priečinky, porovná ich,
spustí kopírovanie s overením kontrolnými súčtami a sleduje ho. Pred každým krokom sa vás aplikácia opýta.

**Nastavenie:** **Nastavenia → AI → MCP**:
- **Skopírovať príkaz pre Claude Code**: príkaz vložte raz do terminálu.
- **Skopírovať nastavenie pre Claude Desktop**: v Claude Desktop otvorte *Nastavenia → Developer → Edit Config*,
  vložte časť „rsync-commander“ do „mcpServers“ a Claude reštartujte.

Na Linuxe a vo Windowse ide o príkaz `rscc mcp`. Na Macu potrebuje Python 3 (`brew install python` alebo
`xcode-select --install`). Prehľad: `rscc mcp --help`.

**Príklady, čo napísať:**
- „Zálohuj priečinok Dokumenty na server zaloha:/data a over, že dorazil celý.“
- „Porovnaj ~/Projekty s kópiou na serveri a povedz, čo na nej chýba.“
- „Ktorý prenos dnes zlyhal a prečo?“ (číta logy prenosov, aj tých z okna appky a naplánovaných)
- „Nájdi v Stiahnutých všetky PDF faktúry.“
- „Zhoduje sa ~/Fotky/2026 s kópiou na NAS? Over to kontrolnými súčtami.“

**Čo AI smie:**
- **Povolené vždy:** prezerať priečinky (aj na serveri cez SSH), hľadať súbory, porovnávať, počítať
  kontrolné súčty, kopírovať a overovať.
- **Presun a zrkadlenie** mažú súbory, preto sú vypnuté. Povolíte ich prepínačom `rscc mcp --allow-changes`
  v nastavení aplikácie s AI. Aj potom má AI najprv spraviť skúšku nanečisto a ukázať vám výsledok.
- Bez `--allow-changes` kopírovanie **nikdy neprepíše** súbor, ktorý v cieli už je, a miestne cesty musia
  ležať v **domovskom priečinku**, v **dočasnom priečinku systému** alebo na **externom disku** (`/Volumes/…`
  na Macu, `/media`, `/run/media`, `/mnt` na Linuxe, iné písmeno disku vo Windowse); všetko ostatné (`/`,
  `/opt`, `/Applications`, `C:\` …) sa odmietne. Ani tam nemôžu byť zdrojom ani cieľom skryté priečinky
  a súbory (`.ssh`, `.config`, `.zshrc` …), `~/Library`, `AppData`, priečinky s programami (každý priečinok
  z `PATH`, `~/bin`, `~/Applications`), `LaunchAgents`/`LaunchDaemons`, priečinok `Startup` vo Windowse
  a profily PowerShellu (`Documents/PowerShell`, `Documents/WindowsPowerShell`) a nepreniesu sa ani zvnútra
  kopírovaného priečinka (bez ohľadu na veľké a malé písmená). Rovnaké pravidlá platia pre výpis,
  hľadanie, porovnanie a kontrolné súčty; `hidden: true` sa ignoruje. Kontrolné súčty sa počítajú len pre
  obyčajné súbory. Sieťové cesty Windowsu (`\\server\share`) sa odmietnu. Server, ktorého kľúč ešte
  nepoznáte, sa nepripojí (otázka na jeho kľúč sa nezobrazí, odpoveď je „nie“).
- **Servery** len cez SSH (`user@server:/cesta`); démon rsyncu (`rsync://…`, `server::…`) sa odmietne vždy.
  Ako na tomto počítači sú povolené len domovský priečinok na serveri (`~/…`, relatívne cesty, `/home/<meno>/…`,
  `/Users/<meno>/…`, `C:/Users/<meno>/…`), `/tmp` a disky (`/mnt/…`, `/media/…`, `/Volumes/…`, `/volume1/…`,
  `/share/…`) – webové priečinky ako `/var/www`, `/srv`, `~/public_html` či `/volume1/web` nie. V nich sa odmietnu skryté mená,
  `Library`, `AppData`, `LaunchAgents`, `Startup`, `PowerShell`/`WindowsPowerShell`, `~/bin` a `~/Applications`
  (bez ohľadu na veľkosť písmen, aj s podobnými písmenami ako `ſ`), zdieľané profily Windowsu (`C:/Users/All Users`, `Default`, `Public`), systémové priečinky
  NAS (`@appstore` …), časti cesty začínajúce `-`, systémový disk servera s macOS
  (`/Volumes/Macintosh HD/usr` …), ďalej spätné lomky, `C:priečinok`, zástupné
  znaky, `..` a cudzie `~meno` – aj s `--allow-changes`. Symbolické odkazy na serveri sa odtiaľto overiť
  nedajú – odkaz v obyčajnom priečinku môže viesť inam. Preto prenosy, ktoré spustí AI, symbolické odkazy nikdy
  neprenášajú a kopírovanie sa odmietne, keď je v cieli odkaz tam, kam by prišiel priečinok (súbory by sa zapísali
  cezeň). Kontrolné súčty spracujú najviac 20 GB naraz.
- **Model ochrany (oba režimy):** miesta s prihlasovacími údajmi (kľúče SSH a GPG, tokeny služieb a nástrojov,
  profily prehliadačov, správcovia hesiel, história príkazov …) AI nikdy nemôže čítať ani kopírovať a miesta, ktoré
  sa spúšťajú pri prihlásení či štarte (štartovacie súbory shellu, autostart, LaunchAgents, profily PowerShellu,
  priečinky s programami), nikdy nemôže zapisovať – s `--allow-changes` aj bez neho. Rozpoznávajú sa podľa miesta
  **aj** podľa identity súboru, takže iný zápis cesty, symbolický odkaz, pevný odkaz ani cieľ odkazu to neobídu.
  Predvolený režim navyše skrýva skryté súbory a systémové priečinky. **Hranice, otvorene:** zoznam je podľa mena
  a miesta a nemôže byť úplný; súbory `.env` a kľúče uložené inde (napr. `*.pem` v Dokumentoch) sa **nerozpoznajú**;
  kópia domovského priečinka na inom disku (záloha, klon) sa **nerozpozná**. Skutočné tajomstvá preto nechovajte
  tam, kam smie AI čítať.
- **Heslá k serverom** sa berú len z peňaženky systému (Kľúčenka, KWallet/GNOME Keyring, Správca
  poverení) alebo zo SSH kľúča. Nikdy ich nevidí AI.
- Názvy súborov a výpisy, ktoré AI dostane, sú len dáta. Rsync Commander jej to výslovne hovorí, ale
  aj tak na nebezpečné kroky (mazanie) dohliadajte vy.
- Keď sa aplikácia s AI odpojí, prenosy, ktoré spustila, sa zrušia.

## Preklad súborov bez internetu

`rscc translate` preloží titulky a dokumenty na tomto počítači cez [Ollamu](https://ollama.com). Používa sa len model, ktorý beží u vás: adresa je vždy `127.0.0.1`, nič z počítača neodíde a modely označené ako cloudové sa odmietnu.

Na počítači, ktorý zdieľate s inými ľuďmi, by program iného používateľa mohol obsadiť port Ollamy (`127.0.0.1:11434`) a dostať text, ktorý prekladáte. Na takom počítači najprv spustite vlastnú Ollamu a nechajte ju bežať.

- **Formáty:** srt, vtt (čísla a časy ostanú), txt, md, docx, odt, epub (formátovanie ostane) a tri nižšie.
- **Titulky z videa (mkv, webm):** **Preložiť…** na videu ukáže jeho stopy s titulkami a vy vyberiete jednu (predvolene prvá textová stopa v zdrojovom jazyku, inak prvá textová). Preložiť sa dajú textové stopy (SRT, ASS/SSA, WebVTT); obrazové titulky (PGS, VobSub) sú v zozname sivé s dôvodom „obrazové titulky sa nedajú preložiť“. Video sa len číta: stopa sa vyberie do súkromného priečinka prekladu. Výsledok vznikne vedľa videa ako `Video.sk.srt` (`.vtt` pri WebVTT), pod týmto menom ho prehrávače ako VLC, mpv, Plex či Jellyfin načítajú samy; čiastočný výsledok je `Video (sk, čiastočný).srt`, ten sa schválne nenačíta. ASS/SSA sa prevedie na SRT: text a časy ostanú, štýly, polohy a efekty sa zahodia (upozorní na to poznámka). Treba MKVToolNix (`mkvmerge`, `mkvextract`); keď chýba, appka ponúkne doplnenie ako pri ostatných nástrojoch na videá. Stop a pokračovanie fungujú pre každú stopu zvlášť (`rscc translate Video.mkv --tracks` ich vypíše, `--track N` vyberie jednu). Titulky z mp4/m4v sa nepodporujú.
- **PDF a obrázky (png, jpg, tif, heic):** preloží sa text dokumentu a výsledok je textový súbor vedľa originálu, `meno (sk).txt` (nikdy nie preložené PDF); strany oddeľujú riadky `--- 2 ---`. Ak je v PDF textová vrstva, použije sa; skeny a obrázky prejdú rozpoznávaním textu systému (Vision v macOS, tesseract alebo Windows OCR inde). Limity: 500 strán, 200 MB na PDF, 100 MB na obrázok, 8 MB textu, 30 minút rozpoznávania; PDF zamknuté heslom treba najprv odomknúť. Samotné `rscc` číta textovú vrstvu cez pypdf alebo pdftotext a skeny cez tesseract.
- **Výsledok:** nový súbor vedľa originálu, `meno (sk).prípona`; originál sa nikdy neprepíše a obsadené meno dostane číslo.
- **Inštalácia Ollamy:** keď chýba, **Nastavenia → AI → Preklad**, **Pomocné nástroje** aj **Funkcie a doplnky** ponúknu **Nainštalovať Ollamu…**. Kým nepotvrdíte ukázaný príkaz, nič sa nedeje: na macOS `brew install ollama` v Termináli (bez Homebrew sa otvorí stránka na stiahnutie), vo Windowse `winget install -e --id Ollama.Ollama` (bez wingetu sa otvorí stránka), na Linuxe balík distribúcie cez apt, ak existuje. Inak okno ukáže oficiálny príkaz `curl -fsSL https://ollama.com/install.sh | sh` na skopírovanie: vypýta si heslo správcu a nainštaluje systémovú službu, preto ho appka sama nikdy nespúšťa. Po inštalácii sa vráťte do okna alebo kliknite **Skontrolovať znova**.
- **Stiahnutie modelu:** v katalógu v Nastaveniach → AI → Preklad kliknite **Stiahnuť (veľkosť)** a potvrďte (potvrdenie ukáže veľkosť, voľné miesto na disku, upozornenie, keď má počítač na model málo pamäte, a odkaz na [podmienky Gemma](https://ai.google.dev/gemma/terms), ktoré platia pre TranslateGemma). Priebeh je v katalógu aj v Prenosoch, na oboch miestach so **Zrušiť**; sťahuje sa jeden model naraz a zatvorenie Nastavení ho nezastaví. Keď prerušené sťahovanie spustíte znova, Ollama obvykle pokračuje tam, kde skončila; staršie verzie môžu začať odznova. **Zmazať…** model odstráni (po potvrdení; prídu oň aj iné programy, ktoré používajú Ollamu; kým ju používa preklad, odmietne sa). V termináli: `rscc translate --models`, `rscc translate --pull translategemma:12b`, `rscc translate --remove translategemma:12b` (`--yes` preskočí otázku). Sťahujú a mažú sa len modely z katalógu appky a bez vášho potvrdenia sa nestiahne nič.
- **Ollama sa spúšťa a zastavuje sama:** keď je Ollama nainštalovaná, ale nebeží, appka na čas prekladu spustí `ollama serve` (len na `127.0.0.1`, s vypnutými cloudovými funkciami, výstup je v súbore `ollama-serve.log` v priečinku s logmi) a asi minútu po poslednom preklade ju zastaví, aby model nedržal pamäť. Povie to riadok v Prenosoch a ponúkne **Nechať bežať** (do skončenia appky) a **Zastaviť teraz**. Ollamu, ktorú ste spustili sami (terminál, aplikácia Ollama, služba), appka nikdy nezastavuje. Na macOS sa použije aj program vnútri aplikácie Ollama (`Ollama.app/Contents/Resources/ollama`); okno aplikácie sa nikdy nespúšťa, takže ak tento program chýba, spustite Ollamu sami. `rscc translate` s viacerými súbormi v jednom volaní drží jednu Ollamu pre všetky; v skripte, ktorý ho volá po jednom súbore, spustite `ollama serve` sami alebo pošlite všetky súbory v jednom volaní, inak sa model načíta zakaždým znova. Vypnete to v Nastaveniach → AI → Preklad (**Spúšťať a zastavovať Ollamu automaticky**) alebo cez `rscc translate --no-start-ollama`. Ak vo Windowse zavriete appku, kým ňou spustenú Ollamu ešte používa iný preklad (napríklad `rscc`), Ollama ostane bežať, kým ju nezastavíte alebo sa neodhlásite.
- **Použitie:** `rscc translate kniha.epub --to sk` (ďalej `--from`, `--tone formal|informal`, `--model`, `--json`). `rscc translate --status` ukáže, či Ollama beží, aké modely sú nainštalované, odporúčaný model podľa pamäte a grafickej karty tohto počítača a krátku poznámku ku každému modelu.
- **Slovník:** `--glossary vyrazy.txt` je súbor v UTF-8, na každom riadku jedna dvojica `zdroj = cieľ` (poslúžia aj dva stĺpce oddelené tabulátorom alebo `.csv` z tabuľky); riadky začínajúce `#` sú komentáre. Najviac 200 položiek po 100 znakov na stranu; modelu sa pošlú len výrazy, ktoré sa v úseku nachádzajú. Napríklad:

  ```
  # moje výrazy
  printer = tlačiareň
  invoice = faktúra
  ```

- **Rýchlosť:** krátke susedné riadky (napríklad obsah knihy) sa posielajú naraz, takže ide rýchlejšie.
- **Z okna (macOS, Linux, Windows):** pravý klik na súbor → Rýchle akcie → **Preložiť…** (srt, vtt, txt, md, docx, odt, epub). V okne zvolíte cieľový a zdrojový jazyk, tón, model a slovník; každý súbor má v Prenosoch svoj riadok s priebehom, poslednou preloženou vetou a odhadom času (súbory sa prekladajú po jednom). Keď Ollama len nebeží, položka ostáva dostupná a appka ju spustí sama (ak ste automatické spúšťanie nevypli); ak sa potom ukáže, že chýba model, dostanete postup. Keď Ollama chýba alebo nie je stiahnutý žiadny model, položka je vypnutá a pod ňou je **Ako nainštalovať prekladač…** s postupom (na Macu otvorí **Pomocné nástroje**, kde sú Ollama a prekladový model zvlášť). **Stop** uloží rozpracovaný preklad; pri ďalšom **Preložiť…** toho istého súboru do toho istého jazyka sa ponúkne **Pokračovať** alebo **Začať odznova**. Ollama a model sú aj v **Pomocných nástrojoch**; kto chce viac, nájde samostatný program [Perfect Offline Translator](https://offlinetranslator.app).
- **Okno prekladu:** otvorí sa pri spustení prekladu (jedno pre súbory spustené naraz) a ukazuje súbor, jazyk, model, priebeh, zostávajúci čas a preložený text, ako pribúda; pri veľmi dlhom texte drží len koniec. **Zastaviť** zastaví bežiaci súbor, **Pokračovať** ho dokončí s pôvodnými voľbami, **Uložiť doterajší preklad…** zapíše čiastočný súbor; po dokončení je tam **Ukázať v paneli** a **Kopírovať text**. **Zavrieť** zavrie len okno, preklad ide ďalej; **Zobraziť preklad** v riadku v Prenosoch ho otvorí znova.
- **Z menu AI:** **AI → Preložiť…** urobí to isté pre súbory označené v aktívnom paneli (za rovnakých podmienok ako vyššie je vypnuté s dovetkom „(treba Ollamu a model)“ a pod ním je **Ako nainštalovať prekladač…**). Rýchla akcia po pravom kliku ostáva ako bola.
- **Ľubovoľná dvojica jazykov:** v okne je **Preložiť do** a **Z jazyka** (predvolene *Automaticky*), takže angličtina → francúzština alebo nemčina → slovenčina fungujú rovnako ako čokoľvek → slovenčina. Jazykov je 51 (tie, ktoré majú modely TranslateGemma; regionálne varianty ako `pt-br` či `zh-tw` fungujú v `rscc translate --to`) a ich názvy sa ukazujú v jazyku appky. Keď model nie je známy tým, že by zvolený zdrojový alebo cieľový jazyk podporoval, okno ukáže poznámku (nikdy nič neblokuje); Hy-MT3 je označený ako „jazyky nie sú známe“, lebo katalóg preň zoznam nemá.
- **Slovník v okne:** slovník určuje, ako sa majú vždy prekladať mená, odborné výrazy a iné slová; väčšinou ho netreba, bežné slová model pozná. **Slovník (nepovinný)** → **Nový…** otvorí malú tabuľku s dvoma stĺpcami *Výraz v origináli* a *Preklad*: vpíšte dvojice (Enter alebo Tab posúva ďalej), alebo vložte dva stĺpce skopírované z tabuľkového programu, a stlačte **Uložiť**. Miesto ani formát nevyberáte: súbor si appka drží vo vlastnom priečinku; ak v ňom slovník toho jazyka už je, otvorí sa ten. **Otvoriť ako text** upraví ten istý súbor v textovom editore. **Vybrať…** vezme súbor, ktorý už máte: `zdroj = cieľ` na riadok (ako vyššie), dva stĺpce oddelené tabulátorom, alebo `.csv` z tabuľky (čiarky či bodkočiarky, uložené ako UTF-8). Pri stlačení **Preložiť** sa súbor prečíta znova. **Zrušiť výber** preloží bez slovníka. **Čo je slovník a kde ho vziať?** pod tlačidlami to vysvetlí priamo v appke a odkáže na stránky, kde sa dajú vyhľadať úradné výrazy (IATE, terminológia Microsoftu).
- **Pre každý jazyk vlastný slovník:** **AI → Slovníky prekladu…** (alebo **Nastavenia → AI → Preklad → Slovníky**) priradí súbor cieľovému jazyku: zvoľte jazyk a **Vybrať…** alebo **Nový…**; **Upraviť** ho otvorí v tej istej tabuľke (komentáre a nezmenené riadky ostanú, ako boli; súbor `.csv` sa neprepisuje – appka uloží vlastnú kópiu; súbor, ktorý sa nedá prečítať, sa neprepíše: dostanete číslo riadku a **Otvoriť ako text**), **Odobrať** len zabudne priradenie (súbor ostane). Okno **Preložiť…** predvyberie slovník zvoleného cieľového jazyka a pri zmene jazyka ho vymení, kým si sami nevyberiete alebo výber nezrušíte. **Používať vždy pre tento jazyk** v okne uloží vybraný súbor pre ten jazyk. Chýbajúci alebo pokazený súbor okno ukáže pod poľom a preložiť sa dá aj bez neho. Pokračovanie v preklade ostáva pri slovníku, s ktorým sa začal.
- **Nastavenia → AI → Preklad:** ukáže, či Ollama beží, nebeží alebo nie je nainštalovaná, nainštalované modely, odporúčanie podľa pamäte a grafickej karty tohto počítača a katalóg modelov s nárokmi na disk a RAM, podporovanými jazykmi a pri každom tlačidlo **Stiahnuť** / **Zmazať…** (príkaz `ollama pull …` je v tooltipe), a odkaz na ollama.com. Tu si zvolíte aj **predvolený model, cieľový jazyk a tón**; okno Preložiť… sa s nimi otvára.
- **Priebežné ukladanie:** preklad sa ukladá po každej hotovej požiadavke, takže pri ukončení appky, páde alebo výpadku prúdu sa stratí najviac požiadavka, ktorá práve bežala. **Preložiť…** toho istého súboru do toho istého jazyka potom ponúkne **Pokračovať**. V termináli: `rscc translate SÚBOR --to sk --resume`.
- **Uložiť, čo je hotové:** po **Stop** (tlačidlo v riadku v Prenosoch alebo v okne **Preložiť…**) **Uložiť doterajší preklad…** zapíše skutočný súbor vedľa originálu, napríklad `zmluva (sk, čiastočný).docx`: preložené úseky sú na svojom mieste, zvyšok ostane v pôvodnom jazyku. Nič sa neprepíše (obsadené meno dostane číslo), uložený stav ostáva, takže **Pokračovať** ďalej funguje a konečný súbor tým nie je dotknutý. V termináli: `rscc translate SÚBOR --to sk --save-partial`.

**Ktorý model?**

| Model | Disk | Pamäť (RAM) | Na čo |
|---|---|---|---|
| TranslateGemma 4B | asi 3,3 GB | 8 GB | rýchle skúšky; kvalita je zreteľne slabšia |
| TranslateGemma 12B | asi 8 GB | 16 GB | **odporúčaný**: dokumenty a titulky |
| TranslateGemma 27B | asi 17 GB | 32 GB a viac; na Linuxe a vo Windowse aj grafická karta so 16 GB | náročné texty; najlepší štýl, pomalý |

Hy-MT3 (najmenší model) sa medzi nainštalovanými nájde podľa názvu `hy-mt`.

### Čo sme testovali

Apple M4, 24 GB RAM, Ollama 0.40.25, angličtina → slovenčina:

- **Krátke obchodné texty** (8 viet): 4B 8 s, 12B 23 s. 4B primiešava české slová a robí chyby v rodoch, 12B je takmer správny.
- **36 titulkov:** 4B asi 23 s.
- **Moby Dick** (EPUB z Projektu Gutenberg), 1. kapitola s 12B: čitateľné, no so slovnými chybami (nadpis „THE WHALE“ sa zmenil na „VLAK“). Dlhé odseky išli rýchlosťou asi 35 znakov za sekundu, pamäť asi 9 GB.
- **Moby Dick, prvé štyri odseky** (asi 2 750 znakov) so 27B: 6 min 44 s (asi 7 znakov za sekundu), pamäť 16,6 GB, Mac silno swapoval. Štýl je zreteľne lepší, chyby ostali („Volajte mi Izmael“, „lath and plaster“ → „šalátové dosky“).

Notebook s Linuxom, NVIDIA RTX 3060 Laptop so 6 GB, 41 GB RAM, Ollama 0.40.15, angličtina → slovenčina; každý text raz, počas bežnej práce na počítači:

- **36 titulkov:** 4B 9 s, 12B 99 s.
- **Moby Dick, tie isté štyri odseky:** 4B 14 s (asi 195 znakov za sekundu), 12B 2 min 53 s (asi 16 znakov za sekundu). 4B sa celý zmestí na grafickú kartu, z 12B beží asi štvrtina na procesore, preto ten rozdiel.
- **Kvalita:** 12B je zreteľne lepší. 4B si občas vymyslí slovo alebo význam. „Service contract“ preložili oba ako „Služobná zmluva“.

**Záver:** 12B na dokumenty a titulky; 27B na náročné texty na Macoch s čipom Apple a 32 GB a viac, alebo na počítačoch s Linuxom a Windowsom s 32 GB a grafickou kartou s aspoň 16 GB. Bez takej karty appka odporučí najviac 12B; 27B si môžete zvoliť sami. Preložená kniha stačí na pochopenie, nie na vydanie.

Rýchlosť závisí od vášho počítača; silná grafická karta veľmi pomáha. **Vaše vlastné výsledky radi uvítame** (počítač, RAM/GPU, model, jazyková dvojica, čas, aká bola kvalita) ako [issue](https://github.com/Lacike007/rsync-commander/issues/new/choose) v repozitári projektu alebo e-mailom na <rsynccommander.relapse181@passmail.net>.

## Prepis reči s priebežným ukladaním

**Prepísať reč na text** (pravý klik na zvukový alebo video súbor → Rýchle akcie) prepíše reč na text na tomto počítači cez [whisper.cpp](https://github.com/ggml-org/whisper.cpp); nič sa neposiela na internet. Na Macu nainštalujete whisper.cpp tak, ako ukazujú **Pomocné nástroje**; na Windowse tlačidlom **Nainštalovať whisper.cpp** v **Nastavenia → AI → Prepis reči**; na Linuxe z balíka distribúcie alebo zostavením z projektu. Modely (`ggml-*.bin`) sa na všetkých troch sťahujú a spravujú v **Nastavenia → AI → Prepis reči**, len keď kliknete.

- **Najprv nastavenia:** okno sa pýta na **model** (nainštalované, predvolený je vopred vybraný a riadok hovorí, ktorý model sa použije, s poznámkou o rýchlosti a kvalite), **jazyk** (**Automaticky** alebo konkrétny), **výstup** (`.txt`, voliteľne titulky `.srt` a `.vtt` s časmi) a **Preložiť reč do angličtiny** (vstavaný preklad whisperu; len viacjazyčné modely, predvolene vypnuté).
- **Okno naživo a Prenosy:** každý súbor má riadok v Prenosoch (súbory idú po jednom) a okno s doterajším textom, ktoré sa posúva, dá sa v ňom označovať a má **Kopírovať text**. Percentá sa počítajú z konca posledného segmentu a dĺžky súboru; keď dĺžka nie je známa, percentá sa neukazujú. **Zobraziť prepis** v riadku okno znova otvorí.
- **Kde je výsledok:** po dokončení okno ukazuje **Uložené: meno.txt** (aj `.srt` a `.vtt`) a celú cestu k priečinku, v ktorom leží originál; **Ukázať v paneli** ten priečinok otvorí v aktívnom paneli a súbory označí. To isté platí po **Uložiť doterajší prepis…**.
- **Priebežné ukladanie:** každý hotový segment sa ihneď uloží do súkromného priečinka appky, takže ukončenie, pád alebo výpadok prúdu stratí najviac segment, ktorý práve bežal. **Stop** všetko ponechá; pri ďalšom **Prepísať…** toho istého súboru s rovnakým modelom a jazykom sa ponúkne **Pokračovať** (whisper začne od posledného hotového segmentu) alebo **Začať odznova**. Ak sa zdrojový súbor zmenil (veľkosť alebo dátum), uložený stav sa nepoužije.
- **Uložiť, čo je hotové:** **Uložiť doterajší prepis…** zapíše `prednaska (čiastočný).txt` vedľa originálu a nič neprepíše; stav ostáva, takže **Pokračovať** ďalej funguje.
- **Bezpečné aj s nepriateľským zvukom:** text je len čistý text, riadiace znaky sa odstránia, dĺžka riadku aj celku je obmedzená a nič sa nepodáva shellu. Stop aj ukončenie appky ukončia celý proces vrátane pomocných procesov whisperu.
- **Terminál:** `rscc transcribe prednaska.mp3 --language sk --format txt,srt` (ďalej `--model`, `--translate`, `--json`, `--resume`, `--save-partial`, `--models`); pozri `man rscc`.

## Otvoriť archív ako priečinok

Stlačte **Enter** (alebo dvojklik) na archíve – zip, tar, tar.gz / bz2 / xz / zst, 7z, rar,
cab, lha, cpio, xar, deb, rpm – a panel ukáže, čo je vnútri. Hlbšie a späť sa chodí bežnými
klávesmi; riadok `..` navrchu z archívu vyjde.

- **Skopírovať von:** označte položky a stlačte **F5** (alebo ich potiahnite do druhého
  panela, alebo ⌘C a ⌘V). Appka ich rozbalí do dočasného priečinka a skopíruje do cieľa.
- **Otvoriť súbor:** Enter ho rozbalí do dočasného priečinka a otvorí v jeho bežnej aplikácii.
- **Len na čítanie:** do archívu sa nedá kopírovať, presúvať, mazať ani v ňom premenovávať;
  appka to pri pokuse povie. Ak chcete archív otvoriť v jeho vlastnej aplikácii, použite pravý
  klik → **Ukázať vo Finderi**.
- Archívy `arj` a tie 7z či rar, ktoré vstavaný tar neprečíta, potrebujú 7-Zip:
  `brew install sevenzip`. Bez neho Enter na `.arj` otvorí súbor v jeho predvolenej aplikácii.
- Do archívu vnútri archívu sa nevchádza; najprv ho skopírujte von.

## Funkcie a doplnky

Appka toho vie veľa a nemusíte používať všetko. **Pomocník → Funkcie a doplnky…** (na Macu aj v menu appky, v menu ikony v lište, ako tlačidlo v **Pomocných nástrojoch** a na poslednej karte tipov na začiatok) otvorí jedno okno s funkciami **zoradenými podľa toho, čo chcete robiť**: prepis reči na text, preklad súborov, nástroje PDF, videá a titulky, dokumenty do PDF, archívy, posielanie do TV, rozpoznanie textu, fotky HEIC, USB kľúče a disky (Linux), sieťové disky a heslá (Linux) a asistent AI. Skupiny, ktoré na vašom systéme neexistujú (napr. fotky HEIC na Macu), sa nezobrazia.

Každá skupina ukáže jednou vetou, čo vám dá, či je **pripravená**, alebo čo **chýba**, približnú veľkosť sťahovania tam, kde ju poznáme, a programy mimo appky, ktoré používa, s licenciou tam, kde ju projekt uvádza (žiadny nie je súčasťou appky). Potom:

- **Nainštalovať** sa ukáže len tam, kde systém má bezpečný automatický spôsob, ktorý appka už používa: Homebrew v Termináli na Macu, winget v okne konzoly (a inštalátor whisper.cpp v Nastaveniach) na Windowse, okno systému na heslo s `apt` na Linuxe. Najprv ukáže **presný príkaz**; nič sa nenainštaluje bez vášho potvrdenia.
- **Ako na to ručne** vypíše ten istý príkaz (alebo stránku samotného programu, len https) pre každú chýbajúcu časť. Modely (prepis reči, preklad) sa nikdy nesťahujú potichu: **Nastavenia modelu…** vedie na kartu Nastavení, kde si ich vyberiete a stiahnete.
- **Zobrazovať v ponukách** (pri skupinách s položkami v ponukách) vypne položky ponúk a rýchle akcie tejto skupiny – sú skryté, nielen zašednuté – takže appka je jednoduchšia. Nastavenie sa ukladá pre tento počítač; v tomto okne ho kedykoľvek zapnete späť.

Inštalátor pre Windows má stránku **Čo chcete používať?** s tými istými skupinami (predvolene všetko zaškrtnuté). Inštalátor nič navyše neinštaluje: len si zapamätá výber; pri prvom spustení appka skryje nezaškrtnuté skupiny z ponúk a ak ste niečo vynechali, otvorí toto okno s vyznačeným výberom. Tichá inštalácia, jednoklikové aktualizovanie a winget stránku nezobrazia a vaše nastavenia nikdy nezmenia.

## Pomocné nástroje

**Pomocné nástroje…** v menu appky, v menu ikony v lište a v Nastaveniach vypíšu nástroje,
na ktorých appka stojí – rsync, ssh, tar, 7-Zip, Homebrew – a voliteľné (LibreOffice, MKVToolNix pre zvukové stopy a titulky v MKV, Ghostscript na zmenšenie PDF, qpdf na Linuxe, whisper.cpp a ffmpeg pre
prepis reči; na Linuxe aj udisks2, exfatprogs, dosfstools a ntfs-3g pre vymazanie alebo premenovanie kľúča, karty či externého disku) s tým, na čo ktorý je, či je
nainštalovaný a akým príkazom sa doplní. Voliteľné nástroje appka nepribaľuje – použije ich, len keď sú nainštalované. Príkaz spustite v Termináli a stlačte
**Skontrolovať znova**. Okno sa raz, pri prvom spustení, otvorí samo, len ak chýba rsync alebo ssh alebo je príliš slabý; všetko voliteľné sa vyberá vo [Funkciách a doplnkoch](#funkcie-a-doplnky).

Okno je rozdelené na karty **Základ**, **Dokumenty**, **Zvuk a video** a **Preklad a cloud**; číslo za názvom karty hovorí, koľko jej nástrojov chýba alebo je zastaraných. Okno sa dá zväčšiť a zmenšiť, každá karta sa posúva zvlášť a na Macu sa popri ňom dá appka ďalej používať (zavrie ho Esc alebo ⌘W).

Pri každom nainštalovanom nástroji je aj jeho **verzia**. Nástroj pod najnižšou verziou, s ktorou appka vie pracovať
(napr. Ghostscript pod 10.03.1, ktorý má známe diery v bezpečnom režime), sa označí ako príliš starý. Tlačidlo
**Aktualizovať** použije správcu balíkov, ktorým bol nástroj nainštalovaný – Homebrew na macOS, apt na Linuxe, winget
na Windowse – a najprv ukáže presný príkaz; spustí sa až po potvrdení (macOS: v Termináli; Linux: s oknom systému na
heslo; Windows: v okne konzoly). Nič sa neaktualizuje samo. Ručne nainštalovaný nástroj má namiesto toho **Otvoriť
stránku**, ktorá otvorí jeho stránku na stiahnutie. Nástroje pribalené k Windows inštalátoru (rsync, ssh) sa aktualizujú
spolu s appkou.

**Skontrolovať novšie verzie** (tlačidlo v Pomocných nástrojoch) sa pýta len správcu balíkov, ktorým bol nástroj
nainštalovaný, či existuje novšia verzia – Homebrew na macOS (`brew outdated`, z jeho lokálnych zoznamov, bez `brew
update`), apt na Linuxe (`apt-cache policy`, z lokálnych zoznamov balíkov; bez roota a bez `apt update`), winget na
Windowse (`winget upgrade`). Nič sa nesťahuje ani neinštaluje; výsledok sa potichu objaví pod nástrojom ako *Je novšia
verzia X*. Pri ručne nainštalovanom nástroji sa to zistiť nedá – riadok to povie a ukáže stránku nástroja. Výsledok sa
ukladá spolu s verziou, pre ktorú platí, takže po aktualizácii zmizne. **Nastavenia → Raz týždenne skontrolovať
novšie verzie nástrojov** (predvolene vypnuté) spraví tú istú kontrolu na pozadí najviac raz za 7 dní pri štarte appky
a nikdy nevyskakuje okno.

**Najnižšie bezpečné verzie.** Appka má pri niektorých nástrojoch zabudované minimum (Ghostscript 10.03.1, rclone
1.65). Každé vydanie môže v podpísanom manifeste aktualizácie (`rsync-commander-update.json`, podpis Ed25519) niesť
navyše krátky zoznam vyšších minimálnych verzií. Appka ho číta len keď podpis sedí, prísne ho overí a platí vyššie z
oboch čísel – manifest minimum len zvýši, nikdy nezníži. Nástroj pod zvýšeným minimom sa v Pomocných nástrojoch označí
aj s dôvodom; pri nástrojoch, čo otvárajú súbory z nedôveryhodných zdrojov (Ghostscript, qpdf, ffmpeg, MKVToolNix,
7-Zip, LibreOffice, tesseract), môže vydanie aj zakázať ich použitie (kde appka už dnes odmieta príliš starý
Ghostscript, použije zvýšené číslo). Manifest sa sťahuje z posledného vydania na GitHube najviac raz za deň – keď je
zapnuté *Raz denne skontrolovať, či vyšla nová verzia* alebo týždenná kontrola nástrojov, a vždy po stlačení
**Skontrolovať novšie verzie** – a ukladá sa lokálne (podpis sa pri každom načítaní overí znova). Staršie verzie appky
pridané pole ignorujú. Modely (prepis reči, preklad) sa nikdy neaktualizujú samy a kontrola „novšieho modelu“ neexistuje.

### Vlastná cesta k pomocnému programu

Appka hľadá pomocné programy (ffmpeg, qpdf, Ghostscript, MKVToolNix, 7-Zip, LibreOffice, rclone, Ollama, whisper.cpp, tesseract, git …) na obvyklých miestach, presne ako doteraz. Ak je ten váš inde, kliknite v jeho riadku na **Vybrať cestu…** a vyberte program; **Vrátiť predvolené** sa vráti k bežnému hľadaniu. Nástroj bez vlastnej cesty sa nemení. Nastavenie je spoločné pre appku na Macu, okno na Linuxe a vo Windowse aj terminálový nástroj: `rscc tools path` vypíše cesty, `rscc tools path ffmpeg /opt/tools/ffmpeg` jednu nastaví a `rscc tools path ffmpeg --reset` ju zruší.

Voľba sa overí hneď a neplatná cesta sa neuloží (ukáže sa dôvod): cesta musí byť úplná, súbor musí mať správne meno (`ffmpeg`, `qpdf`, `gs` …), byť spustiteľný a – bezpečnostné pravidlo – **patriť vám alebo správcovi (root) a nesmie byť zapisovateľný pre nikoho iného**; to isté platí pre jeho priečinky – počíta sa každý priečinok na ceste, aj cez symbolické odkazy; priečinok zapisovateľný pre skupinu je v poriadku len vtedy, keď je to vaša vlastná súkromná skupina (Linux, len lokálne účty – na Macu nikdy, ani pre účty z adresárovej služby). Vo Windowse musí byť súbor `.exe` na pevnom lokálnom disku (nie sieťovom, vymeniteľnom ani virtuálnom); v Program Files alebo vo vašom profile sa prijme hneď, inde (napr. `D:\tools`) appka skontroluje oprávnenia priečinka a ak tam môže zapisovať alebo ho vlastní ktokoľvek okrem vás, SYSTEM, správcov a TrustedInstaller (iný používateľ, skupina, Domain Users, Everyone…), raz sa opýta, či ho použiť aj tak (odpoveď sa zapamätá spolu s cestou; v `rscc` pridajte `--accept-shared`). Vo Windowse appka ukladá a spúšťa skutočnú cestu (po odkazoch a spojeniach) a povie vám, keď sa líši od vybranej; ak uložená cesta neskôr vedie cez odkaz alebo spojenie, je neplatná, kým ju nevyberiete znova. Program na sieťovom disku alebo na akomkoľvek disku bez skutočných vlastníkov súborov (bežný USB kľúč či SD karta s FAT/exFAT, NTFS, SMB/NFS/sshfs, zdieľané priečinky virtuálnych strojov) sa odmietne, lebo práva tam nič nezaručujú – skopírujte si ho na miestny disk. To platí aj pre odkaz na ceste, ktorý leží na takom disku (Mac, Linux). Na Macu a v Linuxe sa nezisťuje, či je disk vymeniteľný: kľúč so súborovým systémom, ktorý vlastníkov zachováva (APFS, Mac OS Extended so zapnutým vlastníctvom, ext4), sa posudzuje ako každý iný disk. Kontrolujú sa aj ACL: ak dovoľujú súbor alebo priečinok na ceste meniť niekomu inému, program sa neprijme. Nástroje `pdftotext`, `pdftoppm` a `git` nemajú v okne riadok; nastavujú sa len cez `rscc tools path`. Na Macu vyberte program vo vnútri balíka `.app` (napr. `LibreOffice.app/Contents/MacOS/soffice`), nie samotné `.app`. Ak vybraná cesta prestane platiť (odpojený disk, zmazaný súbor), appka sa vráti k bežnému hľadaniu a riadok to povie. Kontrola verzií platí pre taký nástroj ako zvyčajne; tlačidlo **Aktualizovať** sa preň neponúka – aktualizujte ho sami. Pri MKVToolNix vyberte `mkvmerge` (`mkvextract` sa vezme z toho istého priečinka), pri ffmpeg vyberte `ffmpeg` (rovnako `ffprobe`).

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


## TFTP: firmvér do switcha či routera

Switche, routery, IP telefóny a iné zariadenia často prijímajú firmvér alebo konfiguráciu cez TFTP.
**Nástroje → TFTP – zariadenie v sieti…** to zvládne bez ďalšieho programu:

- **Odoslať súbor do zariadenia**: označte súbor v paneli, zadajte adresu zariadenia (napr.
  `192.168.1.1`) a názov, pod ktorým ho zariadenie čaká, a kliknite na **Odoslať**.
- **Stiahnuť súbor zo zariadenia** (napr. zálohu konfigurácie): zadajte jeho názov; uloží sa do
  priečinka panela. Ak tam súbor s rovnakým menom už je, appka sa spýta.

TFTP nemá heslo ani šifrovanie, preto ho používajte len v miestnej sieti. Ak zariadenie neodpovedá,
skontrolujte adresu, či má zapnutý TFTP server (UDP port 69) a firewall. Appka je TFTP *klient* –
keď si zariadenie súbor sťahuje samo z počítača, treba TFTP server.

## Sériová konzola switcha či routera

**Nástroje → Sériová konzola…** otvorí konzolu switcha, routera a podobného zariadenia cez USB
konzolový kábel bez hľadania názvu portu a rýchlosti linky:

- Kábel appka nájde sama a pomenuje ho podľa čipu (FTDI, Prolific, CH340, CP210x, Cisco USB
  Console …). Porty Bluetooth vynechá. Kábel zapojený pri otvorenom okne sa ukáže sám.
- **Rýchlosť: Zistiť automaticky** pošle Enter na 9600, 115200, 38400, 19200 a 57600 b/s a zvolí
  rýchlosť, pri ktorej zariadenie odpovie čitateľným textom (`Switch>`, `login:` …). Väčšina switchov
  má 9600, MikroTik a mnohé routery 115200. Rýchlosť sa dá zvoliť aj ručne.
- **Otvoriť konzolu** ju otvorí v termináli (Nastavenia → AI → Základ → Terminál): na Macu cez `screen`, na
  Linuxe cez `tio`, `picocom`, `screen` alebo `minicom` – ktorý je nainštalovaný; ak žiadny, appka
  ponúkne inštaláciu `tio`. Na Windowse otvorí PuTTY a ponúkne jeho inštaláciu cez winget.
- **Uložiť záznam relácie do priečinka panela** si nechá všetko, čo konzola ukázala (napr. výpis
  `show running-config`).

Ako konzolu ukončiť a poslať Break (obnova hesla) appka ukáže v okne aj v termináli: v `screen`
Ctrl-A, potom K, Break Ctrl-A, potom B. Keď na Linuxe nemáte k portu prístup, appka povie, do
ktorej skupiny sa pridať (zvyčajne `dialout`).

## Prezentovať na TV alebo projektore bez kábla

Funguje s televízormi a projektormi, ktoré rozumejú DLNA/UPnP, a s Chromecastom (aj televízory a soundbary s vstavaným Chromecastom). Typicky: fotky z dovolenky na televízore v obývačke, nahrávka prednášky, prezentácia v zasadačke.

1. Pripojte počítač do **tej istej siete** ako TV alebo projektor (rovnaká Wi-Fi alebo rovnaká káblová sieť).
2. Vyberte súbory (alebo priečinok; funguje aj PDF a prezentácia). PPTX/ODP vyžadujú LibreOffice; na Macu súbor z Keynote najprv uložte ako PDF.
3. **Panel → Poslať do TV alebo projektora…** (macOS) alebo **Nástroje → Poslať do TV alebo projektora…** / pravé tlačidlo (Linux, Windows). V `rscc ui` stlačte F9 → *Poslať do TV…*, v termináli `rscc cast SÚBOR...`.
4. Vyberte zariadenie zo zoznamu (nájde sa za pár sekúnd samo) a stlačte **Poslať**.
5. Prehrávanie ovládate v okne: pozastaviť/prehrať, ±10 s, ±1 min, skok na čas, predchádzajúca/ďalšia položka, hlasitosť, stlmenie, Stop. Klávesy: medzerník, ←/→, ↓/↑, +/-, m, n/p, Esc.
6. Keď skončíte, stlačte **Stop**. Dovtedy počítač súbory podáva a ostáva zobudený; po Stop už nič nepočúva.

Systém sa môže opýtať na povolenie prichádzajúcich spojení (Mac: pre Python; Windows: pre aplikáciu). Povoľte ho, inak si TV súbor nevie vziať. Na Macu si posielanie vyžaduje Python 3 (`brew install python` alebo `xcode-select --install`).

### Čo robí „Previesť pre TV“ pri Chromecaste

Chromecast prehrá oveľa menej než DLNA televízor, preto aplikácia prevedie to, čo neprehrá. Prevedený obraz je vždy **H.264 High, 8-bit, najviac 1920×1080** (menšie videá sa nezväčšujú, 4K videá sa zmenšia; nad 60 snímok za sekundu sa frekvencia obmedzí, pri 4K zdroji na 30) so zvukom **AAC stereo**; vyžaduje ffmpeg. 4K HDR video (HDR10, Dolby Vision, HLG) sa zmení na bežný SDR obraz (BT.709). Modely Chromecastu, o ktorých vieme, že zvládnu 4K (Ultra, Google TV), môžu dostať súbor H.264/HEVC v MP4 bez zmeny, ale prevedené súbory sú vždy bezpečné 1080p a neznámy model sa berie ako obyčajný Chromecast. Aplikácia najprv zmeria rýchlosť; ak by prevod bol pomalší než prehrávanie, zvolí rýchlejšie nastavenie (na Macu aj hardvérový kodér) a povie to v stavovom riadku. Ak ffmpegu chýba filter `zscale`, môžu byť farby HDR videí o niečo menej presné (stavový riadok to povie). Posiela sa prvá zvuková stopa; titulky sa do obrazu nevypaľujú.

Ak zariadenie súbor odmietne, okno ukáže „Zariadenie súbor odmietlo“, čo sa skúšalo a čo robiť. Textový log každého posielania (zariadenie, názov súboru, rozhodnutie s argumentmi ffmpegu, zmeny stavu, chyby; nikdy adresy s tokenom) sa ukladá, jeden súbor na posielanie, ostáva posledných 20:

- Mac: `~/Library/Logs/RsyncCommander/cast/`
- Linux: `~/.local/state/rsynccommander/logs/cast/`
- Windows: `%LOCALAPPDATA%\Rsync Commander\Logs\cast\`

### Projektor bez siete

- **(a) Vlastná Wi-Fi alebo hotspot Wi-Fi Direct projektora:** pripojte k nemu počítač. Počítač môže stratiť internet, ak nie je zároveň na kábli.
- **(b) Hotspot z telefónu:** zapnite ho a pripojte k nemu počítač aj projektor.
- **(c) Sieťový kábel priamo z počítača do projektora:** obaja si sami zvolia adresy 169.254.x.x a DLNA funguje.

### Projektor vie len Miracast

Použite **Zrkadliť obrazovku…** (Windows: Win+K; Mac: AirPlay v Ovládacom centre; Linux: GNOME Network Displays). Súbor sa potom otvorí na celú obrazovku vo svojej predvolenej aplikácii.

### TV sa nezačne prehrávať

- Počítač a TV musia byť v **tej istej sieti** (nie hosťovská Wi-Fi, nie osobitný router za iným).
- **Firewall** môže prichádzajúce spojenia blokovať: povoľte ich, keď sa systém opýta, alebo v jeho nastaveniach.
- **VPN** na počítači často schová lokálnu sieť: na ten čas ju vypnite.
- Zaškrtnite **Previesť pre TV**: ffmpeg súbor prevedie do tvaru, ktorý prehrá každé zariadenie (vyžaduje nainštalovaný ffmpeg).

## Fronta prenosov

Keď nič nebeží, prenos sa spustí hneď. Keď už iný prenos beží (F5, F6, pustenie myšou, vloženie,
uložená úloha), appka sa opýta: **Do fronty** alebo **Spustiť hneď** popri ňom.

- **Do fronty:** prenos počká, kým skončí všetko, čo bežalo, keď ste ho zadali, a prenosy pred ním
  vo fronte. Prenosy vo fronte idú po jednom – napríklad niekoľko veľkých kópií na ten istý server,
  ktoré by sa inak delili o linku.
- **Spustiť hneď:** beží súbežne s ostatnými.
- Prenos, ktorý by zapisoval na to isté miesto ako bežiaci, popri ňom nebeží ani po voľbe **Spustiť hneď**: počká
  vo fronte, aby si nemohli navzájom prepísať súbory. Rôzne položky do jedného priečinka bežia súbežne ďalej.
- Zaškrtnutím **Nabudúce sa nepýtať** si appka odpoveď zapamätá. Zmeníte ju v **Nastaveniach →
  Súbory a prenosy → Prenosy → Keď už beží iný prenos** (Opýtať sa / Zaradiť do fronty / Spustiť hneď popri ňom).
- V okne Prenosy cez *Ďalšie možnosti* (⋯) čakajúci prenos **spustíte hneď** alebo ho
  **posuniete vo fronte dopredu / dozadu**. Čakajúce prenosy sú jemne jantárové.
- **Vynechať z prenosu:** pri prenose viacerých súborov naraz (napr. 8 dielov seriálu) cez ⋯ vyradíte
  jeden z nich – čakajúci prenos ho len odoberie, bežiaci sa preruší a hneď naviaže bez neho (už
  prenesené súbory rsync preskočí, rozrobený dokončí). Hotové súbory majú v zozname ✓.
- Synchronizácia po porovnaní priečinkov (doprava aj doľava) sa pýta len raz, obe časti idú rovnako.
  Naplánované prenosy sa nepýtajú nikdy (pri počítači nemusí nikto byť): idú do fronty, len ak je
  v Nastaveniach zvolené *Zaradiť do fronty*, inak hneď.

Keď beží viac prenosov naraz, riadok pod panelmi ukazuje stále ten istý prenos a počet bežiacich;
ktorý prenos ukazuje (aj jeho výpis rsyncu), vyberiete v zozname vedľa trojuholníka s výpisom.

## Namiesto Findera (macOS)

**Nastavenia → Všeobecné → „Ukázať vo Finderi“ otvárať v Rsync Commanderi**: keď v inej aplikácii zvolíte
*Ukázať vo Finderi* (napríklad pri stiahnutom súbore v prehliadači), otvorí sa jeho priečinok
v paneli Rsync Commandera a súbor v ňom bude označený. Priečinok pustený na ikonu appky
v Docku sa otvorí rovno v paneli. Vo Finderi samotnom sa priečinky otvárajú ďalej vo Finderi
a `open priečinok` v Termináli ich tiež pošle Finderu – macOS pre priečinky inú appku nastaviť
nedovolí; v Termináli použite `open -a "Rsync Commander" priečinok`. Vypnutím sa vráti Finder.

## Svetlý a tmavý vzhľad

**Nastavenia → Vzhľad**: *Podľa systému*, *Svetlý* alebo *Tmavý*.

## Témy: Norton / Volkov Commander a vlastné farby

**Nastavenia → Vzhľad → Téma okna** prefarbí okno s panelmi:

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

Menu appky → **Nastavenia…** (`⌘,`) → Všeobecné → **Zobrazovať ikonu v menu lište**.

- **Zapnuté** (predvolené): kým je okno otvorené, appka je v Docku. Po zatvorení okna sa
  stiahne do menu lišty, kde vidno aj priebeh prenosov.
- **Vypnuté**: appka je stále v Docku ako bežná aplikácia, aj po zatvorení okna. Okno znova
  otvoríte kliknutím na ikonu v Docku. Priebeh ukazuje odznak na ikone a okno **Prenosy**,
  ktoré sa pri spustení prenosu otvorí samo.

V oboch prípadoch prenosy po zatvorení okna bežia ďalej.

Pri prvom spustení sa appka raz opýta, či má po zatvorení okna bežať ďalej na pozadí. Ikona
v menu lište býva na Macoch s výrezom v displeji schovaná za ním, takže okno by sa nedalo znova
otvoriť (v Docku to ide vždy). Na Windowse býva ikona v oznamovacej oblasti pod šípkou ^ a na GNOME
chýba. Odpoveď zmeníte v Nastaveniach. Na Macu je tam aj voľba **Zatvorením okna appku ukončiť
(nebeží na pozadí)** (Všeobecné): po zatvorení okna sa appka ukončí a prenosy sa zastavia.

## Zmeniť jazyk

Menu appky → **Nastavenia…** → *Jazyk / Language*, alebo ikona v menu lište →
**Jazyk / Language** → *Podľa systému*, *Slovenčina*, *English*, *Français*, *Español*, *Čeština*
alebo *Polski*. Okná sa hneď prestavia. Položky v kontextovom menu Findera sa riadia jazykom systému.
Na Linuxe a Windowse je výber v **Nastavenia → Všeobecné**; inštalátor pre Windows sa pýta v tých istých
jazykoch. Francúzštinu, španielčinu, češtinu a poľštinu preložila AI – ak nájdete neobratný text,
dajte vedieť cez Issues. Návod je po slovensky a po anglicky.

## Skontrolovať aktualizácie

Raz denne pri štarte sa appka spýta GitHubu, či nevyšlo novšie vydanie. Ak áno, malé okno
ponúkne **Otvoriť stránku vydania**, **Neskôr** alebo **Preskočiť túto verziu**; appka sama
nikdy nič nesťahuje ani neinštaluje. Hneď to skontrolujete cez **Skontrolovať
aktualizácie…** v menu appky alebo v menu ikony v lište. Dennú kontrolu vypnete v
**Nastavenia → Všeobecné → Raz denne skontrolovať, či vyšla nová verzia**.

Okrem čísla vydania táto denná kontrola stiahne z toho istého vydania na GitHube aj malý podpísaný manifest aktualizácie (`rsync-commander-update.json` a jeho `.sig`, pár kilobajtov). Je to zoznam, nie program: appka overí jeho podpis a berie z neho najnižšie bezpečné verzie pomocných nástrojov (pozri [Pomocné nástroje](#pomocné-nástroje)). Nič iné sa nesťahuje.

Na Windowse a na Linuxe nainštalovanom z apt repozitára je v okne aj **Aktualizovať teraz**.
Windows stiahne podpísaný inštalátor a overí ho; Linux nainštaluje novú verziu cez apt (systém
si vypýta heslo správcu, aktualizuje sa len Rsync Commander). Potom sa appka znova spustí.

## Tipy na začiatok a Čo je nové

Pri úplne prvom spustení appka ukáže krátku prehliadku (8 kariet: medzerník, pravé tlačidlo myši, F-klávesy, menu Nástroje a AI, Prenosy, servery, obľúbené). **Preskočiť** alebo zatvorenie okna ju kedykoľvek ukončí. Po aktualizácii na novú verziu (3.5 → 3.6, nie pri záplatách) sa raz ukáže **Čo je nové**. Obe sa dajú otvoriť znova v menu Pomocník: **Tipy na začiatok…** a **Čo je nové…**. Pri otvorení appky so súbormi sa neukážu. Texty vo všetkých šiestich jazykoch sú v jednom spoločnom súbore `linux/tips.json`; novú poznámku k vydaniu pridáte ako položku v `whatsNew` pod číslom verzie s `title` a `text` v sk, en, fr, es, cs a pl (kontroluje to `linux/tips_selftest.py`).

## Terminál a skripty (rscc)

**`rscc`** je Rsync Commander v termináli: to isté jadro ako okno appky, takže kopírovanie, presun,
zrkadlenie aj overenie kontrolnými súčtami fungujú rovnako a obľúbené položky, porty, kľúče a heslá k
serverom sa berú z appky. Hodí sa na server bez pracovnej plochy, do skriptu alebo do plánovanej zálohy.
Funguje aj dlhší názov `rsync-commander-cli`.

**Inštalácia**
- **Linux:** balík `rsync-commander-cli` (bez Qt, určený pre servery), alebo z tar.gz
  `./install.sh --cli` na počítači bez pracovnej plochy. Ak je nainštalovaná appka, `rscc` tam už je.
- **macOS:** v appke **Pomocník → Terminálová verzia…** pripojí `rscc` do vášho PATH. Potrebuje Python 3,
  ktorý macOS nemá: `brew install python`, alebo `xcode-select --install` (Command Line Tools).
- **Windows:** inštalátor pridá `rscc` do PATH (po inštalácii otvorte nové okno terminálu – okná otvorené predtým
  ho nevidia); funguje v PowerShelli aj vo Windows Terminal.

**Dva panely ako v mc:** `rscc ui` (alebo `rscc ui ~/Dokumenty +zaloha`). Tab prepne panel, Insert alebo Shift+↑/↓ označuje, F5 kopíruje a F6
presúva do druhého panela (s overením kontrolnými súčtami), F7 nový priečinok, F8 zmazať (ponúkne aj Prepísať a zmazať…), F9 ponuka (zrkadlenie,
overenie, porovnanie, téma), F10 koniec, F1 všetky klávesy. Písaním skočíte na meno, Ctrl+F3–F6 triedi, Ctrl+F filtruje,
Ctrl+Medzera ukáže veľkosť priečinkov, Alt+Enter informácie o položke; F5/F6 ponúkne nanečisto, limit rýchlosti a vynechanie súborov
a keď už prenos beží, opýta sa, či nový zaradiť do fronty, alebo spustiť hneď (Ctrl+T zoznam prenosov: N spustiť hneď,
− / + posunúť vo fronte); F9 ponúka aj TFTP (odoslať označený súbor do switcha či routera alebo stiahnuť súbor do
priečinka panela) a sériovú konzolu (panely sa odsunú a v tom istom termináli beží tio, picocom, minicom alebo
screen; na Windowse PuTTY); Alt+F7 (alebo F9 → Hľadať súbory) hľadá podľa masiek mena a voliteľne textu vnútri, aj na
serveri, a výsledky ukáže v paneli ako zoznam – F3, F5, F6, F8 a Shift+F6 s nimi fungujú ako v priečinku, Backspace
sa vráti; v Hľadať duplikáty dá P všetky kópie do panela; Esc a číslica nahradia F-klávesy (Esc 5 = F5).
Samotné `rscc` vypíše prehľad príkazov (prvýkrát sa raz opýta, či má radšej otvárať panely); po `rscc ui --default` (alebo F9 → Spúšťať panely samotným rscc) otvorí
rovno panely – len v termináli, skripty a cron sa to netýka. Späť: `rscc ui --no-default`.

**Bežné príkazy** (`rscc --help`, `rscc copy --help`, `man rscc`):

```sh
rscc copy ~/Foto +zaloha                     # kopírovať a overiť kontrolnými súčtami
rscc copy --dry-run ~/Dokumenty me@nas:/srv  # len ukázať, čo by sa stalo
rscc move ~/Stiahnuté/faktúry +zaloha        # zdroj sa zmaže po overení
rscc mirror --dry-run ~/Dokumenty +zaloha    # potom bez --dry-run (najprv sa opýta)
rscc verify ~/Foto +zaloha                   # len porovnať kontrolné súčty
rscc compare ~/Dokumenty /Volumes/Zaloha/Dokumenty
rscc ls -a me@nas:/srv
rscc sum správa.pdf                          # SHA-256; --check SHA256SUMS overí
rscc rm ~/Stiahnuté/faktúra.pdf              # do Koša; --permanent natrvalo, --overwrite prepísať a zmazať
rscc copy srvA:/data srvB:/zaloha            # zo servera na iný server (priamo, alebo --via-host)
```

- Zo servera na iný server: `rscc copy srvA:/x srvB:/y` (aj move, mirror, verify). rscc najprv zistí, či sa A
  prihlási na B; ak nie, v termináli ponúkne nastavenie prístupu alebo prenos cez tento počítač, v skripte skončí
  s kódom 4 a radou. `--via-host` prenesie cez tento počítač hneď. Prístup spravuje
  `rscc pair check|setup|forget srvA srvB` (setup a forget sa pýtajú, `--yes` bez otázky).
  Pozri [Preniesť zo servera na iný server](#preniesť-zo-servera-na-iný-server).
- `rscc rm CESTA… [--permanent | --overwrite] [-y]` maže miestne položky. Predvolene ich presunie do Koša
  (macOS cez jadro appky, Linux cez `gio trash`, Windows do Koša); `--permanent` zmaže natrvalo;
  `--overwrite` prepíše a zmaže (ukáže radu k danému disku a opýta sa na súčet, pri `-y` sa nepýta).
  Bez terminálu odmietne bežať, kým nepridáte `--yes` (kód 3). Odmietne cesty na serveri aj koreň disku.
  Ctrl+C prepisovanie zruší (kód 130). Pozri [Prepísať a zmazať](#prepísať-a-zmazať).
- `rscc wipe-device [ZARIADENIE] [--fs exfat|fat32] [--name MENO] [--method format|overwrite] [-y]` vymaže celý USB kľúč,
  kartu alebo externý USB disk (v appke menu **Nástroje → Vymazať USB kľúč, kartu alebo externý disk…**). `--method format` je rýchle: vytvorí sa len nový prázdny súborový systém a pôvodné dáta
  sa obnovovacími nástrojmi dajú získať späť. `--method overwrite` (predvolené, pomalé) najprv všetko prepíše nulami,
  čím obnovu čo najviac sťaží; pri flash pamäti sa úplné zmazanie zaručiť nedá. V appke je to isté v dialógu
  (**Spôsob**, predvolene prepísanie). V oboch prípadoch vznikne jeden oddiel. Bez argumentu vypíše zariadenia, ktoré sa dajú vymazať:
  USB kľúče, pamäťové karty (SD) a externé USB disky (aj pevné disky a SSD), nikdy interný disk, systémový disk ani
  oddiel. Na Linuxe, macOS aj vo Windowse sa zariadenie ponúkne len do 2 TiB (tabuľka oddielov MBR nezvládne viac). Pred zápisom znova overí
  sériové číslo, veľkosť, model a oddiely. Pýta sa na súčet a pred ním vypíše celý riadok o zariadení (cesta,
  sériové číslo, veľkosť, model, oddiely); bez terminálu odmietne bežať bez `--yes` (kód 3). S `--yes` treba
  povedať aj ČO sa maže: `--serial SÉRIOVÉ_ČÍSLO`, alebo `--expect-size BAJTY` spolu s `--expect-model MODEL`
  (hodnoty vypíše `rscc wipe-device`), inak odmietne (kód 3). Živé médium, disky so systémom, domovským priečinkom, odkladacím priestorom alebo touto appkou
  a loop zariadenia sa nikdy neponúkajú. Ctrl+C zruší (kód 130); po začatí zápisu ostane zariadenie nepoužiteľné, kým
  ho znova nenaformátujete, pred ním sa nič nezmaže.
  Linux: treba UDisks2; Windows: potvrdenie správcu (UAC), zrušiť sa dá aj po ňom (bežiace vymazanie sa zastaví, zariadenie je potom čiastočne vymazané); macOS: v okne appky.
- `rscc label-device [ZVÄZOK MENO]` (alebo `ZVÄZOK --name MENO`) premenuje zväzok USB kľúča, pamäťovej karty alebo externého USB disku (v appke menu **Nástroje → Premenovať USB kľúč, kartu alebo externý disk…**). Mení sa len meno: žiadne formátovanie, žiadne zmeny oddielov, súbory ostanú nedotknuté. Bez argumentu vypíše zväzky, ktoré sa dajú premenovať (rovnaké zariadenia ako pri vymazaní: USB, SD, externé disky; nikdy interné ani systémové); zväzky len na čítanie, zamknuté, so súborovým systémom, ktorý sa tu premenovať nedá (napríklad NTFS na macOS), alebo nepripojené na macOS vypíše s dôvodom. `ZVÄZOK` je id (`sdb1`, `E:`, `disk4s1`), cesta (`/dev/sdb1`), písmeno jednotky alebo meno zväzku, ak je jednoznačné. Pravidlá mena: FAT ho zmení na veľké písmená a dovolí najviac 11 znakov bez diakritiky; exFAT 11 znakov (na macOS 11 bajtov); NTFS 32; ext2/3/4 16 bajtov; btrfs 255 bajtov; XFS 12 bajtov bez medzier; APFS a macOS Extended do 255 bajtov bez `/`, `:` a bodky na začiatku; meno nikdy nezačína znakom `-`. Pred premenovaním znova overí, že zariadenie a zväzok sú tie isté ako v zozname. Linux: cez UDisks2 (bez sudo); zväzky FAT, exFAT, NTFS a XFS sa pripojené premenovať nedajú, preto sa zväzok na chvíľu odpojí a znova pripojí (prípojný bod sa zmení podľa nového mena, napr. `/media/vy/STARE` na `/media/vy/NOVE`, a panely v ňom ho nasledujú); ak zväzok niečo používa, premenovanie sa odmietne a nič sa nezmení; ext2/3/4 a btrfs sa premenúvajú pripojené. Ak chýba nástroj, vypíše balík (`dosfstools`, `exfatprogs`, `ntfs-3g`). Windows: písmeno jednotky ostáva; ak Windows žiada práva správcu, spustite program ako správca. Ak macOS pre zväzok žiada práva správcu, premenujte ho v Diskovej utilite.
- `rscc pdf info|split|pages|rotate|compress|lock|unlock SÚBOR...` robí [nástroje PDF](#nastroje-pdf) z terminálu (aj F9 → *PDF…* v `rscc ui`). Výsledok je vždy nový súbor vedľa originálu, jedna cesta na riadok; viac súborov sa spracuje postupne a kód je 1, ak niektorý zlyhal. `info` ukáže strany, či je súbor zamknutý a veľkosť; `split` vytvorí priečinok `názov – strany` (nad 200 strán alebo pri tesnom mieste na disku sa pýta, v skripte pridajte `--yes`); `pages --pages 1-3,7`; `rotate --angle 90|180|270 [--pages 2,4-6]`; `compress [--quality small|medium|print]` (treba Ghostscript; keď by výsledok nebol menší, nevznikne nič a kód je 1); `lock` a `unlock`. **Heslo sa ako argument nikdy neprijme** (`--password`, `-p` sa odmietnu s kódom 3, lebo by ho v `ps` videl každý používateľ): `lock` sa pýta dvakrát na výzvu bez ozveny, `unlock` raz, alebo ho dajte na prvý riadok štandardného vstupu s `--password-stdin` (`rscc pdf lock --password-stdin sprava.pdf < heslo.txt`). `--json` vypíše jeden objekt JSON s výsledkom každého súboru.
- `rscc mkv info|keep|subs SÚBOR...` upravuje zvukové stopy a titulky súborov MKV, MKA, MKS a WebM (treba MKVToolNix; aj F9 → *Zvukové stopy a titulky…* v `rscc ui`). `info` vypíše stopy (číslo, typ, jazyk, kodek, názov, predvolená, vynútená; `--json` celý zoznam). `keep --audio sk,en --subs cs,en` vytvorí **nový** súbor `video (upravené).mkv` vedľa videa len so zvukom a titulkami v týchto jazykoch (funguje aj `all` a `none`; video ostáva vždy; berú sa 2- aj 3-písmenové kódy); `keep --tracks 0,1,4` vyberie presné čísla stôp a `--default 1,4` predvolené stopy. Jazyk, ktorý v súbore nie je, je chyba, takže sa nikdy ticho nezahodia všetky stopy. `subs [--lang cs,en | --tracks 3,4]` uloží titulky vedľa videa (`video.cs.srt`). Originál sa nikdy neprepíše, Ctrl+C zastaví mkvmerge a nedokončený súbor zmaže.
- Cesty: miestna, `server:/cesta` alebo `user@server:/cesta` a **`+meno`** pre obľúbenú položku z appky
  (`rscc fav` ich vypíše; funguje aj `+meno/podpriečinok`). Pridať a odobrať:
  `rscc fav add server:/srv/zalohy --name zalohy`, `rscc fav remove zalohy`, v paneloch F9 → Pridať do obľúbených
  a Delete v zozname F2. Je to ten istý zoznam ako v okne appky; na serveri bez okna sa uloží tam, kde ho okno
  nájde, keď ho niekto doinštaluje. Heslá sa do obľúbených nikdy neukladajú.
- Kopíruje sa **do** cieľa: `rscc copy ~/Foto +zaloha` vytvorí `zaloha/Foto`. Lomka na konci zdroja
  (`Foto/`) alebo `--contents` prenesie len obsah priečinka.
- Užitočné voľby: `-n` nanečisto, `--bw 10` limit rýchlosti v MB/s, `--exclude '*.tmp'`, `-u` prepísať len
  staršie súbory, `--skip-existing`, `-c` porovnať podľa obsahu, `-q` len chyby, `--json` priebeh pre skripty.
- **Zrkadlenie** maže navyše súbory v cieli, preto sa pýta. V skripte potrebuje `--yes`, inak odmietne bežať.
- Heslo k serveru sa berie z peňaženky systému (Linux: `secret-tool`, Windows: Správca poverení, macOS:
  Kľúčenka); ak tam nie je, rscc sa opýta v termináli. **Peňaženka sa použije len pri počítači s plochou:**
  cez ssh a na serveri bez plochy sa heslo nečíta ani neukladá – opýta sa zakaždým a hneď sa zabudne.
  Správca môže uložené heslá zakázať pre celý počítač riadkom `saved-passwords = off` v
  `/etc/rsync-commander/policy.conf` (Windows: `C:\ProgramData\Rsync Commander\policy.conf`), jeden
  používateľ premennou `RSCC_SAVED_PASSWORDS=off` alebo vypnutím v Nastaveniach okna (Bezpečnosť). Na serveri bez okna:
  `sudo rscc policy saved-passwords off` (zistiť stav: `rscc policy`). Platí to pre rscc aj pre okno appky. Na servery a do cronu
  patrí súbor s kľúčom (ssh kľúč), nie heslo.

**Návratové kódy** – podľa nich sa skript rozhoduje: `0` hotovo, `1` chyba, `2` overenie alebo porovnanie
našlo rozdiely, `3` zlé použitie, `4` server nedostupný alebo prihlásenie zlyhalo, `130` prerušené.

**Plánovanie**

*Linux – cron* (`crontab -e`), každú noc o 2:30 (cron má krátky `PATH`: pri inštalácii z tar.gz píšte
`~/.local/bin/rscc` namiesto `rscc`):

```
30 2 * * * rscc mirror --yes -q ~/Dokumenty /mnt/zaloha >>~/rscc.log 2>&1
```

*macOS – launchd.* Uložte ako `~/Library/LaunchAgents/local.backup.plist` (upravte cesty – launchd
nerozvinie `~`; `PATH` je tam preto, aby `rscc` našiel Python 3 z Homebrew) a potom `launchctl load ~/Library/LaunchAgents/local.backup.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>local.backup</string>
  <key>ProgramArguments</key><array>
    <string>/Users/me/.local/bin/rscc</string><string>mirror</string><string>--yes</string><string>-q</string>
    <string>/Users/me/Documents</string><string>/Volumes/Backup</string>
  </array>
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
  </dict>
  <key>StartCalendarInterval</key><dict>
    <key>Hour</key><integer>2</integer><key>Minute</key><integer>30</integer>
  </dict>
</dict></plist>
```

*Windows – Plánovač úloh*, každý deň o 2:30 (v PowerShelli alebo v príkazovom riadku):

```
schtasks /create /tn "Záloha dokumentov" /sc daily /st 02:30 /tr "rscc mirror --yes -q C:\Users\me\Documents D:\Backup"
```

**E-mail, keď záloha zlyhá** (Linux a macOS, s fungujúcim príkazom `mail`):

```sh
#!/bin/sh
rscc copy -q ~/faktúry zaloha.example.com:/srv/faktury
status=$?
if [ "$status" -ne 0 ]; then
    echo "Záloha faktúr zlyhala (kód $status)" | mail -s "Záloha zlyhala" me@example.com
fi
```

Skript spúšťajte z cronu alebo z launchd namiesto riadku s `rscc`. Kód `2` znamená, že kontrolné súčty
našli rozdiel, kód `4`, že sa nepodarilo spojiť so serverom.

**Bezpečnosť.** Názvy súborov, cesty a hlásenia zo servera alebo z jadra sa vypisujú s riadiacimi znakmi
nahradenými zápisom `\xNN`, takže zlomyseľne pomenovaný súbor nemôže ovládať váš terminál.

## Cloudové úložiská (rclone)

Rsync Commander vie pracovať s cloudovými úložiskami cez [rclone](https://rclone.org) (licencia MIT). rclone je **voliteľný vonkajší nástroj**: appka ho nepribaľuje, nainštalujete si ho sami (macOS: `brew install rclone`; Windows: `winget install Rclone.Rclone`; Linux: správca balíkov alebo rclone.org), verzia 1.65 alebo novšia. Služby: S3 (akákoľvek služba kompatibilná s S3), OneDrive, Dropbox, Google Drive a Proton Drive (**experimentálne**: rclone má tento modul v beta verzii).

Appka má **vlastnú konfiguráciu rclone**, oddelenú od vášho `rclone.conf`. Je zašifrovaná rclone; náhodné heslo k nej je v kľúčenke systému (Kľúčenka, Secret Service, Správca poverení) a rclone ho dostane len v prostredí potomka, nikdy v argumentoch ani v logu. Prihlasujete sa vždy vy sami, v prehliadači: appka heslo nevidí. Aplikácie s AI pripojené cez `rscc mcp` do cloudu nemajú prístup.

### V okne (Linux, Windows a macOS)

Úložiská sú na karte **Cloud** okna **Pripojiť sa k serveru**: sieťové tlačidlo panela (alebo `⌘K` / `Ctrl+K`) a karta **Cloud**. Otvorí sa aj priamo cez **Panel → Cloudové úložisko…** (Mac), **Súbor → Cloudové úložisko…** (Linux, Windows) alebo **Cloudové úložisko…** v ponuke priečinkového tlačidla panela. rclone sa spúšťa až po zobrazení karty Cloud. Úložisko sa otvorí v paneli, z ktorého sa okno otvorilo. Ponuka priečinkového tlačidla ukazuje aj vaše nastavené úložiská (napríklad *onedrive (OneDrive, rclone)*) vedľa cloudových priečinkov systému; klik ho otvorí v tom paneli. Ponuka ukazuje posledný známy zoznam a nič nespúšťa, preto sa úložiská nastavené staršou verziou objavia až po prvom otvorení karty Cloud. V appke pre Mac má panel v cloude aj vlastnú ponuku pravého tlačidla (Otvoriť, Kopírovať do druhého panela (F5), Nový priečinok, Premenovať, Zmazať, Obnoviť), polia s tajomstvom sú zakryté a po odoslaní sa vyprázdnia a ukončenie appky počas prenosu do cloudu sa najprv opýta a potom rclone čisto zastaví. Ak rclone chýba, karta Cloud to povie a okno **Pomocné nástroje** ukazuje rclone s verziou a tlačidlom **Aktualizovať**.

Karta **Cloud** ukáže nastavené úložiská (názov a služba). **Pridať…** sa opýta na službu (S3, OneDrive, Dropbox, Google Drive, Proton Drive – posledná je označená ako *experimentálne*), na **názov** úložiska a na údaje služby:

- **S3:** poskytovateľ, adresa servera (endpoint), región, prístupový a tajný kľúč (tajný kľúč je zakrytý a pole sa po odoslaní vyprázdni).
- **OneDrive, Dropbox:** netreba nič (voliteľne vlastný client_id a client_secret). Appka ukáže *Prihláste sa v prehliadači…* a odkaz na prihlásenie otvorí vo vašom prehliadači; **Zastaviť** ho zruší a nič polovičné nezostane. Otvorí sa vždy len odkaz na tento počítač (`127.0.0.1` / `localhost`). Ak sa rclone opýta ešte niečo (napríklad ktorý disk OneDrivu), objaví sa okno s výberom.
- **Google Drive:** cez rclone nemusí fungovať (pozri [nižšie](#google-drive-tri-cesty)); na macOS a Windows odporúčame appku od Googlu.
- **Proton Drive (experimentálne):** používateľ, heslo a prípadne kód dvojfázového overenia. rclone má tento modul v beta verzii; jediné kópie dôležitých súborov tam nedržte.

Názov si volíte sami (písmená, číslice, `_` a `-`, 2 až 32 znakov); okno navrhne `onedrive`, `s3-2` a pod. a vetou povie, keď názov nie je platný alebo už existuje. **Odstrániť…** sa opýta na potvrdenie; súbory v cloude ostanú, odstráni sa len prístup appky. **Otvoriť v paneli** (alebo dvojklik) ukáže úložisko v paneli. Keď sa prihlásenie v prehliadači skončí alebo zlyhá, alebo sa rclone na niečo opýta, appka sa vráti dopredu; po úspechu je nové úložisko vybrané a `Enter` ho otvorí. Ak systém appke nedovolí vziať popredie, o pozornosť požiada jej ikona v Docku alebo na paneli úloh.

Ak rclone chýba, je príliš starý alebo nie je dôveryhodný, karta Cloud to vysvetlí, ukáže ako ho nainštalovať a má tlačidlo do **Pomocných nástrojov**, kde je rclone s verziou a tlačidlom **Aktualizovať**.

**Ktorému rclone appka verí.** Appka spustí len taký rclone, ktorý nemohol nikto iný podhodiť. Na macOS a Linuxe musí súbor, každý priečinok nad ním (až po `/`) a každý odkaz na ceste patriť vám alebo rootovi a nikto iný nesmie môcť zapisovať do súboru ani do jeho priečinka (spoločný priečinok ako `/tmp` sa prijme len ako vyššia úroveň, nikdy ako priečinok, v ktorom rclone leží). Vo Windowse appka práva k súborom nevie prečítať, preto prijíma len miesta chránené predvolene: `%ProgramFiles%`, `%ProgramFiles(x86)%` a váš vlastný profil (`%LOCALAPPDATA%`, `%USERPROFILE%`, kam rclone dáva winget a Scoop). rclone v priečinku ako `C:\tools` sa neprijme; presuňte ho na jedno z týchto miest.

**Obmedzenia.** Keď appku niekto tvrdo zabije (nezavrie), na Linuxe sa procesy rclone, ktoré spustila, skončia s ňou; na macOS sa bežiace kopírovanie skončí samo asi o sekundu neskôr, keď rclone zapíše ďalší riadok o priebehu do zatvorenej rúry (overené); vo Windowse môže dobehnúť do konca. Vo Windowse musí rclone spustiť sama appka: „shim“ zo Scoopu (spúšťač, ktorý štartuje skutočný rclone) sa odmietne, rclone nainštalujte cez `winget install Rclone.Rclone`. Ak v tej istej chvíli nastavuje úložisko iný proces, appka to povie a skúsite to o chvíľu znova. Nečinné ovládacie rozhranie (rcd) ostane na macOS a vo Windowse do odhlásenia alebo reštartu – dostať sa k nemu dá len cez súkromný socket (Windows: lokálny port, overený podľa vlastníka procesu) a náhodné jednorazové prihlásenie. Názvy v cloude s `\` sa nezobrazujú (označovali by iný objekt) a miestny súbor s `\` v názve sa nenahrá: premenujte ho. Vo Windowse sa pri sťahovaní odmietnu názvy z cloudu, ktoré Windows uložiť nevie (`:`, `<>"|?*`, `CON`, `NUL`, `COM1`…, bodka alebo medzera na konci).

### Práca v paneloch

Úložisko je v paneli ako `cloud://názov/priečinok`; tú adresu môžete napísať aj do poľa s cestou. Výpis beží na pozadí a prejdením inam sa zahodí; ak sa úložisko nedá otvoriť, panel sa vráti tam, kde bol, a povie prečo. Pohyb, obnovenie, **Nový priečinok**, **Premenovať** a **Zmazať** fungujú ako na serveri (mazanie sa pýta na potvrdenie, je natrvalo a priečinok sa zmaže so všetkým, čo je v ňom). Voľné miesto sa ukáže tam, kde ho služba hlási.

**F5** (alebo ťahanie) medzi cloudovým a miestnym panelom kopíruje oboma smermi. V okne **Prenosy** je to riadok s bajtmi, percentami a rýchlosťou a tlačidlom **Stop**; skončí vetou o overení: *overené kontrolným súčtom* alebo *overená len veľkosť*. „Overené“ sa povie len vtedy, keď sa kontrolné súčty naozaj porovnali a porovnal sa každý skopírovaný súbor: pri službách typu S3 (S3, B2, Azure Blob, Swift, WebDAV) je kontrolný súčet len metadátum zapísané nahrávajúcim programom, preto sa dáta **stiahnu späť a porovnajú** (do 1 GiB na položku; nad to sa porovná len veľkosť a povie sa to). Prázdny priečinok povie, že nebolo čo overovať. Nezhoda je chyba. Po stiahnutí priečinka appka priečinok ešte prejde: odkaz mimo cieľa alebo názov, ktorý nie je bezpečný vo Windowse (aj `COM0`/`LPT0`), nahlási ako chybu, aj keď je overenie vypnuté. Ak cieľ už obsahuje položku, appka sa opýta: **Prepísať**, **Preskočiť existujúce** alebo **Zrušiť** – nič sa neprepíše potichu. Naraz beží jeden cloudový prenos.

Toto appka odmietne vetou (nikdy potichu): presun (F6), zrkadlenie a overenie, prenos medzi dvoma cloudmi a medzi cloudom a serverom, plánované a uložené prenosy, obľúbené s cloudovou cestou a archívy, rýchle akcie, náhľad, úpravy a preklad súborov v cloude. Súbory najprv skopírujte do tohto počítača. Cloudové miesta sa pri štarte appky neobnovujú.

### V termináli

`rscc cloud --help`; adresa z panela `cloud://názov/cesta` sa berie všade a v `rscc cloud` aj `názov:cesta`:

    rscc cloud add s3 mybucket --provider Minio --endpoint https://s3.example.org --access-key AKIA…     # tajný kľúč sa opýta
    rscc cloud add onedrive od                      # otvorí sa prehliadač, prihláste sa a povoľte prístup
    rscc cloud ls od:Dokumenty
    rscc cloud copy ~/Fotky/vylet.jpg od:Obrázky    # nahratie; potom sa porovnajú kontrolné súčty
    rscc cloud copy od:Obrázky/vylet.jpg ~/Stiahnuté
    rscc cloud mkdir|rename|delete …

Po kopírovaní sa porovnajú kontrolné súčty, kde ich služba má. Kde ich nemá (alebo len pri niektorých súboroch), appka otvorene povie, že sa overila len veľkosť. Zatiaľ nie je: presun, zrkadlenie, kopírovanie medzi dvoma cloudmi a plánované cloudové prenosy.

### Google Drive: tri cesty

**Pripojenie Google Drive cez rclone nemusí fungovať.** O prihlásení rozhoduje Google a rclone, Rsync Commander naň nemá vplyv. Na macOS a Windows odporúčame oficiálnu appku od Googlu (prvá cesta), na Linuxe vlastný kľúč.

**1. Aplikácia od Googlu (macOS a Windows, odporúčané).** Nainštalujte [Google Drive for desktop](https://www.google.com/drive/download/) (v okne je tlačidlo **Stiahnuť Google Drive…**) a prihláste sa v nej. Disk sa potom v Rsync Commanderi objaví sám medzi **Cloudové úložiská** v ponuke priečinkového tlačidla (vo Windows je to aj samostatný disk, napríklad `G:`). rclone sa nepoužíva. Pre Linux taká aplikácia nie je.

**2. Vlastný kľúč (odporúčaná cesta cez rclone).** *Pridať…* → Google Drive → **Vlastný kľúč (odporúčané)**. V okne je tlačidlo na každú stránku:

1. [Vytvorte projekt](https://console.cloud.google.com/projectcreate) (ľubovoľný názov). Na ďalších stránkach skontrolujte, že je vybraný práve on.
2. [Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com): kliknite **Enable**.
3. [Súhlas OAuth](https://console.cloud.google.com/auth/overview): **Get started**, názov aplikácie, váš e-mail, Audience **External**, **Create**. Potom v **Audience** kliknite **Publish app**. Kým je aplikácia v testovacom režime, musíte sa pridať ako testovací používateľ a prihlásenie vyprší po 7 dňoch. Ak je tlačidlo sivé, Google chce najprv v **Branding** adresu domovskej stránky a zásad ochrany súkromia.
4. [Vytvorte klienta](https://console.cloud.google.com/auth/clients/create): Application type **Desktop app**, **Create**. Hneď skopírujte Client ID a Client secret a vložte ich do appky.

Pri prihlásení Google upozorní, že aplikácia nie je overená: zvoľte **Advanced** a pokračujte (je to vaša aplikácia). Návod rclone uvádza aj oprávnenia na pridanie v *Data Access*; ak ich Google bude chcieť, pozrite [Making your own client_id](https://rclone.org/drive/#making-your-own-client-id). V termináli: `rscc cloud add drive gd --client-id …` (na client secret sa potom opýta bez zobrazenia; bez terminálu ho pošlite jedným riadkom na štandardný vstup a pridajte `--secret-stdin`; `--client-secret` funguje tiež, ale tajomstvo vidno v zozname procesov).

**3. Spoločný kľúč rclone.** Bez prípravy: zvoľte **Spoločný kľúč rclone** (v termináli: `rscc cloud add drive gd`). Google preň obmedzuje nové prihlásenia, takže vás môže odmietnuť stránkou, že aplikácia dosiahla limit nových prihlásení; rclone sa to nedozvie a ďalej čaká. Vtedy stlačte **Zastaviť** (v termináli `Ctrl+C`) a použite vlastný kľúč; polovičné úložisko po tom nezostane. Kľúč sa navyše [ruší a počas roka 2026 prestane fungovať](https://rclone.org/drive/#making-your-own-client-id); presný deň nie je uvedený. Keď prestane fungovať, úložisko odstráňte a pridajte znova s vlastným kľúčom.

Client secret desktopovej aplikácie podľa Googlu nie je dôverný. Appka ho odovzdá rclone cez jeho overené ovládacie rozhranie, takže nie je v príkazovom riadku rclone; vidno ho len vtedy, ak ho napíšete do príkazu `rscc`, a to v riadku tohto príkazu.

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

**„rsync skončil s kódom 23".** Niektoré súbory sa nepodarilo preniesť, najčastejšie pre
chýbajúce práva alebo plný disk. Otvorte log – presný dôvod je v riadkoch začínajúcich
`rsync:`.

**„Rsync na serveri je starý…".** Na serveri beží `openrsync` (iný Mac) alebo starý rsync a cesta na serveri obsahuje
medzeru alebo špeciálny znak. Je to ochrana: taký rsync odovzdá názov shellu na serveri. Nainštalujte tam GNU rsync
3.1 alebo novší; na Macu (`brew install rsync`) pridajte do ďalších volieb aj
`--rsync-path=/opt/homebrew/bin/rsync`.

**„Na tomto serveri je starý rsync od Applu (openrsync)…".** S takým serverom sa dá len obyčajne kopírovať. Presun,
zrkadlenie, staršie verzie, „preskočiť existujúce“ a „len novšie“ sa nespustia. Nainštalujte tam GNU rsync ako vyššie.

**Pripojenie k serveru zlyhá.** Skúste v Termináli `ssh user@server` – ak nejde ani tam,
problém je v adrese, porte alebo prihlasovacích údajoch. Ak ssh ide, ale panel hlási chybu
s `rsync`, na serveri pravdepodobne rsync nie je nainštalovaný.

**Okno na heslo sa neobjaví alebo je schované.** Pozrite sa za ostatné okná – dialóg patrí
systému, nie appke. Pohodlnejšie je prihlásenie kľúčom: `ssh-copy-id user@server`.

**Kde sú logy?** Ikona → **Otvoriť priečinok s logmi**, alebo `~/Library/Logs/RsyncCommander/`.

Nenašli ste odpoveď? Napíšte do [Discussions](https://github.com/Lacike007/rsync-commander/discussions) alebo na <rsynccommander.relapse181@passmail.net>
alebo založte [issue](https://github.com/Lacike007/rsync-commander/issues/new/choose).
