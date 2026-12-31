#!/bin/zsh
# Všetky testy na všetkých systémoch, aj viackrát za sebou (občasné chyby). Systémy bežia SÚBEŽNE (tri nezávislé stroje:
# celý beh trvá toľko, koľko najpomalší z nich); testy jedného systému idú za sebou:
#   ./scripts/test-all.sh                    Mac + Linux + Windows, raz
#   ./scripts/test-all.sh --repeat 3         trikrát za sebou; súhrn ukáže, čo aspoň raz zlyhalo
#   ./scripts/test-all.sh --only mac,linux   len vybrané systémy
#   ./scripts/test-all.sh --quick            bez pomalých častí (Qt okno na Windowse, balíky .deb)
#   ./scripts/test-all.sh --smoke            len kontrola pred štartom a rýchle kolo (pár minút)
#   ./scripts/test-all.sh --no-smoke         bez rýchleho kola (rovno celý beh)
#   ./scripts/test-all.sh --serial           systémy za sebou ako kedysi (keď súbeh robí falošné zlyhania: VM s Windowsom
#                                            beží na tomto Macu a delí sa s jeho testami o procesor)
#
# Mac:     ./scripts/test.sh (jadro, plánovač, rscc, panely; Qt okno, ak je PySide6).
# Linux:   pracovný strom (aj necommitnutý) sa skopíruje cez rsync na stroj s Linuxom do ~/rsc-test-all,
#          tam ./scripts/test.sh (vrátane Qt okna) a ./scripts/linux/package.sh s kontrolou obsahu balíkov.
# Windows: zdrojáky a Textual sa skopírujú do VM; samotesty nainštalovaného jadra, rscc, panely a Qt okno.
#          Qt okno beží v prihlásenej relácii (Správca poverení cez ssh nejde) cez naplánovanú úlohu.
#          Jadro je to nainštalované (posledný inštalátor z CI) – zdrojáky Pythonu sú aktuálne.
#
# Stroje sa nastavujú mimo repozitára v ~/.config/rsync-commander-dev/test-all.env, napr.:
#   RSC_TEST_LINUX=mini                       ssh cieľ stroja s Linuxom (Swift, PySide6, dpkg-deb)
#   RSC_TEST_WINDOWS=user@192.168.1.20        ssh cieľ VM s Windowsom (OpenSSH, Python 3 s PySide6 v %LOCALAPPDATA%)
#   RSC_TEST_WINDOWS_DIR='C:\Users\user\rsc'  priečinok testov vo VM (podpriečinky linux, tui)
#   RSC_TEST_WINDOWS_TASK=rsc-selftest        naplánovaná úloha, ktorá v prihlásenej relácii spustí it.ps1
#   RSC_TEST_WINDOWS_PYTHON='C:\Users\user\AppData\Local\Programs\Python\Python313\python.exe'
# Systém bez nastavenia sa preskočí. Logy: build/test-logs/<čas>/.
#
# Každá časť má časový limit (scripts/testing/run_limited.py): zaseknutá skončí ako FAIL, beh pokračuje ďalej.
# Vybraný a nastavený systém, ktorý nezapíše žiadny výsledok, je tiež FAIL.
#
# Pred testami: kontrola pred štartom (stroje dostupné, na Macu žiadny zabudnutý RAM disk z prerušeného behu,
# nainštalované jadro vo Windowse) – keď niečo chýba, skončí hneď s kódom 4. Potom rýchle kolo (test.sh --smoke
# na Macu a Linuxe, krátke testy vo Windowse, spolu pár minút); až keď prejde, ide celý beh. Hrubá chyba sa tak
# ukáže po minútach, nie po hodine.
setopt pipefail
ROOT="${0:A:h:h}"
CONFIG="$HOME/.config/rsync-commander-dev/test-all.env"
[[ -f "$CONFIG" ]] && source "$CONFIG"

