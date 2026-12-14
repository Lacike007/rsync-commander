# Prenos server → server (návrh, 2026-12-14)

Používateľ: v ľavom paneli server A, v pravom server B, F5/F6 (aj zrkadlenie, overenie) prenesie priamo medzi nimi.
Všade: okno Mac, okno Qt (Linux/Windows), rscc (`rscc copy srvA:/x srvB:/y`), rscc ui, naplánované prenosy.
MCP zatiaľ NIE (ostáva odmietnuté – server→server rozširuje, čo AI môže robiť; rozhodne sa neskôr).

## Princíp
rsync beží na serveri A a posiela na B. Jadro spustí lokálne:

    ssh <bežné voľby appky pre A> -- A '<skript>'

kde skript (POSIX sh) urobí:
1. `umask 077; kh=$(mktemp) || exit 97; trap 'rm -f "$kh"' EXIT`
2. zapíše do `$kh` kľúče hostiteľa B (pozri „Kľúč hostiteľa B“), riadky v tvare `rsc-b <typ> <kľúč>`
3. `exec`-ne nie, ale spustí: `rsync <argumenty> -e '<ssh na B>' -- <cesty na A> <user@hostB:cieľ>`
   a vráti jeho návratový kód.

`<ssh na B>` = `ssh -p PORT -o BatchMode=yes -o ConnectTimeout=15 -o HostKeyAlias=rsc-b -o UserKnownHostsFile=$kh -o StrictHostKeyChecking=yes -o GlobalKnownHostsFile=/dev/null [-i ~/.ssh/<kľúč appky> -o IdentitiesOnly=yes]`
(v rsync -e je to jeden reťazec; cestu `$kh` vložiť tak, aby ju rozvinul shell na A – skript ju pozná ako premennú).

Všetky argumenty a cesty sa do skriptu vkladajú VÝHRADNE cez `RsyncCommand.shellQuote` (jednoduché úvodzovky). Žiadny text
z názvov súborov sa nesmie dostať do skriptu nepoquotovaný. Cesty na A sú lokálne cesty A (bez `host:`), cesty začínajúce `-`
odmietnuť (ako dnes `remoteProblem`), za argumentmi vždy `--`.

## Údaje o B (na Macu)
- `ssh -G <alias B>` → `hostname`, `user`, `port`, `hostkeyalias` (ak je), `proxyjump`/`proxycommand` (ak je nastavené → zatiaľ odmietnuť
  s vysvetlením „server B je dostupný len cez skok/proxy – priamy prenos nejde, použite prenos cez Mac“).
- Cieľ pre rsync na A: `user@hostname:cesta` (IPv6 hostname v hranatých zátvorkách).
- Kľúč hostiteľa B: `ssh-keygen -F <meno> -f ~/.ssh/known_hosts` kde meno = hostkeyalias, inak `hostname` pri porte 22, inak `[hostname]:port`;
  z výstupu vziať riadky s kľúčom, prvé pole (meno/hash) nahradiť `rsc-b`. Ak sa nič nenájde → B ešte nebol z Macu overený:
  appka sa na B najprv pripojí sama (bežné overenie kľúča ako dnes) a potom to skúsi znova. Kľúče sa nikdy neprijímajú naslepo.

## Kontrola pred prenosom (nové: `RemotePair.check(A, B)`)
Jeden príkaz na A (cez to isté zdieľané spojenie): `command -v rsync`, `rsync --version` (moderný = 3.1+, kvôli `--info=progress2` a `-s`),
a skúšobné `ssh <ssh na B> -- true` (BatchMode). Výsledok:
- `ok` (+ verzia rsync na A, či treba kľúč appky),
- `noRsync` – na A chýba rsync,
- `auth` – A sa na B neprihlási (Permission denied / BatchMode) → ponúknuť nastavenie,
- `hostKey` – nesedí kľúč hostiteľa B (Host key verification failed) → NEPONÚKAŤ obídenie; vysvetliť (možný podvrh),
- `unreachable` – A sa k B nedostane (timeout, no route, resolve) → ponúknuť prenos cez Mac,
- `proxy` – B len cez proxy/skok → ponúknuť prenos cez Mac.
Kontrola sa robí pred každým prenosom (aj naplánovaným); výsledok `ok` sa môže na 10 minút zapamätať pre dvojicu (A, B).

