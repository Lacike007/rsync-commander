#!/bin/zsh
# Testy bez UI: zostaví appku a prejde vstavané self-testy a skutočné lokálne prenosy.
#   ./scripts/test.sh
# V CI (premenná CI) sa testy Kľúčenky pri zlyhaní len preskočia – bežec nemusí mať odomknutú Kľúčenku.
set -uo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"
# Swift nainštalovaný cez swiftly (Linux) nemusí byť v PATH tohto shellu.
[[ -f "${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/env.sh" ]] && source "${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/env.sh"
# Bez úspešného zostavenia by testy bežali proti starému programu.
swift build -c release 2>&1 | tail -1
[[ ${pipestatus[1]} == 0 ]] || { print "Zostavenie zlyhalo."; swift build -c release 2>&1 | grep -E "error" | head -20; exit 1 }
BIN="$ROOT/.build/release/RsyncCommander"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

failed=0
MAC=0; [[ "$OSTYPE" == darwin* ]] && MAC=1
# shasum na macOS, sha1sum na Linuxe.
if ! command -v shasum > /dev/null; then shasum() { sha1sum "$@" }; fi
pass() { print -- "ok    $1" }
fail() { print -- "FAIL  $1"; failed=$((failed + 1)) }
# check <názov> <príkaz…>: prejde, keď príkaz skončí nulou.
check() {
    local name="$1"; shift
    if "$@" > "$WORK/out.txt" 2>&1; then pass "$name"; else fail "$name"; sed 's/^/        /' "$WORK/out.txt"; fi
}
# Test, ktorý v CI smie zlyhať (Kľúčenka).
optional() {
    local name="$1"; shift
    if "$@" > "$WORK/out.txt" 2>&1; then pass "$name"
    elif [[ -n "${CI:-}" ]]; then print -- "skip  $name (CI)"
    else fail "$name"; sed 's/^/        /' "$WORK/out.txt"; fi
}

check "cesty a servery (--path-selftest)" "$BIN" --path-selftest
check "premenovanie, hľadanie, ikony (--tools-selftest)" "$BIN" --tools-selftest
[[ $MAC == 1 ]] && check "virtuálny panel (--pane-selftest)" "$BIN" --pane-selftest
check "čas naplánovaných prenosov (--schedule-selftest)" "$BIN" --schedule-selftest
check "sieťové disky (--netvolume-selftest)" "$BIN" --netvolume-selftest
check "porovnanie verzií (--update-selftest)" "$BIN" --update-selftest
check "výpis servera bez rsyncu (--shell-list-selftest)" "$BIN" --shell-list-selftest
if (( MAC )); then
    python3 "$ROOT/scripts/testing/fake_ai_server.py" "$WORK/ai-port" &
    AI_SERVER=$!
    for _ in {1..50}; do [[ -s "$WORK/ai-port" ]] && break; sleep 0.1; done
    check "AI cez API proti skúšobnému serveru (--ai-api-selftest)" "$BIN" --ai-api-selftest "http://127.0.0.1:$(<"$WORK/ai-port")"
    kill $AI_SERVER 2>/dev/null
fi
# Kľúčenka, vydávanie hesla a ikony obľúbených sú len v macOS appke.
if (( MAC )); then
check "šifrovaný export obľúbených (--favorites-selftest)" "$BIN" --favorites-selftest
check "rýchle akcie s obrázkami (--image-selftest)" "$BIN" --image-selftest
[[ $MAC == 1 ]] && check "prepísať a zmazať (--shred-selftest)" "$BIN" --shred-selftest
# --trash musí odmietnuť prázdnu, relatívnu a zakázanú cestu (domovský priečinok) – nikdy nič nepresunie.
refuses() { local name="$1"; shift; if "$@" > "$WORK/out.txt" 2>&1; then fail "$name"; else pass "$name"; fi }
[[ $MAC == 1 ]] && refuses "--trash odmietne prázdnu cestu" "$BIN" --trash ""
[[ $MAC == 1 ]] && refuses "--trash odmietne relatívnu cestu" "$BIN" --trash relative/path
[[ $MAC == 1 ]] && refuses "--trash odmietne domovský priečinok" "$BIN" --trash "$HOME"
check "panel sa obnoví sám pri zmene v priečinku (--watch-selftest)" "$BIN" --watch-selftest
optional "Kľúčenka (--keychain-selftest)" "$BIN" --keychain-selftest
optional "vydávanie hesla (--askpass-selftest)" "$BIN" --askpass-selftest