REPEAT=1
ONLY="mac,linux,windows"
QUICK=0
SERIAL=0
SMOKE=1
SMOKE_ONLY=0
while (( $# )); do
    case "$1" in
        --repeat) REPEAT="$2"; shift ;;
        --only) ONLY="$2"; shift ;;
        --quick) QUICK=1 ;;
        --serial) SERIAL=1 ;;
        --smoke) SMOKE_ONLY=1 ;;
        --no-smoke) SMOKE=0 ;;
        -h|--help) sed -n '2,39p' "$0"; exit 0 ;;
        *) print -u2 "Neznáma voľba: $1"; exit 3 ;;
    esac
    shift
done
[[ "$REPEAT" == <-> && "$REPEAT" -ge 1 ]] || { print -u2 "--repeat potrebuje číslo"; exit 3; }
[[ -n "${ONLY//,/}" ]] || { print -u2 "--only potrebuje mac, linux alebo windows"; exit 3; }
for system in ${(s:,:)ONLY}; do
    [[ "$system" == (mac|linux|windows) ]] || { print -u2 "Neznámy systém v --only: $system (mac, linux, windows)"; exit 3; }
done

LOGS="$ROOT/build/test-logs/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$LOGS"
typeset -A PASSED FAILED
ORDER=()
# Keepalive: bez neho ssh po prerušení siete (napr. spánok Macu) visí donekonečna.
SSH_OPTS=(-o ConnectTimeout=10 -o BatchMode=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=6)
# Počas testov Mac nesmie zaspať (pri dlhom behu bez obsluhy by sa spojenia na Linux a Windows prerušili).
[[ "$(uname)" == Darwin ]] && command -v caffeinate > /dev/null && caffeinate -i -s -w $$ &!

wants() { [[ ",$ONLY," == *",$1,"* ]] }

configured() {
    case "$1" in
        mac) [[ "$(uname)" == Darwin ]] ;;
        linux) [[ -n "$RSC_TEST_LINUX" ]] ;;
        windows) [[ -n "$RSC_TEST_WINDOWS" ]] ;;
    esac
}

SKIPPED_SYSTEMS=()
for system in mac linux windows; do
    if ! wants $system; then SKIPPED_SYSTEMS+=("$system (nie je v --only)")
    elif ! configured $system; then
        case $system in
            mac) SKIPPED_SYSTEMS+=("mac (nebeží na Macu)") ;;
            linux) SKIPPED_SYSTEMS+=("linux (RSC_TEST_LINUX nie je nastavené)") ;;
            windows) SKIPPED_SYSTEMS+=("windows (RSC_TEST_WINDOWS nie je nastavené)") ;;
        esac
    fi
done

# Časové limity častí v sekundách – s veľkou rezervou nad bežným trvaním (Linux test.sh ~30 min, Qt na Windowse
# ~10 min vo VM a ~20 min na notebooku, rscc ~8 min).
part_limit() {
    case "$1" in
        mac/test.sh) print 7200 ;;
        linux/test.sh*) print 5400 ;;
        windows/rscc|windows/panely*|windows/funkcie*|windows/Qt*) print 2400 ;;
        *) print 1800 ;;
    esac
}

# limited <sekundy> <funkcia> [argumenty…]: časový limit vie dať len programu, preto funkcia beží v novom zsh,
# ktorý dostane definície funkcií a premenné tohto skriptu.
limited() {
    local seconds="$1"; shift
    python3 -I "$ROOT/scripts/testing/run_limited.py" "$seconds" zsh -f -c "setopt pipefail
[[ -f ${(q)CONFIG} ]] && source ${(q)CONFIG}
$(typeset -p ROOT SSH_OPTS LINUX_DIR WIN_ENV)
$(functions)
\"\$@\"" test-all "$@"
}

# skips <log>: čo sa v časti preskočilo (súhrn z test.sh, inak riadky samotestov).
skips() {
    if grep -aq "^Preskočené: " "$1"; then
        awk '/^Preskočené: / {f = 1; print; next} f && /^        – / {print; next} {f = 0}' "$1"
    else
        grep -aE "^(skip |preskočené)" "$1"
    fi | tr -d '\r' | sed 's/^/          /'
}