## Jednorazové nastavenie prístupu A → B (`RemotePair.setup(A, B)`), len po potvrdení používateľa
Dialóg presne povie, čo sa stane: „Na serveri A sa vytvorí kľúč ~/.ssh/rsync-commander-<krátky-id> (bez hesla, len pre prenosy na B)
a jeho verejná časť sa pridá na server B do ~/.ssh/authorized_keys. Zrušiť sa to dá zmazaním toho riadka na B a súboru na A.“
1. na A: ak súbor neexistuje, `ssh-keygen -q -t ed25519 -N '' -C 'rsync-commander <A>-><B>' -f ~/.ssh/rsync-commander-<id>`; prečítať `.pub`
   (overiť, že je to jeden riadok `ssh-ed25519 <base64> <komentár>` – inak odmietnuť).
2. na B (bežným spojením z Macu): `umask 077; mkdir -p ~/.ssh && touch ~/.ssh/authorized_keys && (grep -qxF '<riadok>' ~/.ssh/authorized_keys || printf '%s\n' '<riadok>' >> ~/.ssh/authorized_keys)`
   (riadok cez shellQuote; voliteľne predpona `restrict ` – zakáže presmerovania/pty; rsync cez ssh funguje aj s ňou).
3. zapamätať v nastaveniach appky dvojicu (A, B) → meno kľúča na A; použiť `-i ~/.ssh/rsync-commander-<id> -o IdentitiesOnly=yes`.
4. znova `check`.
`<id>` = prvých 8 hex SHA-256 z „A|B“ (deterministické; žiadne časti mien hostiteľov v názve súboru).

## Prenos cez Mac (náhrada, keď priamo nejde)
Dva bežné prenosy jadra za sebou: A → dočasný priečinok na Macu (`~/Library/Caches/RsyncCommander/relay/<UUID>` / Linux `~/.cache/rsync-commander/relay/…`
/ Windows `%LOCALAPPDATA%\…`, práva 0700), potom dočasný → B s overením; potom dočasný priečinok zmazať (aj pri zlyhaní/zrušení).
Pred začatím skontrolovať voľné miesto (veľkosť zdroja `--remote-size` vs. voľné miesto) a odmietnuť, ak nestačí. Presun (F6): zdroj na A sa
zmaže až po úspešnom overení na B. Zrkadlenie cez Mac: povolené, --delete platí len pre druhú fázu (dočasný → B).

## Fázy a režimy (priamo)
- copy: prenos na A → B (+ overenie `--checksum --dry-run --itemize-changes` tým istým spôsobom, rozdiely = zlyhanie overenia ako dnes).
- move: prenos, overenie, potom prenos s `--remove-source-files`, potom upratanie prázdnych priečinkov na A (ako dnes pri serveri – ten istý kód, len na A).
- mirror: `--delete` na B.
- verify: len overenie.
- dry run, limit rýchlosti, vynechania, `--files-from` (zoznam sa musí poslať na A – do toho istého skriptu cez dočasný súbor, alebo zatiaľ odmietnuť),
  preskočenie jedného súboru (skip list) – rovnako cez dočasný súbor na A; čo sa nedá, jasne odmietnuť.
- priebeh: výstup rsyncu na A ide cez ssh na stdout jadra → rovnaké parsovanie ako dnes (`isModern` podľa verzie rsync na A, nie na Macu).
- zrušenie: ukončiť lokálny ssh → rsync na A dostane SIGHUP a skončí; žiadne procesy nesmú ostať bežať na A (overiť testom: `pkill`-free, cez `-t`? NIE – bez pty; spoliehať sa na zatvorenie kanála).

## Kde sa dnes odmieta „Medzi dvoma servermi sa prenášať nedá“
Mac CommanderWindow (riadky ~924, ~1019, ~1317, ~1369, porovnanie ~1445 – porovnanie server↔server zatiaľ nechať odmietnuté), Schedule.swift ~751,
Qt rsync_commander.py, rscc.py, rscc_tui.py – nahradiť: kontrola → (nastavenie | prenos cez Mac | odmietnutie s dôvodom).

## Testy (bez skutočných serverov)
Existujúci mechanizmus `RSC_SSH_TOOL` / `srv:` v scripts/test.sh simuluje server lokálne. Rozšíriť tak, aby falošný ssh na „A“ spustil skript lokálne
a vnorené `ssh … rsc-b …` z rsync -e tiež smerovalo na falošný ssh (napr. PATH s falošným `ssh` pre skript na A). Testovať: copy, move (zdroj zmizne
až po overení), mirror, verify s rozdielom, názvy s medzerou/úvodzovkou/`$(...)`/novým riadkom/pomlčkou na začiatku, zrušenie, chýbajúci rsync na A,
auth zlyhanie → `auth`, zlý kľúč hostiteľa → `hostKey`, nastavenie prístupu (kľúč sa vytvorí na A, riadok raz – nie dvakrát – na B), prenos cez Mac
vrátane upratania dočasného priečinka.