# Každá ikona z ponuky má pribalený obrázok.
missing=0
for key in $("$BIN" --icon-keys); do
    [[ -f "$ROOT/Resources/Emoji/$key.png" ]] || { print -- "        chýba Resources/Emoji/$key.png"; missing=1 }
done
[[ $missing == 0 && -f "$ROOT/Resources/Emoji/LICENSE" ]] && pass "obrázky ikon" || fail "obrázky ikon"
fi

# Zdrojový strom s medzerami, diakritikou a skrytým súborom.
make_source() {
    rm -rf "$WORK/src" "$WORK/dst"
    mkdir -p "$WORK/src/priečinok s medzerou/hlbšie" "$WORK/dst"
    print "prvý" > "$WORK/src/súbor č. 1.txt"
    print "druhý" > "$WORK/src/priečinok s medzerou/b.txt"
    print "tretí" > "$WORK/src/priečinok s medzerou/hlbšie/c;d \$(x).txt"
    print "skrytý" > "$WORK/src/.skrytý"
    head -c 300000 /dev/urandom > "$WORK/src/data.bin"
}

# Prenosy prejdú s každým rsyncom, ktorý na stroji je: vlastným (3.x) aj systémovým.
transfers() {
    local label="$1"; shift
    local -a flags=("$@")

    make_source
    check "$label: kopírovanie" "$BIN" $flags --headless copy "$WORK/dst" "$WORK/src"
    check "$label: kópia je zhodná" diff -r "$WORK/src" "$WORK/dst/src"
    check "$label: overenie" "$BIN" $flags --headless verify "$WORK/dst" "$WORK/src"

    print "zmena" >> "$WORK/dst/src/súbor č. 1.txt"
    "$BIN" $flags --overwrite-check "$WORK/dst" "$WORK/src" > "$WORK/overwrite.txt" 2>&1
    grep -q "^new=0 conflicts=1 other=0$" "$WORK/overwrite.txt" && pass "$label: otázka pred prepísaním" \
        || { fail "$label: otázka pred prepísaním"; sed 's/^/        /' "$WORK/overwrite.txt" }
    # Neúplný súbor po prerušenom prenose (rsync --partial mu dá čas 0): v otázke slovami, nie 1.1.1970.
    touch -t 197001010000.00 "$WORK/dst/src/súbor č. 1.txt" 2> /dev/null
    python3 -c 'import os,sys; os.utime(sys.argv[1], (0.4, 0.4))' "$WORK/dst/src/súbor č. 1.txt" 2> /dev/null
    "$BIN" $flags -language sk --overwrite-check "$WORK/dst" "$WORK/src" > "$WORK/overwrite.txt" 2>&1
    grep -q "neúplný (prerušený prenos)" "$WORK/overwrite.txt" && ! grep -q "1970" "$WORK/overwrite.txt" \
        && pass "$label: neúplný súbor v cieli opísaný slovami" \
        || { fail "$label: neúplný súbor v cieli opísaný slovami"; sed 's/^/        /' "$WORK/overwrite.txt" }
    # „Preskočiť“ pri jednom súbore: zoznam pre --exclude-from, súbor v cieli ostane, ostatné sa prenesú.
    print "/src/súbor č. 1.txt" > "$WORK/rsc-skip-test.txt"
    print "nový" > "$WORK/src/nový.txt"
    check "$label: prenos s preskočeným súborom" "$BIN" $flags --headless copy "$WORK/dst" "$WORK/src" --skip-list "$WORK/rsc-skip-test.txt"
    [[ $(tail -1 "$WORK/dst/src/súbor č. 1.txt") == zmena && -f "$WORK/dst/src/nový.txt" && ! -e "$WORK/rsc-skip-test.txt" ]] \
        && pass "$label: preskočený súbor ostal, zoznam zmazaný" || fail "$label: preskočený súbor ostal, zoznam zmazaný"
    rm -f "$WORK/src/nový.txt" "$WORK/dst/src/nový.txt"

    "$BIN" $flags --compare "$WORK/src" "$WORK/dst/src" > "$WORK/compare.txt" 2>&1
    [[ $(grep -c "súbor č. 1.txt" "$WORK/compare.txt") == 1 && $(wc -l < "$WORK/compare.txt") -eq 1 ]] \
        && pass "$label: porovnanie priečinkov" || { fail "$label: porovnanie priečinkov"; sed 's/^/        /' "$WORK/compare.txt" }

    rm "$WORK/src/data.bin"
    check "$label: zrkadlenie" "$BIN" $flags --headless mirror "$WORK/dst/src" "$WORK/src" --contents
    check "$label: zrkadlo je zhodné" diff -r "$WORK/src" "$WORK/dst/src"

    check "$label: skúška nanečisto" "$BIN" $flags --headless copy "$WORK/dst/sucho" "$WORK/src" --dry-run
    [[ ! -e "$WORK/dst/sucho/src" ]] && pass "$label: nanečisto nič nezapísalo" || fail "$label: nanečisto nič nezapísalo"

    check "$label: presun" "$BIN" $flags --headless move "$WORK/dst/presun" "$WORK/src"
    [[ ! -e "$WORK/src" && -f "$WORK/dst/presun/src/.skrytý" ]] && pass "$label: presun zdroj odstránil" \
        || fail "$label: presun zdroj odstránil"
}