# record <systém/test> <log> <príkaz…>: spustí, zapíše výsledok a ukáže riadok so stavom.
record() {
    local name="$1" log="$2"
    shift 2
    (( ${ORDER[(Ie)$name]} )) || ORDER+=("$name")
    local start=$SECONDS
    if limited $(part_limit "$name") "$@" > "$log" 2>&1; then
        PASSED[$name]=$(( ${PASSED[$name]:-0} + 1 ))
        [[ -n "$RESULTS" ]] && print -r -- "ok	$name" >> "$RESULTS"
        # jeden zápis, aby sa riadky súbežných systémov nepomiešali
        print -r -- "$(printf "  ok    %-38s %4ds" "$name" $(( SECONDS - start )); local s="$(skips "$log")"; [[ -n "$s" ]] && print -r -- $'\n'"$s")"
    else
        FAILED[$name]=$(( ${FAILED[$name]:-0} + 1 ))
        [[ -n "$RESULTS" ]] && print -r -- "FAIL	$name" >> "$RESULTS"
        # jeden zápis, aby sa riadky súbežných systémov nepomiešali
        print -r -- "$(printf "  FAIL  %-38s %4ds  → %s\n" "$name" $(( SECONDS - start )) "${log#$ROOT/}"
                      grep -aE "^(FAIL|Zlyhalo|Traceback)|error:" "$log" | head -5 | sed 's/^/          /'; skips "$log")"
    fi
}

# Súbežný beh: každý systém beží vo vlastnom podprocese (jeho PASSED/FAILED by sa stratili), preto výsledky zapisuje
# do súboru RESULTS a hlavný proces ich po skončení zráta. Poradie v súhrne je pevné (mac, linux, windows).
collect() {   # collect <súbor s výsledkami>
    local state name
    [[ -f "$1" ]] || return 0
    while IFS=$'\t' read -r state name; do
        (( ${ORDER[(Ie)$name]} )) || ORDER+=("$name")
        if [[ "$state" == ok ]]; then PASSED[$name]=$(( ${PASSED[$name]:-0} + 1 )); else FAILED[$name]=$(( ${FAILED[$name]:-0} + 1 )); fi
    done < "$1"
}

# Zlyhanie celého systému (podproces spadol alebo nič nezapísal) – inak by v súhrne jednoducho chýbal.
lost() {   # lost <systém/čo>
    (( ${ORDER[(Ie)$1]} )) || ORDER+=("$1")
    FAILED[$1]=$(( ${FAILED[$1]:-0} + 1 ))
    printf "  FAIL  %s\n" "$1"
}

# --- Mac -------------------------------------------------------------------------------------------
mac_tests() {
    "$ROOT/scripts/test.sh"
}

# --- Linux -----------------------------------------------------------------------------------------
LINUX_DIR="rsc-test-all"
linux_sync() {
    rsync -a --delete -e "ssh ${SSH_OPTS[*]}" --exclude .build --exclude build --exclude dist --exclude .git \
        --exclude __pycache__ "$ROOT/" "$RSC_TEST_LINUX:$LINUX_DIR/"
}
linux_tests() {
    # timeout aj na vzdialenom stroji: po zrušení ssh by tam testy inak bežali ďalej.
    ssh "${SSH_OPTS[@]}" "$RSC_TEST_LINUX" "cd $LINUX_DIR && timeout -k 30 5100 ./scripts/test.sh"
}
linux_package() {
    ssh "${SSH_OPTS[@]}" "$RSC_TEST_LINUX" "cd $LINUX_DIR && timeout -k 30 900 ./scripts/linux/build.sh > /dev/null && timeout -k 30 600 ./scripts/linux/package.sh \
        && V=\$(sed -n 's/^VERSION = \"\\(.*\\)\"\$/\\1/p' linux/rsync_commander.py) \
        && dpkg-deb -c dist/rsync-commander-cli_\${V}_*.deb | grep -q usr/lib/rsync-commander/vendor/textual/app.py \
        && dpkg-deb -c dist/rsync-commander-cli_\${V}_*.deb | grep -q usr/bin/rscc \
        && dpkg-deb -c dist/rsync-commander_\${V}_all.deb | grep -q usr/lib/rsync-commander/rsync_commander.py \
        && dpkg-deb -c dist/rsync-commander-cli_\${V}_*.deb | grep -q usr/lib/rsync-commander/rsc_wipe.py \
        && dpkg-deb -c dist/rsync-commander-cli_\${V}_*.deb | grep -q usr/lib/rsync-commander/rsc_label.py \
        && dpkg-deb -c dist/rsync-commander-cli_\${V}_*.deb | grep -q usr/lib/rsync-commander/rsc_paths.py \
        && dpkg-deb -c dist/rsync-commander-cli_\${V}_*.deb | grep -q usr/lib/rsync-commander/rsc_info.py \
        && dpkg-deb -c dist/rsync-commander-cli_\${V}_*.deb | grep -q usr/lib/rsync-commander/rsc_cast.py \
        && dpkg-deb -c dist/rsync-commander-cli_\${V}_*.deb | grep -q usr/lib/rsync-commander/rscc_mcp.py \
        && dpkg-deb -f dist/rsync-commander_\${V}_all.deb Depends | grep -q \"rsync-commander-cli (= \$V)\" \
        && echo 'balíky v poriadku'"
}

