#!/bin/zsh
# Testy bez UI: zostaví appku a prejde vstavané self-testy a skutočné lokálne prenosy.
#   ./scripts/test.sh
#   ./scripts/test.sh --smoke    len rýchla kontrola (zostavenie + krátke testy, pár minút) – chytí hrubé chyby
#                                skôr, než sa pustí celý beh (test-all ju robí ako prvé kolo)
# V CI (premenná CI) sa testy Kľúčenky pri zlyhaní len preskočia – bežec nemusí mať odomknutú Kľúčenku.
set -uo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"
SMOKE=0
[[ "${1:-}" == --smoke ]] && SMOKE=1
# Na celom stroji smie bežať len jeden beh testov: zväzky, vzory pre pkill a nastavenia appky sú spoločné.
# Zámok je odkaz, ktorého „cieľ“ je PID vlastníka (vytvorí sa naraz aj s PID); po zabitom behu sa prevezme.
LOCK=/tmp/rsync-commander-test.lock
take_lock() {
    local owner=""
    for _ in 1 2; do
        ln -s "$$" "$LOCK" 2> /dev/null && return 0
        owner="$(readlink "$LOCK" 2> /dev/null)"
        [[ "$owner" == <-> ]] && { [[ -e /proc/$owner ]] || ps -p "$owner" > /dev/null 2>&1 } && break
        rm -f "$LOCK" 2> /dev/null
    done
    print "FAIL  iný beh testov už beží (PID ${owner:-?}, zámok $LOCK) – počkajte, kým skončí."
    exit 5
}
take_lock
WORK=""
DISKS=()   # pripojené RAM disky tohto behu: pri prerušení ich odpojí EXIT
RUN_LIMITED="$ROOT/scripts/testing/run_limited.py"
DISK_LIMIT=(python3 -I "$RUN_LIMITED" 900)   # test s obrazom disku
cleanup() {
    local disk
    # jedno zlyhané odpojenie nesmie zastaviť ostatné
    for disk in $DISKS; do python3 -I "$RUN_LIMITED" 60 hdiutil detach "$disk" -force > /dev/null 2>&1; done
    [[ -n "$WORK" ]] && rm -rf "$WORK"
    [[ "$(readlink "$LOCK" 2> /dev/null)" == $$ ]] && rm -f "$LOCK"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP   # aj prerušený beh po sebe uprace (EXIT)
# Swift nainštalovaný cez swiftly (Linux) nemusí byť v PATH tohto shellu.
[[ -f "${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/env.sh" ]] && source "${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/env.sh"
# Bez úspešného zostavenia by testy bežali proti starému programu.
swift build -c release 2>&1 | tail -1
[[ ${pipestatus[1]} == 0 ]] || { print "Zostavenie zlyhalo."; swift build -c release 2>&1 | grep -E "error" | head -20; exit 1 }
BIN="$ROOT/.build/release/RsyncCommander"
# Mac: GNU rsync, ktorý sa pribaľuje do appky; jadro z .build si ho nájde v build/mac-rsync.
if [[ "$OSTYPE" == darwin* ]]; then
    "$ROOT/scripts/mac-rsync.sh" > /dev/null || { print "Zostavenie pribaleného rsyncu zlyhalo."; exit 1 }
    export RSC_BUNDLED_RSYNC="$ROOT/build/mac-rsync/rsync"   # testy, ktoré jadro skopírujú inam
fi
WORK="$(mktemp -d)"

failed=0
MAC=0; [[ "$OSTYPE" == darwin* ]] && MAC=1
# shasum na macOS, sha1sum na Linuxe.
if ! command -v shasum > /dev/null; then shasum() { sha1sum "$@" }; fi
pass() { print -- "ok    $1" }
fail() { print -- "FAIL  $1"; failed=$((failed + 1)) }
# Preskočené sa spočíta a na konci vypíše – inak by „Všetko prešlo“ nehovorilo, čo sa neskúšalo.
SKIPS=()
skip() { print -- "skip  $1"; SKIPS+=("$1") }
# note_skips <výstup> <čo>: samotesty hlásia preskočené časti riadkom „skip …“ alebo „preskočené …“.
note_skips() {
    local line
    for line in ${(f)"$(grep -aE '^(skip |preskočené)|^ *(ok +)?\(.*(preskočené|preskočili)\)$' "$1" 2> /dev/null | sed 's/^ *//')"}; do
        SKIPS+=("$2: $line")
    done
}
summary() {   # summary <veta pri úspechu>
    print
    if (( ${#SKIPS} )); then print "Preskočené: ${#SKIPS}"; print -l -- "        – "${^SKIPS}; print; fi
    if [[ $failed == 0 ]]; then print "$1"; exit 0; else print "Zlyhalo: $failed"; exit 1; fi
}
# refuses <názov> <kód> <príkaz…>: prejde len s presne očakávaným kódom (pád či nespustený program nie je odmietnutie).
refuses() {
    local name="$1" want="$2" got; shift 2
    "$@" > "$WORK/out.txt" 2>&1; got=$?
    if [[ $got == $want ]]; then pass "$name"; else fail "$name (kód $got, čakal sa $want)"; sed 's/^/        /' "$WORK/out.txt"; fi
}
# release_disk <diskN>: odpojí, ak ešte je, a vyškrtne zo zoznamu (uvoľnené číslo môže dostať cudzí disk).
release_disk() {
    hdiutil info | grep -q "^$1[[:space:]]" && python3 -I "$RUN_LIMITED" 60 hdiutil detach "$1" -force > /dev/null 2>&1
    DISKS=(${DISKS:#$1})
}
# check <názov> <príkaz…>: prejde, keď príkaz skončí nulou.
check() {
    local name="$1"; shift
    if "$@" > "$WORK/out.txt" 2>&1; then pass "$name"; note_skips "$WORK/out.txt" "$name"; else fail "$name"; sed 's/^/        /' "$WORK/out.txt"; fi
}
# Test, ktorý v CI smie zlyhať (Kľúčenka).
optional() {
    local name="$1"; shift
    if "$@" > "$WORK/out.txt" 2>&1; then pass "$name"
    elif [[ -n "${CI:-}" ]]; then skip "$name (CI)"
    else fail "$name"; sed 's/^/        /' "$WORK/out.txt"; fi
}

# Každý zdieľaný modul linux/rsc*.py musí ísť do všetkých balíkov (v zdrojákoch testy prejdú aj bez toho).
packaged_modules() {
    local m f bad=0
    for m in linux/rsc_*.py linux/rscc_*.py; do
        [[ $m == *selftest* ]] && continue
        m="${m:t}"
        # install.sh a Flatpak nesú len okno (rsc_*), rscc_* patrí len k rscc.
        local files=(scripts/build.sh)
        [[ $m == rscc_* ]] || files+=(scripts/linux/install.sh packaging/flatpak/io.github.lacike007.rsync_commander.yml)
        for f in $files; do
            grep -q "$m" "$f" || { print "$m chýba v $f"; bad=1 }
        done
        [[ $(grep -c "$m" scripts/linux/package.sh) -ge 2 ]] || { print "$m chýba v scripts/linux/package.sh"; bad=1 }
        grep -q "$m" scripts/linux/appimage.sh || { print "$m chýba v scripts/linux/appimage.sh"; bad=1 }
        grep -q "\"${m%.py}\"" packaging/windows/rsync-commander.spec || { print "${m%.py} chýba v hiddenimports"; bad=1 }
    done
    # Dátový súbor tipov (linux/tips.json) musí byť v každom balíku: appka macOS, deb, tar.gz, Flatpak, Windows (inštalátor aj prenosná).
    # Rovnako dátový súbor funkcií a doplnkov (linux/features.json): skupiny pre okno Funkcie a doplnky na macOS aj v okne Qt.
    for data in tips.json features.json; do
        for f in scripts/build.sh scripts/linux/install.sh packaging/flatpak/io.github.lacike007.rsync_commander.yml packaging/windows/rsync-commander.spec; do
            grep -q "$data" "$f" || { print "$data chýba v $f"; bad=1 }
        done
        [[ $(grep -c "$data" scripts/linux/package.sh) -ge 2 ]] || { print "$data chýba v scripts/linux/package.sh"; bad=1 }
        grep -q "$data" scripts/linux/appimage.sh || { print "$data chýba v scripts/linux/appimage.sh"; bad=1 }
    done
    # AppImage nesie aj rscc.py, okno a ich dátové súbory (l10n.json) a spúšťač AppRun musí byť v scripte.
    for f in rscc.py rscc_tui.py rsync_commander.py l10n.json AppRun; do
        grep -q "$f" scripts/linux/appimage.sh || { print "$f chýba v scripts/linux/appimage.sh"; bad=1 }
    done
    # Inštalátor pre Windows zapisuje výber skupín do súboru, ktorý číta appka (jedno meno na oboch stranách).
    grep -q "installer-features.txt" packaging/windows/installer.iss || { print "installer-features.txt chýba v installer.iss"; bad=1 }
    grep -q "installer-features.txt" linux/rsc_features.py || { print "installer-features.txt chýba v rsc_features.py"; bad=1 }
    return $bad
}
check "moduly vo všetkých balíkoch" packaged_modules
check "AppImage: appimage.sh má platnú syntax (sh -n) a spúšťač AppRun v ňom tiež" sh -c 'sh -n scripts/linux/appimage.sh && sh -n scripts/linux/appimage-sign.sh && sed -n "/^cat > \"\$APPDIR\/AppRun\" <<.APPRUN.\$/,/^APPRUN\$/p" scripts/linux/appimage.sh | sed "1d;\$d" | sh -n'
check "AppImage: informácia o aktualizácii a .zsync (appimage_update.py --selftest)" python3 -I scripts/linux/appimage_update.py --selftest
check "žiadne blikajúce konzolové okno vo Windowse (check_no_window.py)" python3 scripts/testing/check_no_window.py
check "okno nečaká na disk ani sieť (check_ui_thread.py)" python3 scripts/testing/check_ui_thread.py
check "cesty a servery (--path-selftest)" "$BIN" --path-selftest
check "voľné miesto na serveri: df, príkaz, upozornenie (--remotefree-selftest)" "$BIN" --remotefree-selftest
check "premenovanie, hľadanie, ikony (--tools-selftest)" "$BIN" --tools-selftest
if (( SMOKE )); then
    # Rýchla kontrola: Python sa dá preložiť, verzie sedia, a čisté testy bez skutočných prenosov a okien.
    check "Python sa dá preložiť (py_compile)" python3 -m py_compile linux/*.py scripts/testing/*.py
    check "verzia všade rovnaká" "$ROOT/scripts/release/set-version.sh" --check
    check "poistky proti strate dát (--guard-selftest)" "$BIN" --guard-selftest
    for t in shred wipe label eject mkv pdf tips toolupdates cloud transcribe features packagekind selfupdate; do
        check "linux/${t}_selftest.py" python3 "$ROOT/linux/${t}_selftest.py"
    done
    summary "Rýchla kontrola prešla."
fi
[[ $MAC == 1 ]] && check "virtuálny panel (--pane-selftest)" "$BIN" --pane-selftest
[[ $MAC == 1 ]] && check "fronta: kontrola cieľa na rade (--queue-selftest)" "$BIN" --queue-selftest
# Vymazanie celého kľúča (macOS): pravidlá výberu a skutočné vymazanie RAM disku (obraz disku len v testovacom režime).
if [[ $MAC == 1 ]]; then
    check "vymazanie celého kľúča: výber zariadení (--wipe-selftest)" "$BIN" --wipe-selftest
    check "Time Machine: čítanie tmutil, zhoda cieľa, stav (--timemachine-selftest)" "$BIN" --timemachine-selftest
    check "premenovanie kľúča: pravidlá mena a overenie (--label-selftest)" "$BIN" --label-selftest
    check "AI návrh krokov: overenie odpovede (--aiplan-selftest)" "$BIN" --aiplan-selftest
    # Prepis reči: falošný whisper-cli (skutočný model sa v teste nesťahuje); MP3 ide cez ffmpeg na WAV 16 kHz.
    mkdir -p "$WORK/wbin" "$WORK/wav"
    cat > "$WORK/wbin/whisper-cli" <<'WSH'
#!/bin/sh
prefix=; input=; model=
while [ $# -gt 0 ]; do case $1 in -of) prefix=$2; shift 2;; -f) input=$2; shift 2;; -m) model=$2; shift 2;; *) shift;; esac; done
[ -f "$model" ] && [ -f "$input" ] && case $input in *.wav) ;; *) exit 3;; esac
printf ' Dobrý deň, toto je skúška.\n' > "$prefix.txt"
WSH
    chmod +x "$WORK/wbin/whisper-cli"; touch "$WORK/ggml-tiny.bin"
    print -n "RIFF" > "$WORK/wav/hlas.wav"; head -c 2000 /dev/zero >> "$WORK/wav/hlas.wav"
    print x > "$WORK/wav/hlas.txt"
    PATH="$WORK/wbin:$PATH" RSC_WHISPER_MODEL="$WORK/ggml-tiny.bin" "$BIN" --transcribe "$WORK/wav/hlas.wav" > "$WORK/tr.txt" 2>&1
    [[ -f "$WORK/wav/hlas 2.txt" && "$(cat "$WORK/wav/hlas 2.txt")" == "Dobrý deň, toto je skúška." && "$(cat "$WORK/wav/hlas.txt")" == x ]] \
        && pass "prepis reči: text vedľa súboru, existujúci .txt sa neprepíše" || { fail "prepis reči (whisper)"; sed 's/^/        /' "$WORK/tr.txt" }
    if command -v ffmpeg > /dev/null; then
        ffmpeg -nostdin -loglevel error -f lavfi -i anullsrc=r=44100:cl=stereo -t 1 "$WORK/wav/zvuk.mp3" 2> /dev/null
        PATH="$WORK/wbin:$PATH" RSC_WHISPER_MODEL="$WORK/ggml-tiny.bin" "$BIN" --transcribe "$WORK/wav/zvuk.mp3" > "$WORK/tr.txt" 2>&1
        [[ -f "$WORK/wav/zvuk.txt" ]] && pass "prepis reči: MP3 cez ffmpeg na WAV" || { fail "prepis reči: MP3 cez ffmpeg"; sed 's/^/        /' "$WORK/tr.txt" }
    else
        skip "prepis reči: MP3 cez ffmpeg (chýba ffmpeg)"
    fi
    PATH="/usr/bin:/bin" RSC_WHISPER_MODEL= "$BIN" --transcribe "$WORK/wav/hlas.wav" > "$WORK/tr.txt" 2>&1
    grep -q '"error"' "$WORK/tr.txt" && pass "prepis reči bez whisperu povie, čo nainštalovať" \
        || { fail "prepis reči bez whisperu"; sed 's/^/        /' "$WORK/tr.txt" }
    ram="$(diskutil image attach --noMount ram://131072 2> /dev/null | awk 'NR==1 {print $1}')"
    [[ "$ram" == /dev/disk* ]] && DISKS+=("$ram")
    if [[ "$ram" == /dev/disk* ]]; then
        diskutil eraseDisk ExFAT RSCWIPE MBR "$ram" > /dev/null 2>&1
        python3 -c "open('/Volumes/RSCWIPE/x.txt','w').write('TAJNE-HESLO-RSC\n'*500)" 2> /dev/null; sync
        wid="$(RSC_WIPE_TEST_IMAGES=1 "$BIN" --wipe-list | python3 -c "import json,sys; print([d['identity'] for d in json.load(sys.stdin)['devices'] if d['id']=='${ram#/dev/}'][0])" 2> /dev/null)"
        # Najprv predpoklad: bez disku v ponuke testovacieho režimu by ďalšie odmietnutia nič neoverili.
        [[ -n "$wid" && -f /Volumes/RSCWIPE/x.txt ]] && pass "vymazanie: skúšobný disk je pripravený a v testovacom režime sa ponúka" \
            || fail "vymazanie: skúšobný disk sa nepripravil alebo sa neponúka"
        "$BIN" --wipe-list > "$WORK/wipe.txt" 2>&1 && grep -q '"devices"' "$WORK/wipe.txt" && ! grep -q "${ram#/dev/}" "$WORK/wipe.txt" \
            && pass "vymazanie: obraz disku sa bez testovacieho režimu neponúkne" \
            || { fail "vymazanie: obraz disku sa bez testovacieho režimu neponúkne"; sed 's/^/        /' "$WORK/wipe.txt" }
        refuses "vymazanie: iné zariadenie (odtlačok nesedí) sa nevymaže" 1 \
            env RSC_WIPE_TEST_IMAGES=1 "$BIN" --wipe-device "${ram#/dev/}" exfat RSCWIPE zlyodtlacok
        [[ -f /Volumes/RSCWIPE/x.txt ]] && pass "vymazanie: po odmietnutí dáta ostali" || fail "vymazanie: po odmietnutí dáta ostali"
        RSC_WIPE_TEST_IMAGES=1 "$BIN" --wipe-device "${ram#/dev/}" exfat NOVY "$wid" > "$WORK/wipe.txt" 2>&1
        diskutil unmountDisk "$ram" > /dev/null 2>&1
        [[ "$(LC_ALL=C grep -a -c TAJNE-HESLO-RSC "$ram")" == 0 ]] && grep -q '"ok":true' "$WORK/wipe.txt" \
            && pass "vymazanie: staré dáta sú preč a zariadenie je naformátované" || { fail "vymazanie celého zariadenia"; sed 's/^/        /' "$WORK/wipe.txt" }
        # To isté cez rscc wipe-device (jadro appky): bez odtlačku s --yes odmietne, s veľkosťou a modelom vymaže.
        size="$(diskutil info -plist "$ram" | plutil -extract Size raw - 2> /dev/null)"
        refuses "rscc wipe-device --yes bez odtlačku sa odmietne" 3 \
            env RSC_WIPE_TEST_IMAGES=1 RSYNCCOMMANDER_ENGINE="$BIN" python3 "$ROOT/linux/rscc.py" wipe-device "${ram#/dev/}" --yes < /dev/null
        RSC_WIPE_TEST_IMAGES=1 RSYNCCOMMANDER_ENGINE="$BIN" python3 "$ROOT/linux/rscc.py" wipe-device "${ram#/dev/}" --yes \
            --expect-size "$size" --expect-model "Disk Image" --name RSCC < /dev/null > "$WORK/wipe.txt" 2>&1 \
            && diskutil list "$ram" | grep -q RSCC && pass "rscc wipe-device na macOS (cez jadro appky)" \
            || { fail "rscc wipe-device na macOS"; sed 's/^/        /' "$WORK/wipe.txt" }
        diskutil eject "$ram" > /dev/null 2>&1
        release_disk "$ram"
    else
        skip "vymazanie celého kľúča (RAM disk sa nepodarilo vytvoriť)"
    fi
    # Premenovanie zväzku (len meno): RAM disk, súbor ostane, zlý odtlačok / meno s „-“ / neplatné meno nič nezmenia.
    ram="$(diskutil image attach --noMount ram://131072 2> /dev/null | awk 'NR==1 {print $1}')"
    [[ "$ram" == /dev/disk* ]] && DISKS+=("$ram")
    if [[ "$ram" == /dev/disk* ]] && diskutil info "$ram" 2> /dev/null | grep -q "Disk Image"; then
        diskutil eraseDisk ExFAT RSCWIPE MBR "$ram" > /dev/null 2>&1
        printf 'OBSAH-PREMENOVANIE\n' > /Volumes/RSCWIPE/znacka.txt 2> /dev/null; sync
        part="${ram#/dev/}s1"
        lid="$(RSC_WIPE_TEST_IMAGES=1 "$BIN" --label-list | python3 -c "import json,sys; print([v['identity'] for v in json.load(sys.stdin)['volumes'] if v['id']=='$part'][0])" 2> /dev/null)"
        [[ -n "$lid" ]] && pass "premenovanie: skúšobný zväzok sa v testovacom režime ponúka" || fail "premenovanie: skúšobný zväzok sa neponúka"
        "$BIN" --label-list > "$WORK/label.txt" 2>&1 && grep -q '"volumes"' "$WORK/label.txt" && ! grep -q "\"$part\"" "$WORK/label.txt" \
            && pass "premenovanie: obraz disku sa bez testovacieho režimu neponúkne" \
            || { fail "premenovanie: obraz disku sa bez testovacieho režimu neponúkne"; sed 's/^/        /' "$WORK/label.txt" }
        refuses "premenovanie: zlý odtlačok sa odmietne" 1 env RSC_WIPE_TEST_IMAGES=1 "$BIN" --label-device "$part" NOVEMENO zlyodtlacok
        refuses "premenovanie: meno s „-“ sa odmietne" 1 env RSC_WIPE_TEST_IMAGES=1 "$BIN" --label-device "$part" -NOVE "$lid"
        refuses "premenovanie: neplatné meno sa odmietne" 1 env RSC_WIPE_TEST_IMAGES=1 "$BIN" --label-device "$part" 'A/B' "$lid"
        [[ "$(diskutil info "$part" | awk -F': *' '/Volume Name/ {print $2}')" == RSCWIPE ]] \
            && pass "premenovanie: zlý odtlačok, meno s „-“ a neplatné meno nič nezmenia" || fail "premenovanie: zlý odtlačok / „-“ / neplatné meno zmenili meno"
        RSC_WIPE_TEST_IMAGES=1 "$BIN" --label-device "$part" NOVEMENO "$lid" > "$WORK/label.txt" 2>&1
        [[ "$(diskutil info "$part" | awk -F': *' '/Volume Name/ {print $2}')" == NOVEMENO ]] && grep -q '"ok":true' "$WORK/label.txt" \
            && [[ "$(cat /Volumes/NOVEMENO/znacka.txt 2> /dev/null)" == OBSAH-PREMENOVANIE ]] \
            && pass "premenovanie: nové meno a súbory ostali nedotknuté" || { fail "premenovanie kľúča (RAM disk)"; sed 's/^/        /' "$WORK/label.txt" }
        diskutil eject "$ram" > /dev/null 2>&1
        release_disk "$ram"
    else
        [[ "$ram" == /dev/disk* ]] && release_disk "$ram"
        skip "premenovanie kľúča (RAM disk sa nepodarilo vytvoriť)"
    fi
fi
check "čas naplánovaných prenosov (--schedule-selftest)" "$BIN" --schedule-selftest
check "zálohy na disk (--disk-backup-selftest)" "$BIN" --disk-backup-selftest
check "zálohy na disk: pripojenie, štart a koniec behu (--disk-backup-run-selftest)" "$BIN" --disk-backup-run-selftest
check "staršie verzie po opakovanom spustení rsyncu, po páde a pri zlyhaní (versions_rerun_test.py)" python3 -I scripts/testing/versions_rerun_test.py priečinok "$BIN"
if [[ $MAC == 1 ]]; then
    # Skutočné dočasné obrazy diskov, ktoré test sám vytvorí, násilne odpojí a zmaže.
    for part in APFS ExFAT MS-DOS FULL; do
        check "zálohy na disk: vytiahnutý disk ($part)" $DISK_LIMIT python3 -I scripts/testing/disk_fault_test.py $part "$BIN"
    done
    for part in ExFAT MS-DOS; do
        check "presun súborov s diakritikou z disku $part" $DISK_LIMIT python3 -I scripts/testing/exfat_move_test.py $part "$BIN"
        check "zrkadlenie na disk $part s diakritikou a presun z neho" $DISK_LIMIT python3 -I scripts/testing/fat_mirror_test.py $part "$BIN"
        check "staršie verzie po opakovanom spustení rsyncu na disku $part" $DISK_LIMIT python3 -I scripts/testing/versions_rerun_test.py $part "$BIN"
    done
fi
check "sieťové disky (--netvolume-selftest)" "$BIN" --netvolume-selftest
[[ $MAC == 1 ]] && check "vysunutie disku so všetkými zväzkami (--eject-selftest)" "$BIN" --eject-selftest
# To isté naozaj: obraz disku s jedným a s dvoma zväzkami, vysunutý cez panel aplikácie.
if [[ $MAC == 1 ]]; then
    for names in "RSCE$$A" "RSCE$$B,RSCE$$C"; do
        first="${names%%,*}"; second="${names#*,}"
        if [[ "$names" == *,* ]]; then parts=(2 MBR ExFAT "$first" 50% ExFAT "$second" 0b); else parts=(1 MBR ExFAT "$first" 0b); fi
        ejdisk="$(diskutil image attach --noMount ram://131072 2> /dev/null | awk 'NR==1 {print $1}')"
        [[ "$ejdisk" == /dev/disk* ]] && DISKS+=("$ejdisk")
        if [[ "$ejdisk" != /dev/disk* ]] || ! diskutil partitionDisk "$ejdisk" $parts > "$WORK/eject-pane.txt" 2>&1; then
            fail "vysunutie cez panel: skúšobný disk sa nepripravil ($names)"
        elif RSC_DEV_EJECT_ALL=1 $DISK_LIMIT "$BIN" --eject-pane "/Volumes/$first" "$names" > "$WORK/eject-pane.txt" 2>&1; then
            pass "vysunutie skutočného disku cez panel ($names)"
        else
            fail "vysunutie skutočného disku cez panel ($names)"; tail -5 "$WORK/eject-pane.txt" | sed 's/^/        /'
        fi
        [[ "$ejdisk" == /dev/disk* ]] && release_disk "$ejdisk"
    done
fi
[[ $MAC == 1 ]] && check "dostupnosť servera na porte SSH (--ping-selftest)" "$BIN" --ping-selftest
check "odhad zostávajúceho času (--eta-selftest)" "$BIN" --eta-selftest
check "tipy na začiatok a Čo je nové: tips.json, rozhodovanie (linux/tips_selftest.py)" python3 "$ROOT/linux/tips_selftest.py"
check "druh balíka (AppImage, Flatpak, deb): rozpoznanie a čistenie prostredia (linux/packagekind_selftest.py)" python3 "$ROOT/linux/packagekind_selftest.py"
check "poistky aktualizácie: skúšobné premenné, architektúra, pkexec, súčet pred spustením (linux/selfupdate_selftest.py)" python3 "$ROOT/linux/selfupdate_selftest.py"
[[ $MAC == 1 ]] && check "tipy na začiatok a Čo je nové v appke macOS (--tips-selftest)" "$BIN" --tips-selftest
check "funkcie a doplnky: skupiny, stav, príkazy, skrývanie ponúk (linux/features_selftest.py)" python3 "$ROOT/linux/features_selftest.py"
[[ $MAC == 1 ]] && check "funkcie a doplnky v appke macOS: zhoda s tabuľkou nástrojov, stav, príkazy (--features-selftest)" "$BIN" --features-selftest
[[ $MAC == 1 ]] && check "okno Pomocné nástroje: karty, riadky, veľkosť, obnova (--toolswindow-selftest)" "$BIN" --toolswindow-selftest
check "panel po zmiznutí disku, východzie priečinky (--panehome-selftest)" "$BIN" --panehome-selftest
check "poistky proti strate dát: cieľ je zdroj, prázdny zdroj, presun cez ssh, zoznam z porovnania (--guard-selftest)" "$BIN" --guard-selftest
[[ $MAC == 1 ]] && check "zrkadlenie na FAT a exFAT: mená, filtre, výpis rsyncu (--fatmirror-selftest)" "$BIN" --fatmirror-selftest
check "súbory nad 4 GB a FAT32 (--fat32-selftest)" "$BIN" --fat32-selftest
[[ $MAC == 1 ]] && check "súbory nad 4 GB na disku FAT32: odmietnutie a prenos bez nich (fat32_limit_test.py)" $DISK_LIMIT python3 -I scripts/testing/fat32_limit_test.py "$BIN"
[[ $MAC == 1 ]] && check "atribúty z disku FAT32 a súbor zmenený počas prenosu s preskakovaním (fat_xattr_test.py)" $DISK_LIMIT python3 -I scripts/testing/fat_xattr_test.py "$BIN"
check "porovnanie verzií (--update-selftest)" "$BIN" --update-selftest
[[ $MAC == 1 ]] && check "pomocné nástroje: verzie, minimá, správca balíkov (--toolupdates-selftest)" "$BIN" --toolupdates-selftest
[[ $MAC == 1 ]] && check "pomocné nástroje: vlastné cesty k programom (--toolpaths-selftest)" "$BIN" --toolpaths-selftest
check "podpísaný manifest vydania s najnižšími verziami nástrojov (scripts/testing/update_manifest_test.sh)" sh "$ROOT/scripts/testing/update_manifest_test.sh"
check "týždenná kontrola pribalených súčastí (check_bundled.py --selftest)" python3 -I "$ROOT/scripts/security/check_bundled.py" --selftest
check "proti strate dát s falošným ssh: kontrola prepísania, tar+ssh, zrkadlenie zo servera (scripts/testing/ssh_copy_test.py)" $DISK_LIMIT python3 -I "$ROOT/scripts/testing/ssh_copy_test.py" "$BIN"
check "server so starým rsyncom (openrsync): voľby, odmietnutia, nič sa nevykoná (scripts/testing/old_server_test.py)" python3 -I "$ROOT/scripts/testing/old_server_test.py" "$BIN"
check "týranie s falošným ssh: viac zdrojov, vlastné parametre, cez Mac, FIFO a odkazy (scripts/testing/torture_fake.py, pevné semienko)" $DISK_LIMIT python3 -I "$ROOT/scripts/testing/torture_fake.py" "$BIN" --seed 1 --cases ${(j:,:):-{0..47}}
check "výpis servera bez rsyncu (--shell-list-selftest)" "$BIN" --shell-list-selftest
check "preklady bez duplikátov (translations_test.py)" python3 -I "$ROOT/scripts/testing/translations_test.py"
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
check "zvukové stopy a titulky v MKV: parsovanie, príkazy, mená, zrušenie (--mkv-selftest)" "$BIN" --mkv-selftest
check "rýchle akcie s PDF: strany, otočenie, heslo, zmenšenie (--pdf-selftest)" "$BIN" --pdf-selftest
[[ $MAC == 1 ]] && check "prepísať a zmazať (--shred-selftest)" "$BIN" --shred-selftest
# --trash musí odmietnuť prázdnu, relatívnu a zakázanú cestu (domovský priečinok) – nikdy nič nepresunie.
[[ $MAC == 1 ]] && refuses "--trash odmietne prázdnu cestu" 1 "$BIN" --trash ""
[[ $MAC == 1 ]] && refuses "--trash odmietne relatívnu cestu" 1 "$BIN" --trash relative/path
[[ $MAC == 1 ]] && refuses "--trash odmietne domovský priečinok" 1 "$BIN" --trash "$HOME"
check "panel sa obnoví sám pri zmene v priečinku (--watch-selftest)" "$BIN" --watch-selftest
[[ $MAC == 1 ]] && check "mazanie na pozadí: okno priebehu, Zastaviť, otázka po neúspechu, duplicity (--delete-selftest)" "$BIN" --delete-selftest
check "informácie o súbore: práva, Quick Look, ffprobe, počítanie priečinka (--info-selftest)" "$BIN" --info-selftest
check "posielanie do TV: klient JSON riadkov proti falošnému motoru, nepriateľské riadky, zabitie podprocesu, výber a snímky (--cast-selftest)" "$BIN" --cast-selftest
check "preklad súborov v appke: udalosti, mená, zhoda s jadrom, fronta, Stop, skutočný rscc translate-serve (--translate-selftest)" "$BIN" --translate-selftest
check "cloudové úložisko v appke: adresy cloud://, udalosti, odmietnutia, fronta a Stop, skutočný rscc cloud-serve a rclone (--cloud-selftest)" "$BIN" --cloud-selftest
check "prepis reči v appke: udalosti, voľby, zhoda s jadrom, skutočný rscc transcribe-serve s falošným whisper-cli, fronta, Stop, Pokračovať (--transcribe-selftest)" "$BIN" --transcribe-selftest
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

# Prenosy prejdú s predvoleným rsyncom aj s pribaleným (Mac bez Homebrew). openrsync od Applu appka nepoužíva.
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
if (( MAC )); then
    transfers "pribalený rsync" -forceBundledRsync YES
fi

"$BIN" --list "$WORK/dst" > "$WORK/list.txt" 2>&1
grep -q "^d .*presun$" "$WORK/list.txt" && pass "výpis priečinka" || { fail "výpis priečinka"; sed 's/^/        /' "$WORK/list.txt" }

# Dlhý zoznam zdrojov ide vo Windowse cez súbor (--sources-file, cesty ukončené NUL): musí sa správať ako argumenty.
make_source
sources_list() { local f="$WORK/rsc-sources-$1.lst"; shift; printf '%s\0' "$@" > "$f"; print -r -- "$f" }
list=$(sources_list copy "$WORK/src/súbor č. 1.txt" "$WORK/src/priečinok s medzerou" "$WORK/src/.skrytý")
check "zoznam zdrojov zo súboru: kopírovanie" "$BIN" --headless copy "$WORK/listed" --sources-file "$list"
[[ -f "$WORK/listed/súbor č. 1.txt" && -f "$WORK/listed/.skrytý" && -f "$WORK/listed/priečinok s medzerou/b.txt" && ! -e "$list" ]] \
    && pass "zoznam zdrojov zo súboru: všetko prenesené, zoznam zmazaný" || fail "zoznam zdrojov zo súboru: všetko prenesené, zoznam zmazaný"
list=$(sources_list check "$WORK/src/súbor č. 1.txt")
"$BIN" --overwrite-check "$WORK/listed" --sources-file "$list" > "$WORK/overwrite.txt" 2>&1
grep -q "^new=0 conflicts=0 other=0$" "$WORK/overwrite.txt" && pass "zoznam zdrojov zo súboru: kontrola prepísania" \
    || { fail "zoznam zdrojov zo súboru: kontrola prepísania"; sed 's/^/        /' "$WORK/overwrite.txt" }
# Useknutý zoznam (bez záverečnej NUL): nesmie sa preniesť ani zmazať nič.
printf '%s\0%s' "$WORK/src/súbor č. 1.txt" "$WORK/src/data" > "$WORK/rsc-sources-bad.lst"
"$BIN" --headless move "$WORK/truncated" --sources-file "$WORK/rsc-sources-bad.lst" > "$WORK/out.txt" 2>&1
[[ $? == 2 && ! -e "$WORK/truncated" && -f "$WORK/src/súbor č. 1.txt" ]] && pass "zoznam zdrojov zo súboru: useknutý nič neprenesie" \
    || fail "zoznam zdrojov zo súboru: useknutý nič neprenesie"
list=$(sources_list move "$WORK/src/súbor č. 1.txt" "$WORK/src/priečinok s medzerou")
check "zoznam zdrojov zo súboru: presun" "$BIN" --headless move "$WORK/moved" --sources-file "$list"
[[ ! -e "$WORK/src/súbor č. 1.txt" && ! -e "$WORK/src/priečinok s medzerou" && -f "$WORK/src/.skrytý" && -f "$WORK/moved/súbor č. 1.txt" ]] \
    && pass "zoznam zdrojov zo súboru: presun odstránil len zoznamované" || fail "zoznam zdrojov zo súboru: presun odstránil len zoznamované"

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
    skip "7-Zip (nie je nainštalovaný)"
fi
[[ -f "$WORK/src/data.bin" ]] || fail "obyčajný súbor nie je archív: chýba skúšobný súbor"
refuses "obyčajný súbor nie je archív" 1 "$BIN" --archive-list "$WORK/src/data.bin"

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
# Voľné miesto na serveri cez falošné ssh a skutočné df; cesta s medzerou, úvodzovkou, $() a novým riadkom.
mkdir -p "$WORK/remote/free dir's \$(touch $WORK/pwn)
riadok"
free=$("$BIN" --remote-free "srv:$WORK/remote/free dir's \$(touch $WORK/pwn)
riadok")
check "voľné miesto cez ssh: číslo" test "${free:-0}" -gt 0
check "voľné miesto cez ssh: cesta sa nevykonala" test ! -e "$WORK/pwn"
refuses "voľné miesto: chýbajúci priečinok nič nevráti" 1 "$BIN" --remote-free "srv:$WORK/remote/neexistuje"
check "cez SSH: obsah sedí" diff -r -x .DS_Store "$WORK/src/priečinok s medzerou" "$WORK/remote/up/priečinok s medzerou"
check "cez SSH: bez .DS_Store" test ! -e "$WORK/remote/up/priečinok s medzerou/.DS_Store"
check "cez SSH: len obsah priečinka" "$BIN" --headless copy "srv:$WORK/remote/obsah" "$WORK/src/priečinok s medzerou" --contents --via-ssh
check "cez SSH: obsah bez priečinka" test -f "$WORK/remote/obsah/b.txt"
check "cez SSH: presun zo servera" "$BIN" --headless move "$WORK/down" "srv:$WORK/remote/up/súbor č. 1.txt" --via-ssh
mkdir -p "$WORK/remote/pomlcka"; print x > "$WORK/remote/pomlcka/--checkpoint=1"
check "cez SSH: názov s pomlčkou nie je prepínač" "$BIN" --headless copy "$WORK/down3" "srv:$WORK/remote/pomlcka/--checkpoint=1" --via-ssh
check "cez SSH: súbor s pomlčkou prišiel" test -f "$WORK/down3/--checkpoint=1"
check "cez SSH: presun zmazal zdroj" test -f "$WORK/down/súbor č. 1.txt" -a ! -e "$WORK/remote/up/súbor č. 1.txt"
refuses "cez SSH: chýbajúci zdroj je chyba" 1 "$BIN" --headless copy "$WORK/down2" "srv:$WORK/remote/nie je" --via-ssh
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

# Prenos server → server: rsync beží na „serveri A“ a posiela na „server B“. Oba servery sú tu lokálne:
# falošné ssh spustí príkaz s vlastným domovským priečinkom (home-a, home-b) a vnorené ssh z rsync -e na A
# (pripnutý known_hosts, kľúč appky) overí kľúč hostiteľa a authorized_keys tak, ako by to urobil sshd.
check "prenos server → server: vlastné testy (--pair-selftest)" "$BIN" --pair-selftest
PT="$WORK/pair"
mkdir -p "$PT/bin" "$PT/home-a/.ssh" "$PT/home-b/.ssh" "$PT/home-x" "$PT/hostkey" "$PT/tmp" "$PT/relay" "$PT/cwd"
RSYNC_FOR_A=""
# Bez Homebrew (CI) hrá server pribalený rsync appky: so starým openrsync od Applu sa zrkadlenie a presun odmietajú.
for candidate in /opt/homebrew/bin/rsync /usr/local/bin/rsync "$ROOT/build/mac-rsync/rsync" /usr/bin/rsync; do
    # Bez rúry do grep -q: s pipefail by skorý koniec grepu (SIGPIPE) vyzeral ako „nevyhovuje“.
    [[ -x $candidate && "$("$candidate" --version 2>/dev/null)" == *"rsync  version 3."[1-9]* ]] && { RSYNC_FOR_A=$candidate; break }
done
[[ -z $RSYNC_FOR_A ]] && RSYNC_FOR_A="$(command -v rsync)"
print "info  server v teste priameho prenosu: $RSYNC_FOR_A"
ln -sf "$RSYNC_FOR_A" "$PT/bin/rsync"
cat > "$PT/bin/du" <<'SH'
#!/bin/sh
# Pri prenose cez Mac: „obrovský“ zdroj, aby sa overila kontrola voľného miesta.
if [ -e "$RSC_TEST_PT/bigdu" ]; then printf '99999999999\t.\n'; exit 0; fi
exec /usr/bin/du "$@"
SH
cat > "$PT/bin/ssh" <<'SH'
#!/bin/sh
# Vnorené ssh na „serveri A“ (z rsync -e a zo skúšky spojenia): server B je lokálny.
echo "$*" >> "$RSC_TEST_PT/nested.log"
kh=; key=
while [ $# -gt 0 ]; do
  case $1 in
    -o) case $2 in UserKnownHostsFile=*) kh=${2#*=};; esac; shift 2;;
    -i) key=$2; shift 2;;
    -p|-l|-F|-b|-c|-m|-w|-E|-S|-J|-L|-R|-D|-W|-I|-O|-B) shift 2;;
    --) shift; break;;
    -*) shift;;
    *) break;;
  esac
done
host=${1#*@}; shift
if [ -e "$RSC_TEST_PT/down-$host" ]; then echo "ssh: connect to host $host port 22: Connection timed out" >&2; exit 255; fi
pub=$(cut -d' ' -f1,2 "$RSC_TEST_PT/hostkey/$host.pub" 2>/dev/null)
type=${pub% *}; blob=${pub#* }
if [ -z "$kh" ] || ! grep -qF "rsc-b $type $blob" "$kh" 2>/dev/null; then
  echo "Host key verification failed." >&2; exit 255
fi
home=$RSC_TEST_PT/home-b
if [ ! -e "$RSC_TEST_PT/open-$host" ]; then
  ok=0
  if [ -n "$key" ]; then
    k=$(echo "$key" | sed "s|^~|$HOME|")
    b64=$(cut -d' ' -f2 "$k.pub" 2>/dev/null)
    [ -n "$b64" ] && grep -qF "$b64" "$home/.ssh/authorized_keys" 2>/dev/null && ok=1
  fi
  if [ $ok = 0 ]; then echo "tester@$host: Permission denied (publickey)." >&2; exit 255; fi
fi
HOME=$home exec /bin/sh -c "$*"
SH
cat > "$PT/ssh-outer" <<'SH'
#!/bin/sh
# Ssh z appky: -G (údaje o serveri) alebo príkaz na „serveri“ (aj z rsync -e bez „--“).
g=0
while [ $# -gt 0 ]; do
  case $1 in
    -G) g=1; shift;;
    -p|-o|-i|-l|-F|-S) shift 2;;
    --) shift; break;;
    -*) shift;;
    *) break;;
  esac
done
host=${1#*@}; shift
if [ $g = 1 ]; then
  name=$(echo "$host" | tr 'A-Z' 'a-z')
  hn=$name.test; [ "$name" = pb2 ] && hn=pb.test
  printf 'hostname %s\nuser tester\nport 22\n' "$hn"
  [ "$host" = pP ] && echo "proxyjump jump.test"
  exit 0
fi
case $host in
  pA) home=$RSC_TEST_PT/home-a; PATHX="$RSC_TEST_PT/bin:$PATH"; [ -e "$RSC_TEST_PT/norsync" ] && PATHX="$RSC_TEST_PT/minbin";;
  pB|pB2|pU|pW|pD) home=$RSC_TEST_PT/home-b; PATHX="$RSC_TEST_PT/bin:$PATH";;
  *) home=$RSC_TEST_PT/home-x; PATHX="$RSC_TEST_PT/bin:$PATH";;
esac
# Prvé pripojenie k novému serveru: ssh by si kľúč zapamätalo do known_hosts (ako po potvrdení otázky).
if [ "$host" = pU ] && [ -e "$RSC_TEST_PT/learn" ] && ! grep -q '^pu.test ' "$RSC_KNOWN_HOSTS" 2>/dev/null; then
  echo "pu.test $(cut -d' ' -f1,2 "$RSC_TEST_PT/hostkey/pu.test.pub")" >> "$RSC_KNOWN_HOSTS"
fi
# Ako skutočné sshd: príkaz na „serveri“ nie je potomkom ssh, zrušenie ho nezabije signálom – dozvie sa len o konci vstupu.
if [ "$host" = pA ] && [ -e "$RSC_TEST_PT/detach" ]; then
  d=$(mktemp -d "$RSC_TEST_PT/fifo.XXXXXX"); mkfifo "$d/in" "$d/out" "$d/err"
  ( HOME=$home PATH="$PATHX" TMPDIR="$RSC_TEST_PT/tmp" /bin/sh -c "$*" < "$d/in" > "$d/out" 2> "$d/err" & )
  cat < "$d/err" >&2 &
  cat < "$d/out" &
  exec cat > "$d/in"
fi
HOME=$home PATH="$PATHX" TMPDIR="$RSC_TEST_PT/tmp" exec /bin/sh -c "$*"
SH
chmod +x "$PT/bin/du" "$PT/bin/ssh" "$PT/ssh-outer"
mkdir -p "$PT/minbin"
for tool in sh mktemp head tail wc grep rm cat du sed tr mkdir touch cut kill base64; do ln -sf "$(command -v $tool)" "$PT/minbin/$tool"; done
ln -sf "$PT/bin/ssh" "$PT/minbin/ssh"
# Kľúče hostiteľov: pb.test sedí s known_hosts, pw.test má v known_hosts iný kľúč, pu.test v known_hosts nie je.
for h in pb pw pu pd; do ssh-keygen -q -t ed25519 -N '' -C "host $h" -f "$PT/hostkey/$h.test" > /dev/null; done
ssh-keygen -q -t ed25519 -N '' -C other -f "$PT/other" > /dev/null
{ print "pb.test $(cut -d' ' -f1,2 "$PT/hostkey/pb.test.pub")"
  print "pw.test $(cut -d' ' -f1,2 "$PT/other.pub")"
  print "pd.test $(cut -d' ' -f1,2 "$PT/hostkey/pd.test.pub")"; } > "$PT/known_hosts"
export RSC_TEST_PT="$PT" RSC_KNOWN_HOSTS="$PT/known_hosts" RSC_SSH_TOOL="$PT/ssh-outer" RSC_RELAY_ROOT="$PT/relay"
pair_json() { "$BIN" "$@" 2> /dev/null }
pair_result() { pair_json --pair-check "$1:/x" "$2:/y" | python3 -c 'import json,sys; print(json.loads(sys.stdin.readline())["result"])' 2> /dev/null }
expect_result() {
    local name="$1" want="$2" got; shift 2
    got="$(pair_result "$@")"
    [[ "$got" == "$want" ]] && pass "$name" || fail "$name (dostal som „$got“, čakal „$want“)"
}
if command -v python3 > /dev/null && command -v ssh-keygen > /dev/null; then
    touch "$PT/open-pb.test" "$PT/open-pw.test" "$PT/open-pu.test" "$PT/open-pd.test"
    rm -f "$PT/open-pb.test"
    expect_result "dvojica: B bez kľúča od A → auth" auth pA pB
    expect_result "dvojica: zlý kľúč hostiteľa → hostKey" hostKey pA pW
    expect_result "dvojica: B ešte nepoznáme (nič sa neprijme naslepo) → hostKey" hostKey pA pU
    touch "$PT/learn"
    expect_result "dvojica: B sa najprv overí z Macu, potom ide" ok pA pU
    rm -f "$PT/learn"
    touch "$PT/down-pd.test"
    expect_result "dvojica: A sa k B nedostane → unreachable" unreachable pA pD
    rm -f "$PT/down-pd.test"
    expect_result "dvojica: B cez skok → proxy" proxy pA pP
    expect_result "dvojica: ten istý server → sameHost" sameHost pB pB2
    expect_result "dvojica: rovnaký názov → sameHost" sameHost pA pA
    touch "$PT/norsync"
    expect_result "dvojica: na A chýba rsync → noRsync" noRsync pA pU
    rm -f "$PT/norsync"

    # Nastavenie prístupu: kľúč na A, riadok raz na B (aj keď authorized_keys nekončí novým riadkom).
    printf 'ssh-rsa PREDCHADZAJUCI-KLUC' > "$PT/home-b/.ssh/authorized_keys"
    out1="$(pair_json --pair-setup pA:/x pB:/y)"
    out2="$(pair_json --pair-setup pA:/x pB:/y)"
    id="$("$BIN" --pair-selftest > /dev/null; ls "$PT/home-a/.ssh" | grep -o 'rsync-commander-[0-9a-f]*' | head -1)"
    [[ "$out1" == *'"result":"ok"'* && "$out2" == *'"result":"ok"'* && "$out1" == *'"appKey":true'* ]] \
        && pass "nastavenie prístupu: po ňom je dvojica ok" || fail "nastavenie prístupu: po ňom je dvojica ok ($out1 | $out2)"
    [[ -n "$id" && -f "$PT/home-a/.ssh/$id" && -f "$PT/home-a/.ssh/$id.pub" ]] \
        && pass "nastavenie prístupu: kľúč vznikol na A" || fail "nastavenie prístupu: kľúč vznikol na A"
    [[ "$(grep -c rsync-commander "$PT/home-b/.ssh/authorized_keys")" == 1 && "$(grep -c PREDCHADZAJUCI "$PT/home-b/.ssh/authorized_keys")" == 1 \
        && "$(grep -c '^restrict ssh-ed25519 ' "$PT/home-b/.ssh/authorized_keys")" == 1 ]] \
        && pass "nastavenie prístupu: riadok na B je raz (po dvoch spusteniach) a starý kľúč ostal" \
        || { fail "nastavenie prístupu: riadok na B je raz"; sed 's/^/        /' "$PT/home-b/.ssh/authorized_keys" }

    # Priamy prenos A → B.
    rm -rf "$PT/a" "$PT/b"; mkdir -p "$PT/a/src/dir with space" "$PT/b"
    cd "$PT/a/src"
    print one > "a b.txt"; print two > "q'uote.txt"; print three > '$(touch PWN).txt'; print four > $'new\nline.txt'
    print five > "-dash.txt"; print six > "dir with space/f.txt"; print skip > "zahodit.skip"; head -c 300000 /dev/urandom > big.bin
    cd "$ROOT"
    pairjob() { (cd "$PT/cwd" && "$BIN" --headless "$@") }
    pairjob copy "pB:$PT/b/copy" "pA:$PT/a/src" --contents --excludes '*.skip' > "$WORK/pair-out.txt" 2>&1
    check "priamo A → B: kopírovanie (názvy s medzerou, apostrofom, \$(…), novým riadkom, pomlčkou)" diff -r -x '*.skip' "$PT/a/src" "$PT/b/copy"
    [[ ! -e "$PT/b/copy/zahodit.skip" ]] && pass "priamo A → B: vynechanie podľa vzoru" || fail "priamo A → B: vynechanie podľa vzoru"
    [[ ! -e "$PT/cwd/PWN" ]] && pass "priamo A → B: názov s \$(…) sa nevykonal" || fail "priamo A → B: názov s \$(…) sa nevykonal"
    [[ -z "$(ls "$PT/tmp")" ]] && pass "priamo A → B: na A nezostali dočasné súbory" || fail "priamo A → B: na A nezostali dočasné súbory ($(ls "$PT/tmp"))"
    grep -q "StrictHostKeyChecking=yes" "$PT/nested.log" && ! grep -qE "StrictHostKeyChecking=no|accept-new" "$PT/nested.log" \
        && pass "priamo A → B: kontrola kľúča hostiteľa je vždy zapnutá" || fail "priamo A → B: kontrola kľúča hostiteľa je vždy zapnutá"
    grep -q "rsync-commander-" "$PT/nested.log" && pass "priamo A → B: použije sa kľúč appky" || fail "priamo A → B: použije sa kľúč appky"
    pairjob copy "pB:$PT/b/dir" "pA:$PT/a/src/dir with space" "pA:$PT/a/src/-dash.txt" > "$WORK/pair-out.txt" 2>&1
    [[ -f "$PT/b/dir/dir with space/f.txt" && -f "$PT/b/dir/-dash.txt" ]] && pass "priamo A → B: dva zdroje, priečinok aj súbor s pomlčkou" \
        || { fail "priamo A → B: dva zdroje"; sed 's/^/        /' "$WORK/pair-out.txt" }
    mkdir -p "$PT/b/chk/dir with space"; print iné > "$PT/b/chk/a b.txt"
    (cd "$PT/cwd" && "$BIN" --overwrite-check "pB:$PT/b/chk" "pA:$PT/a/src" --contents) > "$WORK/pair-out.txt" 2>&1
    grep -q "^new=[0-9]* conflicts=1 " "$WORK/pair-out.txt" && pass "priamo A → B: kontrola pred prepísaním beží na A" \
        || { fail "priamo A → B: kontrola pred prepísaním beží na A"; sed 's/^/        /' "$WORK/pair-out.txt" }
    refuses "priamo A → B: cesta s pomlčkou na začiatku sa odmietne" 1 pairjob copy "pB:$PT/b/x" "pA:-x"
    refuses "priamo A → B: ten istý server sa odmietne" 1 pairjob copy "pA:$PT/b/x" "pA:$PT/a/src"
    check "priamo A → B: beh nanečisto" pairjob copy "pB:$PT/b/dry" "pA:$PT/a/src" --contents --dry-run
    [[ ! -e "$PT/b/dry/big.bin" ]] && pass "priamo A → B: nanečisto nič nezapíše" || fail "priamo A → B: nanečisto nič nezapíše"
    pairjob copy "pB:$PT/b/bw" "pA:$PT/a/src/big.bin" --bw 50 > /dev/null 2>&1
    cmp -s "$PT/a/src/big.bin" "$PT/b/bw/big.bin" && pass "priamo A → B: limit rýchlosti" || fail "priamo A → B: limit rýchlosti"
    # Zoznam súborov a zoznam vynechaných idú na A cez vstup ssh.
    printf 'a b.txt\ndir with space/f.txt\n' > "$WORK/pair-files.txt"
    pairjob copy "pB:$PT/b/ff" "pA:$PT/a/src" --contents --files-from "$WORK/pair-files.txt" > "$WORK/pair-out.txt" 2>&1
    [[ -f "$PT/b/ff/a b.txt" && -f "$PT/b/ff/dir with space/f.txt" && ! -e "$PT/b/ff/big.bin" ]] \
        && pass "priamo A → B: zoznam súborov (--files-from) cez vstup" || { fail "priamo A → B: zoznam súborov"; sed 's/^/        /' "$WORK/pair-out.txt" }
    printf '/big.bin\n/q'"'"'uote.txt\n' > "$WORK/pair-skip.txt"
    pairjob copy "pB:$PT/b/sk" "pA:$PT/a/src" --contents --skip-list "$WORK/pair-skip.txt" > "$WORK/pair-out.txt" 2>&1
    [[ -f "$PT/b/sk/a b.txt" && ! -e "$PT/b/sk/big.bin" && ! -e "$PT/b/sk/q'uote.txt" ]] \
        && pass "priamo A → B: zoznam vynechaných (--skip-list) cez vstup" || { fail "priamo A → B: zoznam vynechaných"; sed 's/^/        /' "$WORK/pair-out.txt" }
    [[ -z "$(ls "$PT/tmp")" ]] && pass "priamo A → B: zoznamy na A sa zmazali" || fail "priamo A → B: zoznamy na A sa zmazali"

    # Zrkadlenie: v cieli navyše nič nezostane. Overenie: rozdiel v obsahu sa nahlási.
    mkdir -p "$PT/b/mir"; print extra > "$PT/b/mir/navyse.txt"
    pairjob mirror "pB:$PT/b/mir" "pA:$PT/a/src" --contents --excludes '*.skip' > /dev/null 2>&1
    [[ ! -e "$PT/b/mir/navyse.txt" && -f "$PT/b/mir/a b.txt" ]] && pass "priamo A → B: zrkadlenie zmaže navyše" || fail "priamo A → B: zrkadlenie zmaže navyše"
    pairjob verify "pB:$PT/b/mir" "pA:$PT/a/src" --contents --excludes '*.skip' --json > "$WORK/pair-out.txt" 2>&1
    grep -q '"differences":\[\]' "$WORK/pair-out.txt" && pass "priamo A → B: overenie bez rozdielu" || { fail "priamo A → B: overenie bez rozdielu"; sed 's/^/        /' "$WORK/pair-out.txt" | tail -3 }
    print AAAA > "$PT/b/mir/a b.txt"
    pairjob verify "pB:$PT/b/mir" "pA:$PT/a/src" --contents --excludes '*.skip' --json > "$WORK/pair-out.txt" 2>&1
    grep -q '"differences":\["' "$WORK/pair-out.txt" && pass "priamo A → B: overenie s rozdielom ho nahlási" || { fail "priamo A → B: overenie s rozdielom"; sed 's/^/        /' "$WORK/pair-out.txt" | tail -3 }

    # Presun: zdroj na A zmizne až po overení na B; pri zlyhaní ostane.
    rm -rf "$PT/a/mv" "$PT/b/mv"; mkdir -p "$PT/a/mv/sub/prazdny" "$PT/b"; print data > "$PT/a/mv/sub/f.txt"; print d2 > "$PT/a/mv/g h.txt"
    pairjob move "pB:$PT/b/mv" "pA:$PT/a/mv" --json > "$WORK/pair-out.txt" 2>&1
    [[ -f "$PT/b/mv/mv/sub/f.txt" && -f "$PT/b/mv/mv/g h.txt" && ! -e "$PT/a/mv" ]] \
        && pass "priamo A → B: presun (zdroj a prázdne priečinky na A zmizli)" || { fail "priamo A → B: presun"; ls -R "$PT/a" | sed 's/^/        /'; tail -3 "$WORK/pair-out.txt" | sed 's/^/        /' }
    logfile="$(sed -n 's/.*"log":"\([^"]*\)".*/\1/p' "$WORK/pair-out.txt" | tail -1 | sed 's|\\/|/|g')"
    [[ -f "$logfile" ]] && [[ "$(grep -n '^=== ' "$logfile" | sed 's/^[0-9]*://' | tr '\n' ' ')" == *("Prenos"|"Transfer")*("Overovanie"|"Verifying")*("Mazanie zdroja"|"Removing source")*("Upratovanie"|"Cleaning up")* ]] \
        && pass "priamo A → B: poradie presunu prenos, overenie, mazanie, upratovanie" \
        || { fail "priamo A → B: poradie presunu ($logfile)"; grep -a '^=== ' "$logfile" 2>&1 | sed 's/^/        /' }
    # root (CI v kontajneri) práva priečinka ignoruje – tam sa zlyhanie zápisu nedá navodiť.
    if [[ $EUID -ne 0 ]]; then
    mkdir -p "$PT/a/mv2" "$PT/b/ro"; print data > "$PT/a/mv2/f.txt"; chmod 555 "$PT/b/ro"
    refuses "priamo A → B: presun do cieľa bez práva zápisu zlyhá" 1 pairjob move "pB:$PT/b/ro" "pA:$PT/a/mv2"
    [[ -f "$PT/a/mv2/f.txt" ]] && pass "priamo A → B: pri zlyhaní zdroj na A ostane" || fail "priamo A → B: pri zlyhaní zdroj na A ostane"
    chmod 755 "$PT/b/ro"
    else skip "priamo A → B: presun do cieľa bez práva zápisu (beží pod rootom)"
    fi

    # Zrušenie: ssh sa ukončí, na A nezostane rsync ani dočasný súbor.
    mkdir -p "$PT/a/slow"; head -c 20000000 /dev/urandom > "$PT/a/slow/big.bin"
    # Pozastavenie: rsync na A sa naozaj zastaví (stav T), po pokračovaní beží ďalej.
    touch "$PT/detach"
    pstate() { ps -o stat= -p "$(pgrep -f "^rsync -a.*pausemarker" | head -1)" 2> /dev/null | cut -c1 }
    ( sleep 3; print pause; sleep 2; pstate > "$WORK/pstate1"; print pause; sleep 2; pstate > "$WORK/pstate2"; print cancel ) \
        | pairjob copy "pB:$PT/b/pausemarker" "pA:$PT/a/slow" --bw 0.2 --control > /dev/null 2>&1
    [[ "$(cat "$WORK/pstate1")" == T && "$(cat "$WORK/pstate2")" != T && -n "$(cat "$WORK/pstate2")" ]] \
        && pass "pozastavenie priameho prenosu zastaví rsync na A a pokračovanie ho pustí" \
        || fail "pozastavenie priameho prenosu (stav po pauze „$(cat "$WORK/pstate1")“, po pokračovaní „$(cat "$WORK/pstate2")“)"
    sleep 2; pkill -f pausemarker
    rm -f "$WORK/before-cancel"
    ( sleep 3; pgrep -f "^rsync -a.*cancelmarker" > "$WORK/before-cancel"; print cancel ) \
        | pairjob copy "pB:$PT/b/cancelmarker" "pA:$PT/a/slow" --bw 0.2 --control > "$WORK/pair-out.txt" 2>&1
    cancelled=$?
    sleep 2
    if [[ ! -s "$WORK/before-cancel" || $cancelled != 1 ]]; then
        fail "zrušenie priameho prenosu: rsync pred zrušením nebežal alebo prenos skončil inak (kód $cancelled)"; sed 's/^/        /' "$WORK/pair-out.txt" | tail -5
        pkill -f cancelmarker
    elif pgrep -f cancelmarker > /dev/null; then fail "zrušenie priameho prenosu: na A ostal bežať rsync"; pkill -f cancelmarker
    else pass "zrušenie priameho prenosu: na A nezostal bežať rsync"; fi
    rm -f "$PT/detach"; rm -rf "$PT"/fifo.*
    [[ -z "$(ls "$PT/tmp")" ]] && pass "zrušenie priameho prenosu: na A nezostali dočasné súbory" || fail "zrušenie priameho prenosu: na A nezostali dočasné súbory"

    # Priamy prenos po zlyhaní kontroly sa nespustí a nahlási výsledok.
    pairjob copy "pW:$PT/b/zly" "pA:$PT/a/src" --json > "$WORK/pair-out.txt" 2>&1
    grep -q '"pairResult":"hostKey"' "$WORK/pair-out.txt" && [[ ! -e "$PT/b/zly" ]] \
        && pass "priamy prenos sa pri zlom kľúči hostiteľa nespustí (pairResult)" || fail "priamy prenos sa pri zlom kľúči hostiteľa nespustí"

    # Prenos cez Mac: A → dočasný priečinok na Macu → B.
    rm -rf "$PT/b/rl"; mkdir -p "$PT/b/rl"
    pairjob copy "pB:$PT/b/rl" "pA:$PT/a/src" --via-mac --contents --excludes '*.skip' > "$WORK/pair-out.txt" 2>&1
    check "cez Mac: kopírovanie" diff -r -x '*.skip' "$PT/a/src" "$PT/b/rl"
    [[ -z "$(ls "$PT/relay")" ]] && pass "cez Mac: dočasný priečinok sa zmazal" || fail "cez Mac: dočasný priečinok sa zmazal ($(ls "$PT/relay"))"
    [[ "$(stat -c %a "$PT/relay" 2>/dev/null || stat -f %Lp "$PT/relay")" == 700 ]] && pass "cez Mac: koreň dočasných kópií má práva 0700" || fail "cez Mac: koreň dočasných kópií má práva 0700"
    mkdir -p "$PT/b/rl2/src" ; print extra > "$PT/b/rl2/src/navyse.txt"; print iny > "$PT/b/rl2/iny.txt"
    pairjob mirror "pB:$PT/b/rl2" "pA:$PT/a/src" --via-mac --excludes '*.skip' > "$WORK/pair-out.txt" 2>&1
    [[ ! -e "$PT/b/rl2/src/navyse.txt" && -f "$PT/b/rl2/iny.txt" && -f "$PT/b/rl2/src/a b.txt" ]] \
        && pass "cez Mac: zrkadlenie maže len v prenesenom priečinku" || { fail "cez Mac: zrkadlenie"; sed 's/^/        /' "$WORK/pair-out.txt" | tail -5 }
    rm -rf "$PT/a/rmv" "$PT/b/rmv"; mkdir -p "$PT/a/rmv/sub" "$PT/b/rmv"; print data > "$PT/a/rmv/sub/f.txt"
    pairjob move "pB:$PT/b/rmv" "pA:$PT/a/rmv" --via-mac > "$WORK/pair-out.txt" 2>&1
    [[ -f "$PT/b/rmv/rmv/sub/f.txt" && ! -e "$PT/a/rmv" && -z "$(ls "$PT/relay")" ]] \
        && pass "cez Mac: presun (zdroj na A zmazaný až po B, dočasný priečinok preč)" || { fail "cez Mac: presun"; ls -R "$PT/a/rmv" 2> /dev/null | sed 's/^/        /'; sed 's/^/        /' "$WORK/pair-out.txt" | tail -5 }
    if [[ $EUID -ne 0 ]]; then
    mkdir -p "$PT/a/rmv2" "$PT/b/ro2"; print data > "$PT/a/rmv2/f.txt"; chmod 555 "$PT/b/ro2"
    refuses "cez Mac: presun do cieľa bez práva zápisu zlyhá" 1 pairjob move "pB:$PT/b/ro2" "pA:$PT/a/rmv2" --via-mac
    [[ -f "$PT/a/rmv2/f.txt" && -z "$(ls "$PT/relay")" ]] && pass "cez Mac: pri zlyhaní zdroj ostane a dočasný priečinok sa zmaže" || fail "cez Mac: pri zlyhaní zdroj ostane a dočasný priečinok sa zmaže"
    chmod 755 "$PT/b/ro2"
    else skip "cez Mac: presun do cieľa bez práva zápisu (beží pod rootom)"
    fi
    touch "$PT/bigdu"
    refuses "cez Mac: nedostatok miesta sa odmietne" 1 pairjob copy "pB:$PT/b/big" "pA:$PT/a/src" --via-mac
    [[ -z "$(ls "$PT/relay")" && ! -e "$PT/b/big" ]] && pass "cez Mac: pri nedostatku miesta nič nevznikne" || fail "cez Mac: pri nedostatku miesta nič nevznikne"
    rm -f "$PT/bigdu"
    mkdir -p "$PT/a/slow2"; head -c 20000000 /dev/urandom > "$PT/a/slow2/big.bin"
    rm -f "$WORK/before-cancel"
    ( sleep 3; ls "$PT/relay" > "$WORK/before-cancel"; print cancel ) \
        | pairjob copy "pB:$PT/b/relaycancel" "pA:$PT/a/slow2" --via-mac --bw 0.2 --control > "$WORK/pair-out.txt" 2>&1
    cancelled=$?
    sleep 1
    [[ -s "$WORK/before-cancel" && $cancelled == 1 ]] && pass "cez Mac: prenos sa zrušil počas sťahovania" \
        || { fail "cez Mac: pred zrušením nebol dočasný priečinok alebo prenos skončil inak (kód $cancelled)"; sed 's/^/        /' "$WORK/pair-out.txt" | tail -5 }
    [[ -z "$(ls "$PT/relay")" ]] && pass "cez Mac: po zrušení sa dočasný priečinok zmaže" || fail "cez Mac: po zrušení sa dočasný priečinok zmaže"
    pkill -f relaycancel 2> /dev/null
    # Priečinok bez práv zo servera A nezostane v dočasných kópiách; staré cudzie priečinky (nie UUID) sa nemažú.
    mkdir -p "$PT/a/locked/zamknute" "$PT/relay/cudzi"; print x > "$PT/a/locked/zamknute/f.txt"; chmod 000 "$PT/a/locked/zamknute"
    touch -t 202001010000 "$PT/relay/cudzi"
    keep=$PT/relay/0D1F2E3C-0000-4000-8000-000000000001; stale=$PT/relay/0D1F2E3C-0000-4000-8000-000000000002
    mkdir -p "$keep" "$stale"; touch "$keep/KEEP-only-copy"; touch -t 202001010000 "$keep" "$stale"
    pairjob copy "pB:$PT/b/locked" "pA:$PT/a/locked" --via-mac > /dev/null 2>&1
    chmod 755 "$PT/a/locked/zamknute"
    [[ "$(ls "$PT/relay" | LC_ALL=C sort | tr '\n' ' ')" == "0D1F2E3C-0000-4000-8000-000000000001 cudzi " ]] \
        && pass "cez Mac: priečinok bez práv sa z dočasných kópií zmaže, cudzí priečinok a jediná kópia ostanú, starý zvyšok zmizne" \
        || fail "cez Mac: dočasné kópie po priečinku bez práv ($(ls "$PT/relay" | tr '\n' ' '))"
    rm -rf "$PT/relay/cudzi"; chmod -R u+rwX "$PT/relay" 2> /dev/null; rm -rf "$PT/relay"/*(N)
    # Zrušenie prístupu: riadok na B zmizne (iné kľúče ostanú), kľúč na A tiež, dvojica je znova „auth“.
    out="$(pair_json --pair-forget pA:/x pB:/y)"
    [[ "$out" == *'"ok":true'* && "$(grep -c rsync-commander "$PT/home-b/.ssh/authorized_keys")" == 0 \
        && "$(grep -c PREDCHADZAJUCI "$PT/home-b/.ssh/authorized_keys")" == 1 && -z "$(ls "$PT/home-a/.ssh" | grep rsync-commander)" ]] \
        && pass "zrušenie prístupu: kľúč zmizol z A aj B, iné kľúče ostali" || { fail "zrušenie prístupu ($out)"; sed 's/^/        /' "$PT/home-b/.ssh/authorized_keys" }
    expect_result "zrušenie prístupu: dvojica je znova auth" auth pA pB
    # Druhé zrušenie nenájde nič: nie je to úspech. Riadok bez komentára sa nájde podľa tela kľúča z A.
    out="$(pair_json --pair-forget pA:/x pB:/y)"
    [[ "$out" == *'"ok":false'* && "$out" == *'"nothing":true'* ]] \
        && pass "zrušenie prístupu: keď nie je čo zrušiť, ohlási sa to (nie je to úspech)" || fail "zrušenie prístupu: nič sa nenašlo ($out)"
    pair_json --pair-setup pA:/x pB:/y > /dev/null
    python3 - "$PT/home-b/.ssh/authorized_keys" <<'PY'
import re, sys
p = sys.argv[1]
text = open(p).read()
text = re.sub(r" rsync-commander [0-9a-f]+$", "", text, flags=re.M)
# Ten istý kľúč aj bez „restrict“ (ako vlastný kľúč používateľa): podľa tela z A sa zmazať nesmie.
body = re.search(r"^restrict ssh-ed25519 (\S+)", text, flags=re.M).group(1)
open(p, "w").write(text + "ssh-ed25519 " + body + " VLASTNY\n")
PY
    [[ "$(grep -c '^restrict ssh-ed25519 ' "$PT/home-b/.ssh/authorized_keys")" == 1 && "$(grep -c rsync-commander "$PT/home-b/.ssh/authorized_keys")" == 0 ]] \
        || fail "zrušenie prístupu: príprava (riadok bez komentára)"
    out="$(pair_json --pair-forget pA:/x pB:/y)"
    [[ "$out" == *'"ok":true'* && "$out" == *'"removedOnB":1'* && "$(grep -c '^restrict ssh-ed25519 ' "$PT/home-b/.ssh/authorized_keys")" == 0 \
        && "$(grep -c PREDCHADZAJUCI "$PT/home-b/.ssh/authorized_keys")" == 1 && "$(grep -c VLASTNY "$PT/home-b/.ssh/authorized_keys")" == 1 ]] \
        && pass "zrušenie prístupu: riadok bez komentára sa odstráni podľa tela kľúča, riadok bez restrict ostane" || { fail "zrušenie prístupu: podľa tela kľúča ($out)"; sed 's/^/        /' "$PT/home-b/.ssh/authorized_keys" }
else
    skip "prenos server → server (chýba python3 alebo ssh-keygen)"
fi
unset RSC_TEST_PT RSC_KNOWN_HOSTS RSC_SSH_TOOL RSC_RELAY_ROOT

# Číslo verzie je všade rovnaké (Info.plist, okno Qt, metainfo pre Discover a GNOME Softvér).
if command -v python3 > /dev/null; then
    check "verzia všade rovnaká" "$ROOT/scripts/release/set-version.sh" --check
else
    skip "verzia všade rovnaká a samotesty linux/*_selftest.py: chýba python3"
fi

# „Prepísať a zmazať“ (linux/rsc_shred.py, spoločné pre Qt, rscc a rscc ui).
if command -v python3 > /dev/null; then
    if python3 "$ROOT/linux/shred_selftest.py" > "$WORK/shred.txt" 2>&1; then
        pass "prepísať a zmazať (linux/shred_selftest.py)"
    else
        fail "prepísať a zmazať (linux/shred_selftest.py)"; grep -v "^ok" "$WORK/shred.txt" | sed 's/^/        /'
    fi
    if python3 "$ROOT/linux/wipe_selftest.py" > "$WORK/wipe.txt" 2>&1; then
        pass "vymazať celý kľúč (linux/wipe_selftest.py)"
    else
        fail "vymazať celý kľúč (linux/wipe_selftest.py)"; grep -v "^ok" "$WORK/wipe.txt" | sed 's/^/        /'
    fi
    if python3 "$ROOT/linux/label_selftest.py" > "$WORK/label.txt" 2>&1; then
        pass "premenovať zväzok kľúča (linux/label_selftest.py)"
    else
        fail "premenovať zväzok kľúča (linux/label_selftest.py)"; grep -v "^ok" "$WORK/label.txt" | sed 's/^/        /'
    fi
    if python3 "$ROOT/linux/backup_selftest.py" > "$WORK/backup.txt" 2>&1; then
        pass "zálohy na disk (linux/backup_selftest.py)"
    else
        fail "zálohy na disk (linux/backup_selftest.py)"; grep -v "^ok" "$WORK/backup.txt" | sed 's/^/        /'
    fi
    if python3 "$ROOT/linux/eject_selftest.py" > "$WORK/eject.txt" 2>&1; then
        pass "vysunutie disku so všetkými zväzkami (linux/eject_selftest.py)"
    else
        fail "vysunutie disku so všetkými zväzkami (linux/eject_selftest.py)"; grep -v "^ok" "$WORK/eject.txt" | sed 's/^/        /'
    fi
    if python3 "$ROOT/linux/mkv_selftest.py" > "$WORK/mkv.txt" 2>&1; then
        pass "zvukové stopy a titulky v MKV (linux/mkv_selftest.py)"
    else
        fail "zvukové stopy a titulky v MKV (linux/mkv_selftest.py)"; grep -v "^ok" "$WORK/mkv.txt" | sed 's/^/        /'
    fi
    if python3 "$ROOT/linux/toolupdates_selftest.py" > "$WORK/toolupdates.txt" 2>&1; then
        pass "verzie a aktualizácia pomocných nástrojov (linux/toolupdates_selftest.py)"
    else
        fail "verzie a aktualizácia pomocných nástrojov (linux/toolupdates_selftest.py)"; grep -v "^ok" "$WORK/toolupdates.txt" | sed 's/^/        /'
    fi
    if python3 "$ROOT/linux/pdf_selftest.py" > "$WORK/pdf.txt" 2>&1; then
        pass "nástroje PDF bez Qt (linux/pdf_selftest.py)"
    else
        fail "nástroje PDF bez Qt (linux/pdf_selftest.py)"; grep -v "^ok" "$WORK/pdf.txt" | sed 's/^/        /'
    fi
    if python3 "$ROOT/linux/translate_selftest.py" > "$WORK/translate.txt" 2>&1; then
        pass "preklad súborov cez lokálnu Ollamu (linux/translate_selftest.py)"
    else
        fail "preklad súborov cez lokálnu Ollamu (linux/translate_selftest.py)"; grep -v "^ok" "$WORK/translate.txt" | sed 's/^/        /'
    fi
    # Cloud cez rclone: falošný rclone; skutočný okruh proti `rclone serve s3` len ak je rclone (RSC_TEST_RCLONE alebo na zvyčajných miestach).
    if python3 "$ROOT/linux/cloud_selftest.py" > "$WORK/cloud.txt" 2>&1; then
        pass "cloud cez rclone (linux/cloud_selftest.py)"; grep "^skip" "$WORK/cloud.txt" | sed 's/^/        /'
    else
        fail "cloud cez rclone (linux/cloud_selftest.py)"; grep -v "^ok" "$WORK/cloud.txt" | sed 's/^/        /'
    fi
    if python3 "$ROOT/linux/transcribe_selftest.py" > "$WORK/transcribe.txt" 2>&1; then
        pass "prepis reči: segmenty naživo, uloženie, pokračovanie, čiastočný výstup, Stop a SIGTERM (linux/transcribe_selftest.py)"
    else
        fail "prepis reči (linux/transcribe_selftest.py)"; grep -v "^ok" "$WORK/transcribe.txt" | sed 's/^/        /'
    fi
    if python3 "$ROOT/linux/info_selftest.py" > "$WORK/info.txt" 2>&1; then
        pass "informácie o súbore (linux/info_selftest.py)"
    else
        fail "informácie o súbore (linux/info_selftest.py)"; grep -v "^ok" "$WORK/info.txt" | sed 's/^/        /'
    fi
    if python3 "$ROOT/linux/cast_selftest.py" > "$WORK/cast.txt" 2>&1; then
        pass "poslať do TV (linux/cast_selftest.py)"
    else
        fail "poslať do TV (linux/cast_selftest.py)"; grep -v "^ok" "$WORK/cast.txt" | sed 's/^/        /'
    fi
fi

# Príkaz rscc (terminálová verzia) nad práve zostaveným jadrom; potrebuje Python 3.
if ! command -v python3 > /dev/null; then
    skip "príkaz rscc: chýba python3"
elif RSYNCCOMMANDER_ENGINE="$BIN" python3 "$ROOT/linux/rscc_selftest.py" > "$WORK/rscc.txt" 2>&1; then
    pass "príkaz rscc (linux/rscc_selftest.py)"
else
    fail "príkaz rscc (linux/rscc_selftest.py)"; grep -v "^ok" "$WORK/rscc.txt" | sed 's/^/        /'
fi
# Dvojpanelové rozhranie rscc (Textual z build/tui-vendor; stiahne sa raz, potrebuje sieť k PyPI).
if ! command -v python3 > /dev/null; then
    skip "rozhranie rscc: chýba python3"
elif ! "$ROOT/scripts/tui-vendor.sh" > "$WORK/tui-vendor.txt" 2>&1; then
    skip "rozhranie rscc: Textual sa nedal stiahnuť (scripts/tui-vendor.sh)"
elif RSYNCCOMMANDER_ENGINE="$BIN" python3 "$ROOT/linux/rscc_tui_selftest.py" > "$WORK/rscc-tui.txt" 2>&1; then
    pass "rozhranie rscc (linux/rscc_tui_selftest.py)"
else
    fail "rozhranie rscc (linux/rscc_tui_selftest.py)"; grep -v "^ok" "$WORK/rscc-tui.txt" | tail -30 | sed 's/^/        /'
fi

# Okno pre Linux (Qt), ak je PySide6: preklikne ho bez obrazovky.
if (( ! MAC )); then
    if ! python3 -c "import PySide6.QtWidgets" 2> /dev/null; then
        skip "okno Qt (linux/qt_selftest.py): chýba PySide6"
    # Okno dostane jadro, ktoré sa práve zostavilo, nie staršie z build/linux.
    elif RSYNCCOMMANDER_ENGINE="$BIN" QT_QPA_PLATFORM=offscreen python3 "$ROOT/linux/qt_selftest.py" > "$WORK/qt.txt" 2>&1; then
        pass "okno Qt (linux/qt_selftest.py)"
    else
        fail "okno Qt (linux/qt_selftest.py)"; grep -v "^ok" "$WORK/qt.txt" | sed 's/^/        /'
    fi
fi

for t in shred wipe label backup eject mkv toolupdates pdf translate cloud transcribe info cast rscc rscc-tui qt; do
    [[ -f "$WORK/$t.txt" ]] && note_skips "$WORK/$t.txt" "$t"
done
summary "Všetko prešlo."