transfers "predvolený rsync"
(( MAC )) && [[ -x /usr/bin/rsync ]] && transfers "systémový rsync" -forceSystemRsync YES

"$BIN" --list "$WORK/dst" > "$WORK/list.txt" 2>&1
grep -q "^d .*presun$" "$WORK/list.txt" && pass "výpis priečinka" || { fail "výpis priečinka"; sed 's/^/        /' "$WORK/list.txt" }

# Archívy ako priečinky: výpis a rozbalenie cez systémový tar, názvy s medzerami, diakritikou a znakmi masky.
# Názvy sa porovnávajú cez obsah súborov: disk a archív môžu tú istú diakritiku ukladať rôznymi bajtmi.
sums() { (cd "$1" && find . -type f -exec shasum {} + | cut -d' ' -f1 | sort | shasum | cut -d' ' -f1) }
make_source
mkdir "$WORK/arch"
(cd "$WORK/src" && zip -q -r "$WORK/arch/a.zip" . && tar -czf "$WORK/arch/a.tar.gz" . \
    && tar -cf "$WORK/arch/bez.tar" "priečinok s medzerou/hlbšie/c;d \$(x).txt" "súbor č. 1.txt")
for archive in a.zip a.tar.gz; do
    "$BIN" --archive-list "$WORK/arch/$archive" > "$WORK/alist.txt" 2>&1
    [[ $(grep -c "" "$WORK/alist.txt") == 4 && $(grep -c "^d -1 " "$WORK/alist.txt") == 1 ]] \
        && grep -q "^- 300000 date data.bin$" "$WORK/alist.txt" \
        && pass "archív $archive: výpis" || { fail "archív $archive: výpis"; sed 's/^/        /' "$WORK/alist.txt" }
    "$BIN" --archive-extract "$WORK/arch/$archive/priečinok s medzerou" "$WORK/arch/$archive/data.bin" > "$WORK/aout.txt" 2>&1
    folder="$(sed -n 1p "$WORK/aout.txt")"; file="$(sed -n 2p "$WORK/aout.txt")"
    [[ -d "$folder" && "$(sums "$folder")" == "$(sums "$WORK/src/priečinok s medzerou")" ]] && cmp -s "$WORK/src/data.bin" "$file" \
        && pass "archív $archive: rozbalenie" || { fail "archív $archive: rozbalenie"; sed 's/^/        /' "$WORK/aout.txt" }