# --- Windows ---------------------------------------------------------------------------------------
win() { ssh "${SSH_OPTS[@]}" "$RSC_TEST_WINDOWS" "$@" }
windows_sync() {
    local dir="${RSC_TEST_WINDOWS_DIR//\\//}"
    "$ROOT/scripts/tui-vendor.sh" > /dev/null || return 1
    win "New-Item -ItemType Directory -Force '$RSC_TEST_WINDOWS_DIR\\linux', '$RSC_TEST_WINDOWS_DIR\\tui\\linux', '$RSC_TEST_WINDOWS_DIR\\tui\\build', '$RSC_TEST_WINDOWS_DIR\\tui\\scripts\\testing' | Out-Null" \
        || return 1
    scp -q "${SSH_OPTS[@]}" "$ROOT"/linux/*.py "$ROOT/linux/l10n.json" "$ROOT/linux/tips.json" "$ROOT/linux/features.json" "$RSC_TEST_WINDOWS:$dir/linux/" || return 1
    scp -q "${SSH_OPTS[@]}" "$ROOT"/linux/*.py "$ROOT/linux/l10n.json" "$ROOT/linux/tips.json" "$ROOT/linux/features.json" "$RSC_TEST_WINDOWS:$dir/tui/linux/" || return 1
    # Qt okno beží z priečinka testov: chce pribalené ikony a vzorový obrázok na rozpoznanie textu (bez obrazovky
    # Windows text do obrázka nenakreslí).
    win "New-Item -ItemType Directory -Force '$RSC_TEST_WINDOWS_DIR\\Resources', '$RSC_TEST_WINDOWS_DIR\\scripts\\testing' | Out-Null" || return 1
    scp -qr "${SSH_OPTS[@]}" "$ROOT/Resources/Emoji" "$RSC_TEST_WINDOWS:$dir/Resources/" || return 1
    scp -q "${SSH_OPTS[@]}" "$ROOT/scripts/testing/ocr-sample.jpg" "$RSC_TEST_WINDOWS:$dir/scripts/testing/" || return 1
    # Skúšobné servery pre testy panelov (TFTP).
    scp -q "${SSH_OPTS[@]}" "$ROOT"/scripts/testing/*.py "$RSC_TEST_WINDOWS:$dir/tui/scripts/testing/" || return 1
    # Samotesty chcú vidieť zdrojový strom (translate_selftest.py, rscc) a inštalátor (features_selftest.py).
    win "New-Item -ItemType Directory -Force '$RSC_TEST_WINDOWS_DIR\\tui\\packaging\\windows' | Out-Null" || return 1
    scp -q "${SSH_OPTS[@]}" "$ROOT/Package.swift" "$RSC_TEST_WINDOWS:$dir/tui/" || return 1
    scp -q "${SSH_OPTS[@]}" "$ROOT/scripts/test.sh" "$RSC_TEST_WINDOWS:$dir/tui/scripts/" || return 1
    scp -q "${SSH_OPTS[@]}" "$ROOT/packaging/windows/installer.iss" "$RSC_TEST_WINDOWS:$dir/tui/packaging/windows/" || return 1
    (cd "$ROOT/build" && tar -czf - --exclude __pycache__ --exclude .stamp tui-vendor) \
        | win "cd '$RSC_TEST_WINDOWS_DIR\\tui\\build'; tar -xzf -"
}
WIN_ENV='$env:RSYNCCOMMANDER_ENGINE="$env:LOCALAPPDATA\Programs\Rsync Commander\engine\RsyncCommander.exe"; $env:PYTHONIOENCODING="utf-8"; $env:PYTHONUTF8="1"'
# Vynechané: --queue-selftest (jadro vo Windowse nemá okná). Samotesty musia byť z inštalátora rovnakej verzie.
windows_engine() {
    # $LASTEXITCODE=99 pred každým volaním: keď sa program vôbec nespustí, nesmie ostať nula z minula (ani prázdno).
    win "$WIN_ENV; & { foreach (\$t in 'schedule', 'disk-backup', 'tools', 'guard', 'path', 'disk-backup-run', 'eta', 'panehome', 'update', 'netvolume', 'shell-list', 'remotefree', 'pair') { \$global:LASTEXITCODE=99; & \$env:RSYNCCOMMANDER_ENGINE ('--' + \$t + '-selftest'); if (\$LASTEXITCODE -ne 0) { Write-Output ('FAIL  --' + \$t + '-selftest: kod ' + \$LASTEXITCODE); exit 1 } } }"
}
windows_python() {   # windows_python <skript v tui\linux>
    win "$WIN_ENV; cd '$RSC_TEST_WINDOWS_DIR\\tui'; \$LASTEXITCODE=99; & '$RSC_TEST_WINDOWS_PYTHON' linux\\$1 2>&1 | ForEach-Object { \"\$_\" }; exit \$LASTEXITCODE"
}
windows_wipe_shred() {   # skutočné Windows API (GetSystemWindowsDirectoryW, ShellExecute…) – mimo Windowsu sa len predstierajú
    windows_python wipe_selftest.py && windows_python label_selftest.py && windows_python backup_selftest.py && windows_python info_selftest.py && windows_python cast_selftest.py && windows_python shred_selftest.py
}
windows_features() {   # funkcie 3.5 a ich čisté testy: falošné programy a servery, nič nejde do siete ani na skutočné disky
    local t bad=0
    for t in selfupdate transcribe cloud translate toolupdates mkv pdf eject features tips packagekind; do
        print -- "== linux/${t}_selftest.py"
        windows_python ${t}_selftest.py || { print -- "FAIL  linux/${t}_selftest.py"; bad=1 }
    done
    return $bad
}
windows_qt() {
    local dir="$RSC_TEST_WINDOWS_DIR"
    win "Remove-Item '$dir\\it-done.txt' -ErrorAction SilentlyContinue; schtasks /run /tn '$RSC_TEST_WINDOWS_TASK' | Out-Null
         for (\$i = 0; \$i -lt 700; \$i++) { if (Test-Path '$dir\\it-done.txt') { break }; Start-Sleep 3 }
         Get-Content '$dir\\it-out.txt' -Encoding Unicode | ForEach-Object { \"\$_\" }
         \$rc = Get-Content '$dir\\it-done.txt' -ErrorAction SilentlyContinue
         # it-done.txt: „qt=0 rscc=0 tui=…“ – tu sa hodnotí Qt okno (rscc a panely sa testujú cez ssh zvlášť).
         if (-not (\"\$rc\" -match '(^| )qt=0( |\$)')) { exit 1 }"
}

# --- Kolá ------------------------------------------------------------------------------------------
print "Testy: $ONLY, ${REPEAT}× · logy: ${LOGS#$ROOT/}"
(( ${#SKIPPED_SYSTEMS} )) && print "Preskočené systémy: ${(j:, :)SKIPPED_SYSTEMS}"

# --- Kontrola pred štartom -------------------------------------------------------------------------
preflight() {
    local bad=0
    if wants mac && [[ "$(uname)" == Darwin ]]; then
        # Zabudnutý RAM disk z prerušeného behu zhodí testy vymazania a premenovania kľúča (17. 12. 2026).
        local ram=$(hdiutil info 2> /dev/null | awk '/^image-path/ {f = /ram:\/\//} /^\/dev\/disk/ && f {print $1; f=0}' | sort -u)
        if [[ -n "$ram" ]]; then
            print -u2 "  ✗ mac: pripojený RAM disk z prerušeného behu: ${(f)ram} – odpojiť: hdiutil detach <disk>"
            bad=1
        fi
    fi
    if wants linux && [[ -n "$RSC_TEST_LINUX" ]]; then
        ssh "${SSH_OPTS[@]}" "$RSC_TEST_LINUX" true 2> /dev/null || { print -u2 "  ✗ linux: $RSC_TEST_LINUX nie je dostupný cez ssh"; bad=1 }
    fi
    if wants windows && [[ -n "$RSC_TEST_WINDOWS" ]]; then
        if ! win "exit 0" 2> /dev/null; then
            print -u2 "  ✗ windows: $RSC_TEST_WINDOWS nie je dostupný cez ssh (beží VM?)"; bad=1
        elif ! win "$WIN_ENV; if (Test-Path \$env:RSYNCCOMMANDER_ENGINE) { exit 0 } else { exit 1 }" 2> /dev/null; then
            print -u2 "  ✗ windows: chýba nainštalované jadro (nainštalujte inštalátor z CI)"; bad=1
        elif ! win "\$LASTEXITCODE=99; & '$RSC_TEST_WINDOWS_PYTHON' -c 'import PySide6.QtWidgets'; exit \$LASTEXITCODE" > /dev/null 2>&1; then
            print -u2 "  ✗ windows: Python z RSC_TEST_WINDOWS_PYTHON sa nespustí alebo nemá PySide6"; bad=1
        fi
    fi
    return $bad
}
if ! preflight; then
    print -u2 "Kontrola pred štartom neprešla – nič sa nespustilo."
    exit 4
fi
print "  ok    kontrola pred štartom"
if wants linux && [[ -n "$RSC_TEST_LINUX" ]]; then
    record "linux/prenos zdrojákov" "$LOGS/linux-sync.log" linux_sync
fi
if wants windows && [[ -n "$RSC_TEST_WINDOWS" ]]; then
    record "windows/prenos zdrojákov" "$LOGS/windows-sync.log" windows_sync
fi
mac_round() {   # <kolo>
    record "mac/test.sh" "$LOGS/$1-mac.log" mac_tests
}
linux_round() {
    record "linux/test.sh (aj Qt okno)" "$LOGS/$1-linux.log" linux_tests
    (( QUICK || $1 > 1 )) || record "linux/balíky .deb" "$LOGS/$1-linux-package.log" linux_package
}
windows_round() {
    record "windows/jadro (samotesty)" "$LOGS/$1-windows-engine.log" windows_engine
    record "windows/rscc" "$LOGS/$1-windows-rscc.log" windows_python rscc_selftest.py
    record "windows/panely (rscc ui)" "$LOGS/$1-windows-tui.log" windows_python rscc_tui_selftest.py
    record "windows/vymazanie kľúča, prepísanie" "$LOGS/$1-windows-wipe.log" windows_wipe_shred
    record "windows/funkcie (cloud, preklad, prepis…)" "$LOGS/$1-windows-features.log" windows_features
    (( QUICK )) || record "windows/Qt okno" "$LOGS/$1-windows-qt.log" windows_qt
}

# parallel <kolo> <funkcia>: funkcia <systém> <kolo> pre každý vybraný a nastavený systém súbežne; výsledky zráta.
parallel() {
    local round="$1" run="$2" system
    local -A pids
    for system in mac linux windows; do
        wants $system && configured $system || continue
        ( RESULTS="$LOGS/$round-$system.results"; : > "$RESULTS"; $run $system $round; exit 0 ) < /dev/null &
        pids[$system]="$!"
    done
    for system in mac linux windows; do
        [[ -n "${pids[$system]:-}" ]] || continue
        # po jednom (nie holé wait: caffeinate čaká na tento skript)
        wait ${pids[$system]} || lost "$system/beh testov spadol (kolo $round)"
        collect "$LOGS/$round-$system.results"
        [[ -s "$LOGS/$round-$system.results" ]] || lost "$system/nezapísal žiadny výsledok (kolo $round)"
    done
}
full_round() { ${1}_round $2 }
# Bez aktuálnych zdrojákov na stroji by sa testovala stará verzia (a súhrn by o tom nevedel).
if (( ${#FAILED} )); then
    print "\nPrenos zdrojákov zlyhal – testy sa nespustili (logy v ${LOGS#$ROOT/})."
    exit 1
fi

# --- Rýchle kolo -----------------------------------------------------------------------------------
mac_smoke() { "$ROOT/scripts/test.sh" --smoke }
linux_smoke() { ssh "${SSH_OPTS[@]}" "$RSC_TEST_LINUX" "cd $LINUX_DIR && timeout -k 30 1500 ./scripts/test.sh --smoke" }
smoke_round() {   # <systém>
    case "$1" in
        mac) record "mac/rýchla kontrola" "$LOGS/0-mac.log" mac_smoke ;;
        linux) record "linux/rýchla kontrola" "$LOGS/0-linux.log" linux_smoke ;;
        windows) record "windows/jadro (samotesty)" "$LOGS/0-windows-engine.log" windows_engine
                 record "windows/vymazanie kľúča, prepísanie" "$LOGS/0-windows-wipe.log" windows_wipe_shred ;;
    esac
}
if (( SMOKE || SMOKE_ONLY )); then
    print "\nRýchle kolo (systémy súbežne)"
    parallel 0 smoke_round
    if (( ${#FAILED} )); then
        print "\nRýchle kolo zlyhalo – celý beh sa nespustil (logy v ${LOGS#$ROOT/})."
        exit 1
    fi
    if (( SMOKE_ONLY )); then
        print "\nRýchle kolo prešlo."
        exit 0
    fi
    # Výsledky rýchleho kola sa do súhrnu celého behu nepočítajú (prenos zdrojákov áno).
    for name in ${(k)PASSED}; do
        [[ "$name" == */prenos\ zdrojákov ]] || unset "PASSED[$name]"
    done
    ORDER=(${(M)ORDER:#*/prenos zdrojákov})
fi

for round in {1..$REPEAT}; do
    if (( SERIAL )); then
        print "\nKolo $round/$REPEAT (systémy za sebou)"
        for system in mac linux windows; do
            wants $system && configured $system || continue
            RESULTS="$LOGS/$round-$system.results"; : > "$RESULTS"
            ${system}_round $round
            [[ -s "$RESULTS" ]] || lost "$system/nezapísal žiadny výsledok (kolo $round)"
            RESULTS=""
        done
    else
        print "\nKolo $round/$REPEAT (systémy súbežne)"
        parallel $round full_round
    fi
done

# --- Súhrn -----------------------------------------------------------------------------------------
print "\nSúhrn (${REPEAT}×):"
bad=0
for name in $ORDER; do
    p=${PASSED[$name]:-0}; f=${FAILED[$name]:-0}
    if (( f )); then
        bad=1
        printf "  ✗ %-40s %d/%d prešlo\n" "$name" $p $(( p + f ))
    else
        printf "  ✓ %-40s %d/%d\n" "$name" $p $p
    fi
done
(( ${#SKIPPED_SYSTEMS} )) && print "\nPreskočené systémy: ${(j:, :)SKIPPED_SYSTEMS}"
(( ${#ORDER} )) || { print "\nNič sa netestovalo."; exit 1 }
(( bad )) && print "\nNiečo zlyhalo – logy v ${LOGS#$ROOT/}" || print "\nVšetko prešlo."
exit $bad