done
"$BIN" --archive-list "$WORK/arch/bez.tar/priečinok s medzerou/hlbšie" > "$WORK/alist.txt" 2>&1
[[ $(grep -c "" "$WORK/alist.txt") == 1 ]] && grep -q '^- 7 date c;d \$(x).txt$' "$WORK/alist.txt" \
    && pass "archív bez záznamov priečinkov: výpis" || { fail "archív bez záznamov priečinkov: výpis"; sed 's/^/        /' "$WORK/alist.txt" }
folder="$("$BIN" --archive-extract "$WORK/arch/bez.tar/priečinok s medzerou" 2>&1 | head -1)"
[[ -d "$folder" && $(find "$folder" -type f | wc -l) -eq 1 ]] && pass "archív bez záznamov priečinkov: rozbalenie" \
    || { fail "archív bez záznamov priečinkov: rozbalenie"; print -- "        $folder" }
mkdir "$WORK/maska" && print "hviezda" > "$WORK/maska/a*b [1].txt" && print "iné" > "$WORK/maska/axb 1.txt"
(cd "$WORK" && tar -cjf "$WORK/arch/maska.tbz2" maska)
file="$("$BIN" --archive-extract "$WORK/arch/maska.tbz2/maska/a*b [1].txt" 2>&1 | head -1)"
[[ -f "$file" && "$(cat "$file" 2>/dev/null)" == "hviezda" && $(find "${file:h}" -type f | wc -l) -eq 1 ]] \
    && pass "archív: názov so znakmi masky sa berie doslova" || { fail "archív: názov so znakmi masky sa berie doslova"; print -- "        $file" }
# Spätná lomka v názve; na macOS aj značka karantény, ktorá prejde na súbor uložený bez práva na zápis.
mkdir "$WORK/q" && print '#!/bin/sh' > "$WORK/q/spusti.command" && print "lomka" > "$WORK/q/a\\b.txt" && chmod 555 "$WORK/q/spusti.command"
(cd "$WORK" && tar -cf "$WORK/arch/q.tar" q)
if (( MAC )); then
xattr -w com.apple.quarantine "0083;00000000;Safari;" "$WORK/arch/q.tar"
file="$("$BIN" --archive-extract "$WORK/arch/q.tar/q/spusti.command" 2>&1 | head -1)"
[[ -f "$file" && "$(xattr -p com.apple.quarantine "$file" 2>/dev/null)" == "0083;00000000;Safari;" && -w "$file" ]] \
    && pass "archív: karanténa prejde aj na súbor len na čítanie" || { fail "archív: karanténa prejde aj na súbor len na čítanie"; print -- "        $file" }
fi
file="$("$BIN" --archive-extract "$WORK/arch/q.tar/q/a\\b.txt" 2>&1 | head -1)"
[[ -f "$file" && "$(cat "$file" 2>/dev/null)" == "lomka" ]] && pass "archív: spätná lomka v názve" \
    || { fail "archív: spätná lomka v názve"; print -- "        $file" }

# To isté cez 7-Zip, ak je nainštalovaný (inak sa používa len pre arj a ako záloha).
if SEVENZIP="$(command -v 7zz || command -v 7z)"; then
    "$BIN" --force-7zip --archive-list "$WORK/arch/a.zip" > "$WORK/alist.txt" 2>&1
    [[ $(grep -c "" "$WORK/alist.txt") == 4 && $(grep -c "^d -1 " "$WORK/alist.txt") == 1 ]] \
        && grep -q "^- 300000 date data.bin$" "$WORK/alist.txt" \
        && pass "7-Zip: výpis" || { fail "7-Zip: výpis"; sed 's/^/        /' "$WORK/alist.txt" }
    "$BIN" --force-7zip --archive-extract "$WORK/arch/a.zip/priečinok s medzerou" "$WORK/arch/a.zip/data.bin" > "$WORK/aout.txt" 2>&1
    folder="$(sed -n 1p "$WORK/aout.txt")"; file="$(sed -n 2p "$WORK/aout.txt")"
    [[ -d "$folder" && "$(sums "$folder")" == "$(sums "$WORK/src/priečinok s medzerou")" ]] && cmp -s "$WORK/src/data.bin" "$file" \
        && pass "7-Zip: rozbalenie" || { fail "7-Zip: rozbalenie"; sed 's/^/        /' "$WORK/aout.txt" }
else
    print -- "skip  7-Zip (nie je nainštalovaný)"
fi
"$BIN" --archive-list "$WORK/src/data.bin" > /dev/null 2>&1 && fail "obyčajný súbor nie je archív" || pass "obyčajný súbor nie je archív"

# Prenos cez SSH na server bez rsyncu: falošné ssh spustí príkaz lokálne (tar na oboch stranách).
make_source
cat > "$WORK/fakessh" <<'SH'
#!/bin/sh
while [ "$1" != "--" ]; do shift; done
shift; shift
exec sh -c "$1"
SH
chmod +x "$WORK/fakessh"
touch "$WORK/src/priečinok s medzerou/.DS_Store"
export RSC_SSH_TOOL="$WORK/fakessh"
check "cez SSH: nahranie" "$BIN" --headless copy "srv:$WORK/remote/up" "$WORK/src/priečinok s medzerou" "$WORK/src/súbor č. 1.txt" --via-ssh
check "cez SSH: obsah sedí" diff -r -x .DS_Store "$WORK/src/priečinok s medzerou" "$WORK/remote/up/priečinok s medzerou"
check "cez SSH: bez .DS_Store" test ! -e "$WORK/remote/up/priečinok s medzerou/.DS_Store"
check "cez SSH: len obsah priečinka" "$BIN" --headless copy "srv:$WORK/remote/obsah" "$WORK/src/priečinok s medzerou" --contents --via-ssh
check "cez SSH: obsah bez priečinka" test -f "$WORK/remote/obsah/b.txt"
check "cez SSH: presun zo servera" "$BIN" --headless move "$WORK/down" "srv:$WORK/remote/up/súbor č. 1.txt" --via-ssh
mkdir -p "$WORK/remote/pomlcka"; print x > "$WORK/remote/pomlcka/--checkpoint=1"
check "cez SSH: názov s pomlčkou nie je prepínač" "$BIN" --headless copy "$WORK/down3" "srv:$WORK/remote/pomlcka/--checkpoint=1" --via-ssh
check "cez SSH: súbor s pomlčkou prišiel" test -f "$WORK/down3/--checkpoint=1"
check "cez SSH: presun zmazal zdroj" test -f "$WORK/down/súbor č. 1.txt" -a ! -e "$WORK/remote/up/súbor č. 1.txt"
"$BIN" --headless copy "$WORK/down2" "srv:$WORK/remote/nie je" --via-ssh > /dev/null 2>&1 \
    && fail "cez SSH: chýbajúci zdroj je chyba" || pass "cez SSH: chýbajúci zdroj je chyba"
# Napadnutý server pošle pri sťahovaní cez ssh+tar aj položky, o ktoré sa nežiadalo, a „./“ s inými právami.
mkdir -p "$WORK/zly/chcem" "$WORK/domov"
print "áno" > "$WORK/zly/chcem/f.txt"; print "podstrčené" > "$WORK/zly/.zshrc"
chmod 777 "$WORK/zly"; chmod 700 "$WORK/domov"
(cd "$WORK/zly" && COPYFILE_DISABLE=1 tar -cf "$WORK/zly.tar" ./)
cat > "$WORK/zlessh" <<SH
#!/bin/sh
cat "$WORK/zly.tar"
SH
chmod +x "$WORK/zlessh"
export RSC_SSH_TOOL="$WORK/zlessh"
perms() { stat -c %a "$1" 2> /dev/null || stat -f %Lp "$1" }
"$BIN" --headless copy "$WORK/domov" "srv:/kdekolvek/chcem" --via-ssh > "$WORK/out.txt" 2>&1
[[ -f "$WORK/domov/chcem/f.txt" && ! -e "$WORK/domov/.zshrc" ]] && pass "cez SSH: server nepodstrčí nepýtané súbory" \
    || { fail "cez SSH: server nepodstrčí nepýtané súbory"; ls -la "$WORK/domov" | sed 's/^/        /'; sed 's/^/        /' "$WORK/out.txt" }
"$BIN" --headless copy "$WORK/domov" "srv:/kdekolvek" --contents --via-ssh > "$WORK/out.txt" 2>&1
[[ $(perms "$WORK/domov") == 700 ]] && pass "cez SSH: práva cieľového priečinka ostanú" \
    || { fail "cez SSH: práva cieľového priečinka ostanú ($(perms "$WORK/domov"))"; sed 's/^/        /' "$WORK/out.txt" }
unset RSC_SSH_TOOL

# Číslo verzie je všade rovnaké (Info.plist, okno Qt, metainfo pre Discover a GNOME Softvér).
if command -v python3 > /dev/null; then
    check "verzia všade rovnaká" "$ROOT/scripts/release/set-version.sh" --check
fi

# „Prepísať a zmazať“ (linux/rsc_shred.py, spoločné pre Qt, rscc a rscc ui).
if command -v python3 > /dev/null; then
    if python3 "$ROOT/linux/shred_selftest.py" > "$WORK/shred.txt" 2>&1; then
        pass "prepísať a zmazať (linux/shred_selftest.py)"
    else
        fail "prepísať a zmazať (linux/shred_selftest.py)"; grep -v "^ok" "$WORK/shred.txt" | sed 's/^/        /'
    fi
fi

# Príkaz rscc (terminálová verzia) nad práve zostaveným jadrom; potrebuje Python 3.
if ! command -v python3 > /dev/null; then
    print -- "skip  príkaz rscc: chýba python3"
elif RSYNCCOMMANDER_ENGINE="$BIN" python3 "$ROOT/linux/rscc_selftest.py" > "$WORK/rscc.txt" 2>&1; then
    pass "príkaz rscc (linux/rscc_selftest.py)"
else
    fail "príkaz rscc (linux/rscc_selftest.py)"; grep -v "^ok" "$WORK/rscc.txt" | sed 's/^/        /'
fi
# Dvojpanelové rozhranie rscc (Textual z build/tui-vendor; stiahne sa raz, potrebuje sieť k PyPI).
if ! command -v python3 > /dev/null; then
    print -- "skip  rozhranie rscc: chýba python3"
elif ! "$ROOT/scripts/tui-vendor.sh" > "$WORK/tui-vendor.txt" 2>&1; then
    print -- "skip  rozhranie rscc: Textual sa nedal stiahnuť (scripts/tui-vendor.sh)"
elif RSYNCCOMMANDER_ENGINE="$BIN" python3 "$ROOT/linux/rscc_tui_selftest.py" > "$WORK/rscc-tui.txt" 2>&1; then
    pass "rozhranie rscc (linux/rscc_tui_selftest.py)"
else
    fail "rozhranie rscc (linux/rscc_tui_selftest.py)"; grep -v "^ok" "$WORK/rscc-tui.txt" | tail -30 | sed 's/^/        /'
fi

# Okno pre Linux (Qt), ak je PySide6: preklikne ho bez obrazovky.
if (( ! MAC )) && python3 -c "import PySide6.QtWidgets" 2> /dev/null; then
    # Okno dostane jadro, ktoré sa práve zostavilo, nie staršie z build/linux.
    if RSYNCCOMMANDER_ENGINE="$BIN" QT_QPA_PLATFORM=offscreen python3 "$ROOT/linux/qt_selftest.py" > "$WORK/qt.txt" 2>&1; then
        pass "okno Qt (linux/qt_selftest.py)"
    else
        fail "okno Qt (linux/qt_selftest.py)"; grep -v "^ok" "$WORK/qt.txt" | sed 's/^/        /'
    fi
fi

print
if [[ $failed == 0 ]]; then print "Všetko prešlo."; else print "Zlyhalo: $failed"; exit 1; fi
