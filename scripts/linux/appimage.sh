#!/bin/sh
# Zostaví AppImage Rsync Commandera (okno aj rscc) pre Linux x86_64:  dist/rsync-commander-<verzia>-linux-x86_64.AppImage
# a vedľa neho .AppImage.zsync (súčty blokov: AppImageUpdate, AppManager a pod. podľa nich stiahnu len zmenené časti).
# Súbor na zverejnenie sa potom podpíše cez scripts/linux/appimage-sign.sh (ten vyrobí nový .zsync).
#
#   ./scripts/linux/appimage.sh [voľby]
#     --runtime SÚBOR       runtime AppImage typu 2 (runtime-x86_64); inak RSC_APPIMAGE_RUNTIME, inak build/appimage-tools/
#     --appimagetool SÚBOR  voliteľné: appimagetool (vždy spolu s --runtime); inak RSC_APPIMAGETOOL. Bez neho sa obraz zloží z mksquashfs + runtime.
#     --python-dir PRIEČINOK  presúvateľný Python (python-build-standalone, „install_only“, vnútri bin/python3); RSC_APPIMAGE_PYTHON
#     --python-archive SÚBOR  to isté ako archív .tar.gz (rozbalí sa; súčet sa overí podľa PYTHON_SHA256 nižšie)
#     --no-wheels           nesťahovať PySide6 a spol. z packaging/linux/requirements.txt (Python už má PySide6; len na skúšky)
#     --vendor PRIEČINOK    hotový Textual (inak ho stiahne scripts/tui-vendor.sh, ako pri package.sh)
#     --appdir-only         zložiť len AppDir (dist/AppDir-test), obraz nevyrábať
#     --fetch-tools         stiahnuť PRIPNUTÝ runtime do build/appimage-tools (sieť; súčet SHA-256 sa overí)
#     --fetch-python        stiahnuť PRIPNUTÝ Python (pozri TODO nižšie – kým nie je súčet vyplnený, odmietne)
# Treba aj mksquashfs (squashfs-tools) a zsyncmake (balík zsync); RSC_ZSYNCMAKE = iná cesta k zsyncmake.
# Predtým: ./scripts/linux/build.sh (jadro). Nič sa nesťahuje samo od seba – stiahnutie je vždy výslovná voľba.
#
# Čo AppImage nesie: jadro (statické Swift knižnice), Python, PySide6 (Qt) a cryptography z pripnutých kolies
# (packaging/linux/requirements.txt, s hashmi), okno, rscc a Textual. Čo berie z počítača: rsync, ssh (a ďalšie
# pomocné nástroje z PATH ako pri prenosnej verzii), glibc (nie starší než ten, v ktorom sa jadro zostavilo – 2.38+),
# libcurl, FUSE 2/3 (alebo spustenie s --appimage-extract-and-run) a systémové knižnice Qt (xcb/Wayland, OpenGL,
# fontconfig, libxkbcommon; na X11 aj libxcb-cursor0) – pozri docs/INSTALL.md.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TOOLS="$ROOT/build/appimage-tools"

# --- Pripnuté stiahnutia (len pri výslovnej voľbe --fetch-tools / --fetch-python) -----------------------------------------
# type2-runtime (github.com/AppImage/type2-runtime), vydanie 20251108, súbor runtime-x86_64, licencia MIT (runtime je
# staticky zlinkovaný so squashfuse, libfuse3 (LGPL-2.1), zstd a zlib – texty v packaging/appimage/THIRD-PARTY-NOTICES.txt).
# Súčet je z GitHubu (digest prílohy) a zhoduje sa so stiahnutým súborom z 21. 12. 2026; upstream k nemu dáva aj podpis
# runtime-x86_64.sig (GPG, signing-pubkey.asc) – ten sa tu neoveruje.
RUNTIME_URL="https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64"
RUNTIME_SHA256="2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d"
# python-build-standalone (github.com/astral-sh/python-build-standalone, licencia PSF-2.0 + licencie súčastí),
# vydanie 20261215, CPython 3.12.16; SHA-256 = digest, ktorý GitHub zverejňuje pre tento súbor vydania (2026-12-21).
PYTHON_URL="https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.12.16%2B20261215-x86_64-unknown-linux-gnu-install_only.tar.gz"
PYTHON_SHA256="bcf13b51a5db1de95ae4e72498c0d46f14dd79a7fee55b58cb7f4166687b9093"
# Kde nástroje na aktualizáciu AppImage hľadajú novú verziu: posledné vydanie na GitHube, súbor podľa vzoru (musí sedieť s NAME nižšie).
REPOSITORY="Lacike007/rsync-commander"
UPDATE_INFO="gh-releases-zsync|Lacike007|rsync-commander|latest|rsync-commander-*-linux-x86_64.AppImage.zsync"
# appimagetool sa nesťahuje (netreba ho). Keby sa použil: github.com/AppImage/appimagetool, vydanie 1.9.x, licencia MIT.

RUNTIME="${RSC_APPIMAGE_RUNTIME:-}"
APPIMAGETOOL="${RSC_APPIMAGETOOL:-}"
PYTHON_DIR="${RSC_APPIMAGE_PYTHON:-}"
PYTHON_ARCHIVE=""
VENDOR=""
WHEELS=1
APPDIR_ONLY=0
FETCH_TOOLS=0
FETCH_PYTHON=0
while [ $# -gt 0 ]; do
    case "$1" in
        --runtime) RUNTIME="$2"; shift 2 ;;
        --appimagetool) APPIMAGETOOL="$2"; shift 2 ;;
        --python-dir) PYTHON_DIR="$2"; shift 2 ;;
        --python-archive) PYTHON_ARCHIVE="$2"; shift 2 ;;
        --vendor) VENDOR="$2"; shift 2 ;;
        --no-wheels) WHEELS=0; shift ;;
        --appdir-only) APPDIR_ONLY=1; shift ;;
        --fetch-tools) FETCH_TOOLS=1; shift ;;
        --fetch-python) FETCH_PYTHON=1; shift ;;
        -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
        *) echo "Neznáma voľba: $1" >&2; exit 2 ;;
    esac
done

sha256_of() { if command -v sha256sum > /dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

# Stiahne súbor a overí SHA-256; bez vyplneného súčtu odmietne (nič sa nestiahne).
fetch_pinned() {  # adresa, súčet, cieľ
    if [ -z "$1" ] || [ -z "$2" ]; then
        echo "Stiahnutie je odmietnuté: adresa alebo SHA-256 nie sú pripnuté (TODO v scripts/linux/appimage.sh)." >&2
        return 1
    fi
    case "$1" in https://github.com/*) ;; *) echo "Adresa musí byť https://github.com/…" >&2; return 1 ;; esac
    mkdir -p "$(dirname "$3")"
    curl -fsSL --proto '=https' --tlsv1.2 -o "$3.part" "$1"
    if [ "$(sha256_of "$3.part")" != "$2" ]; then
        rm -f "$3.part"
        echo "SHA-256 stiahnutého súboru nesedí s pripnutým – súbor sa zahodil." >&2
        return 1
    fi
    mv "$3.part" "$3"
}
if [ "$FETCH_TOOLS" = 1 ]; then
    fetch_pinned "$RUNTIME_URL" "$RUNTIME_SHA256" "$TOOLS/runtime-x86_64"
    echo "Stiahnuté a overené: $TOOLS/runtime-x86_64"
fi
if [ "$FETCH_PYTHON" = 1 ]; then
    fetch_pinned "$PYTHON_URL" "$PYTHON_SHA256" "$TOOLS/python-install_only.tar.gz"
    echo "Stiahnuté a overené: $TOOLS/python-install_only.tar.gz"
fi

ENGINE="$ROOT/build/linux/rsynccommander"
[ -x "$ENGINE" ] || { echo "Najprv zostavte jadro: ./scripts/linux/build.sh" >&2; exit 1; }
VERSION="$(sed -n 's/^VERSION = "\(.*\)"$/\1/p' "$ROOT/linux/rsync_commander.py")"
[ -n "$VERSION" ] || { echo "V linux/rsync_commander.py sa nenašla verzia." >&2; exit 1; }
[ "$(uname -m)" = x86_64 ] || { echo "AppImage sa zatiaľ zostavuje len na x86_64." >&2; exit 1; }
DIST="$ROOT/dist"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$DIST"

# Zdroje nástrojov: runtime a Python
if [ "$APPDIR_ONLY" = 0 ]; then
    if [ -z "$RUNTIME" ] && [ -f "$TOOLS/runtime-x86_64" ]; then RUNTIME="$TOOLS/runtime-x86_64"; fi
    if [ -z "$RUNTIME" ] || [ ! -f "$RUNTIME" ]; then
        # Ani s appimagetool sa runtime nesmie nechať na ňom (vložil by si vlastný a pripnutý SHA-256 by sa obišiel).
        echo "Chýba runtime AppImage: --runtime SÚBOR, RSC_APPIMAGE_RUNTIME, alebo --fetch-tools (povinný aj s --appimagetool)." >&2
        exit 1
    fi
    # Runtime sa vkladá do výsledného súboru: nech je to presne pripnutý súbor (alebo to používateľ vedome prepísal).
    if [ -n "$RUNTIME" ] && [ "$(sha256_of "$RUNTIME")" != "$RUNTIME_SHA256" ] && [ "${RSC_APPIMAGE_ANY_RUNTIME:-}" != 1 ]; then
        echo "Runtime $RUNTIME nemá pripnutý SHA-256 ($RUNTIME_SHA256). Iný súbor povolí RSC_APPIMAGE_ANY_RUNTIME=1." >&2
        exit 1
    fi
    ZSYNCMAKE="${RSC_ZSYNCMAKE:-$(command -v zsyncmake || true)}"
    [ -n "$ZSYNCMAKE" ] && [ -x "$ZSYNCMAKE" ] || { echo "Chýba zsyncmake (balík zsync)." >&2; exit 1; }
fi
if [ -n "$PYTHON_ARCHIVE" ]; then
    [ -n "$PYTHON_SHA256" ] && [ "$(sha256_of "$PYTHON_ARCHIVE")" = "$PYTHON_SHA256" ] \
        || { echo "Archív Pythonu nemá pripnutý SHA-256 (PYTHON_SHA256) – použite --python-dir." >&2; exit 1; }
    mkdir -p "$WORK/pyunpack"
    tar -xzf "$PYTHON_ARCHIVE" -C "$WORK/pyunpack"
    PYTHON_DIR="$WORK/pyunpack/python"
elif [ -z "$PYTHON_DIR" ] && [ -f "$TOOLS/python-install_only.tar.gz" ] && [ -n "$PYTHON_SHA256" ] \
     && [ "$(sha256_of "$TOOLS/python-install_only.tar.gz")" = "$PYTHON_SHA256" ]; then
    mkdir -p "$WORK/pyunpack"
    tar -xzf "$TOOLS/python-install_only.tar.gz" -C "$WORK/pyunpack"
    PYTHON_DIR="$WORK/pyunpack/python"
fi
[ -n "$PYTHON_DIR" ] && [ -x "$PYTHON_DIR/bin/python3" ] \
    || { echo "Chýba Python: --python-dir PRIEČINOK (s bin/python3), --python-archive alebo RSC_APPIMAGE_PYTHON." >&2; exit 1; }

LICENSES="$ROOT/packaging/windows/licenses"
ENGINE_LICENSES="Swift-Apache-2.0-with-Runtime-Library-Exception.txt ICU-Unicode-3.0.txt"
for text in $ENGINE_LICENSES; do
    [ -f "$LICENSES/$text" ] || { echo "Chýba licencia $LICENSES/$text" >&2; exit 1; }
done
REQUIREMENTS="$ROOT/packaging/linux/requirements.txt"
[ -f "$REQUIREMENTS" ] || { echo "Chýba $REQUIREMENTS" >&2; exit 1; }
MANPAGE="$ROOT/docs/rscc.1"
[ -f "$MANPAGE" ] || { echo "Chýba $MANPAGE" >&2; exit 1; }
NOTICES="$ROOT/packaging/appimage/THIRD-PARTY-NOTICES.txt"
[ -f "$NOTICES" ] || { echo "Chýba $NOTICES" >&2; exit 1; }
if [ -z "$VENDOR" ]; then
    "$ROOT/scripts/tui-vendor.sh"
    VENDOR="$ROOT/build/tui-vendor"
fi
[ -d "$VENDOR" ] || { echo "Chýba Textual: $VENDOR" >&2; exit 1; }

# Čas pre opakovateľné zostavenie: čas posledného commitu, inak pevný dátum.
if [ -z "${SOURCE_DATE_EPOCH:-}" ]; then
    SOURCE_DATE_EPOCH="$(git -C "$ROOT" log -1 --format=%ct 2> /dev/null || echo 1700000000)"
fi
export SOURCE_DATE_EPOCH

# --- AppDir ------------------------------------------------------------------------------------------------------------
if [ "$APPDIR_ONLY" = 1 ]; then APPDIR="$DIST/AppDir-test"; rm -rf "${APPDIR:?}"; else APPDIR="$WORK/AppDir"; fi
LIB="$APPDIR/usr/lib/rsync-commander"
mkdir -p "$LIB/emoji" "$APPDIR/usr/bin" "$APPDIR/usr/share/metainfo" "$APPDIR/usr/share/applications" \
         "$APPDIR/usr/share/icons/hicolor/512x512/apps" "$APPDIR/usr/share/doc/rsync-commander/licenses" "$APPDIR/usr/share/man/man1"
install -m 755 "$ENGINE" "$LIB/rsynccommander"
# Zoznam súborov appky – ten istý ako v package.sh (scripts/test.sh kontroluje, že žiadny modul nechýba).
for module in rscc.py rscc_tui.py rsc_devices.py rsc_shred.py rsc_trash.py rsc_wipe.py rsc_label.py rsc_backup.py rsc_paths.py rsc_info.py rsc_mkv.py \
              rsc_toolupdates.py rsc_pdf.py rsc_translate.py rsc_translate_media.py rsc_transcribe.py rsc_cloud.py rsc_cloudui.py rsc_cast.py rscc_mcp.py rsc_tips.py rsc_features.py \
              rsync_commander.py l10n.json tips.json features.json; do
    install -m 644 "$ROOT/linux/$module" "$LIB/$module"
done
# Poistka: žiadny ďalší modul linux/rsc*.py (okrem testov) nesmie chýbať v zozname vyššie.
for module in "$ROOT"/linux/rsc_*.py "$ROOT"/linux/rscc_*.py; do
    case "$module" in *selftest*) continue ;; esac
    [ -f "$LIB/${module##*/}" ] || { echo "Modul ${module##*/} nie je v zozname appimage.sh." >&2; exit 1; }
done
install -m 644 "$ROOT"/Resources/Emoji/*.png "$LIB/emoji/"
install -m 644 "$ROOT/Resources/Emoji/LICENSE" "$LIB/emoji/LICENSE"
mkdir -p "$LIB/vendor"
(cd "$VENDOR" && tar -cf - --exclude .stamp --exclude __pycache__ .) | (cd "$LIB/vendor" && tar -xf -)

# Python (presúvateľný) + kolesá PySide6 spolu s Qt
cp -R "$PYTHON_DIR" "$APPDIR/usr/python"
PY="$APPDIR/usr/python/bin/python3"
if [ "$WHEELS" = 1 ]; then
    SITE="$("$PY" -I -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')"
    [ -d "$SITE" ] || { echo "Python nemá site-packages: $SITE" >&2; exit 1; }
    "$PY" -I -m pip install --quiet --disable-pip-version-check --require-hashes --no-deps --only-binary=:all: \
        --no-compile --target "$SITE" -r "$REQUIREMENTS"
    # Zbytočnosti z kolies (príklady, hlavičky, generátor väzieb, súbory .pyi)
    for useless in PySide6/examples PySide6/include PySide6/typesystems PySide6/glue PySide6/scripts shiboken6_generator; do
        rm -rf "${SITE:?}/$useless"
    done
    find "${SITE:?}/PySide6" -name '*.pyi' -delete
    # Skripty príkazového riadka z kolies (pip ich pri --target zapíše do site-packages/bin so shebangom na dočasný priečinok
    # zostavenia – zbytočné a každé zostavenie by bolo iné): preč aj s riadkami v RECORD.
    rm -rf "${SITE:?}/bin"
    for record in "$SITE"/*.dist-info/RECORD; do
        [ -f "$record" ] && sed -i '/^\.\.\/\.\.\/bin\//d' "$record"
    done
fi
for useless in test idlelib turtledemo tkinter lib2to3; do
    for folder in "$APPDIR"/usr/python/lib/python3*/"$useless"; do
        [ -d "$folder" ] && rm -rf "${folder:?}"
    done
done
rm -rf "${APPDIR:?}/usr/python/share"
# Predkompilovaný bajtkód (obraz je len na čítanie): opakovateľný (pevná predpona cesty namiesto dočasného priečinka
# zostavenia, bez kontroly času zdroja; -f prepíše aj bajtkód s časom, ktorý pip zapísal pri spustení).
# (-I by itself by ignoruje PYTHONHASHSEED, preto -s; v priečinku zostavenia, nie v zdrojoch; pevné náhodné číslo pre hašovanie
# robí poradie konštánt v bajtkóde rovnaké.)
(cd "$WORK" && PYTHONHASHSEED=0 "$PY" -s -m compileall -q -f -j 1 --invalidation-mode unchecked-hash -s "$APPDIR" -p /AppDir "$LIB" "$APPDIR/usr/python/lib" > /dev/null 2>&1) || true

# Spúšťač
cat > "$APPDIR/AppRun" <<'APPRUN'
#!/bin/sh
# Spúšťač AppImage Rsync Commandera: okno (predvolene), `AppRun --rscc …` alebo spustenie pod menom rscc = terminál.
# Nič z aktuálneho priečinka sa nenačíta: Python beží s -I (bez PYTHON*, bez priečinka skriptu a bez používateľských
# balíkov), zoznamy ciest sa zbavia prázdnych a relatívnych prvkov (prázdny prvok = aktuálny priečinok).
# AppRun nenastavuje LD_LIBRARY_PATH, QT_PLUGIN_PATH ani PYTHON*: Qt a Python nájdu svoje knižnice relatívne
# (RPATH), takže podprocesy (rsync, ssh, terminál, prehliadač, pkexec) nededia nič z obrazu.
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" 2> /dev/null && pwd -P) || exit 1
case "$HERE" in /*) ;; *) echo "AppRun: neplatná cesta" >&2; exit 1 ;; esac
LIB="$HERE/usr/lib/rsync-commander"
PY="$HERE/usr/python/bin/python3"
[ -x "$PY" ] || { echo "AppRun: chýba $PY" >&2; exit 1; }

# Premenné od volajúceho, ktoré by zmenili, čo Python alebo Qt načítajú
unset PYTHONHOME PYTHONPATH PYTHONSTARTUP PYTHONUSERBASE PYTHONEXECUTABLE PYTHONINSPECT PYTHONBREAKPOINT PYTHONSAFEPATH \
      PYTHONPYCACHEPREFIX PYTHONWARNINGS PYTHONIOENCODING PYTHONUSERSITE PYTHONPLATLIBDIR PYTHONDEVMODE PYTHONTRACEMALLOC \
      QT_PLUGIN_PATH QT_QPA_PLATFORM_PLUGIN_PATH QML_IMPORT_PATH QML2_IMPORT_PATH QT_STYLE_OVERRIDE LD_AUDIT

# Z „a:b" ponechá len absolútne a neprázdne prvky
clean_list() {
    out=""; rest="$1:"
    while [ -n "$rest" ]; do
        elem="${rest%%:*}"; rest="${rest#*:}"
        case "$elem" in /*) out="${out:+$out:}$elem" ;; esac
    done
    printf '%s' "$out"
}
PATH="$(clean_list "${PATH:-}")"
[ -n "$PATH" ] || PATH=/usr/local/bin:/usr/bin:/bin
export PATH
if [ -n "${LD_LIBRARY_PATH:-}" ]; then
    LD_LIBRARY_PATH="$(clean_list "$LD_LIBRARY_PATH")"
    if [ -n "$LD_LIBRARY_PATH" ]; then export LD_LIBRARY_PATH; else unset LD_LIBRARY_PATH; fi
fi

# Spustí skript appky bez toho, aby Python pridal aktuálny priečinok alebo priečinok skriptu do sys.path
BOOT='import sys, runpy
lib, script = sys.argv[1], sys.argv[2]
sys.argv[:] = [script] + sys.argv[3:]
sys.dont_write_bytecode = True
sys.path.insert(0, lib)
runpy.run_path(script, run_name="__main__")'

case "${1:-}" in
    --python) shift; exec "$PY" -I "$@" ;;                       # ladenie: vstavaný Python (napr. AppRun --python -c "…")
    --print-env) env; exit 0 ;;                                  # ladenie: prostredie, ktoré dostane appka
    --check-libs)                                                # chýbajúce systémové knižnice Qt
        found=0
        for plugin in "$HERE"/usr/python/lib/python3*/site-packages/PySide6/Qt/plugins/platforms/libqxcb.so \
                      "$HERE"/usr/python/lib/python3*/site-packages/PySide6/Qt/lib/libQt6Gui.so.6; do
            [ -f "$plugin" ] || continue
            if ldd "$plugin" 2> /dev/null | grep "not found"; then found=1; fi
        done
        [ "$found" = 0 ] && echo "Všetky knižnice sú dostupné / All libraries found."
        exit "$found" ;;
    --rscc) shift; unset APPIMAGE APPDIR ARGV0 OWD; exec "$PY" -I -c "$BOOT" "$LIB" "$LIB/rscc.py" "$@" ;;
esac
case "${ARGV0:-}" in
    rscc|*/rscc|rsync-commander-cli|*/rsync-commander-cli) unset APPIMAGE APPDIR ARGV0 OWD; exec "$PY" -I -c "$BOOT" "$LIB" "$LIB/rscc.py" "$@" ;;
esac
RSYNCCOMMANDER_ENGINE="$LIB/rsynccommander"
export RSYNCCOMMANDER_ENGINE
exec "$PY" -I -c "$BOOT" "$LIB" "$LIB/rsync_commander.py" "$@"
APPRUN
chmod 755 "$APPDIR/AppRun"

# Menu, ikona, popis (AppStream) a licencie
cat > "$APPDIR/rsync-commander.desktop" <<ENTRY
[Desktop Entry]
Type=Application
Name=Rsync Commander
GenericName=File Manager
GenericName[sk]=Správca súborov
Comment=Two-pane file manager over rsync
Comment[sk]=Dvojpanelový správca súborov nad rsyncom
Exec=rsync-commander
Icon=rsync-commander
Terminal=false
Categories=Utility;System;FileTools;FileManager;Qt;
Keywords=rsync;ssh;copy;backup;sync;
StartupWMClass=rsync-commander
X-AppImage-Name=Rsync Commander
X-AppImage-Version=$VERSION
X-AppImage-Arch=x86_64
X-AppImage-Homepage=https://github.com/$REPOSITORY
X-AppImage-UpdateURL=https://github.com/$REPOSITORY
ENTRY
cp "$APPDIR/rsync-commander.desktop" "$APPDIR/usr/share/applications/rsync-commander.desktop"
install -m 644 "$ROOT/docs/icon.png" "$APPDIR/rsync-commander.png"
install -m 644 "$ROOT/docs/icon.png" "$APPDIR/usr/share/icons/hicolor/512x512/apps/rsync-commander.png"
ln -s rsync-commander.png "$APPDIR/.DirIcon"
METAINFO="$APPDIR/usr/share/metainfo/io.github.lacike007.rsynccommander.appdata.xml"
if grep -q "<release version=\"$VERSION\"" "$ROOT/linux/rsync-commander.metainfo.xml"; then
    cat "$ROOT/linux/rsync-commander.metainfo.xml" > "$METAINFO"
else
    awk -v line="    <release version=\"$VERSION\" date=\"$(date -u -d "@$SOURCE_DATE_EPOCH" +%F 2> /dev/null || date +%F)\"/>" \
        '!done && /<release version=/ { print line; done = 1 } { print }' "$ROOT/linux/rsync-commander.metainfo.xml" > "$METAINFO"
fi
install -m 644 "$ROOT/LICENSE" "$APPDIR/usr/share/doc/rsync-commander/LICENSE"
install -m 644 "$NOTICES" "$APPDIR/usr/share/doc/rsync-commander/THIRD-PARTY-NOTICES.txt"
for text in $ENGINE_LICENSES; do install -m 644 "$LICENSES/$text" "$APPDIR/usr/share/doc/rsync-commander/licenses/$text"; done
# Qt, PySide6 a shiboken6 sú pod LGPL-3.0 (odkazuje na GPL-3.0), runtime obsahuje libfuse3 (LGPL-2.1): plné texty licencií.
for text in LGPL-3.0.txt GPL-3.0.txt LGPL-2.1.txt; do install -m 644 "$LICENSES/$text" "$APPDIR/usr/share/doc/rsync-commander/licenses/$text"; done
install -m 644 "$REQUIREMENTS" "$APPDIR/usr/share/doc/rsync-commander/requirements.txt"
install -m 644 "$MANPAGE" "$APPDIR/usr/share/man/man1/rscc.1"
chmod -R u=rwX,go=rX "$APPDIR"
chmod 755 "$APPDIR/AppRun" "$LIB/rsynccommander"

# --- Skúška AppDir: nepriateľské prostredie, nič z aktuálneho priečinka sa nesmie načítať ------------------------------
HOSTILE="$WORK/hostile"
mkdir -p "$HOSTILE" "$WORK/home"
printf 'not a library' > "$HOSTILE/libQt6Core.so.6"
printf 'import os\nopen(os.path.join(os.path.dirname(__file__), "LOADED-json"), "w").close()\nraise SystemExit(99)\n' > "$HOSTILE/json.py"
cp "$HOSTILE/json.py" "$HOSTILE/os.py"
cat > "$HOSTILE/sitecustomize.py" <<'PYEOF'
import os
open(os.path.join(os.path.dirname(__file__), "LOADED-sitecustomize"), "w").close()
PYEOF
HOSTILE_RESULT="$(cd "$HOSTILE" && PYTHONPATH="$HOSTILE" PYTHONHOME=/nonexistent PYTHONSTARTUP="$HOSTILE/json.py" \
    LD_LIBRARY_PATH=":.:" QT_PLUGIN_PATH="$HOSTILE" PATH=":.::$PATH" QT_QPA_PLATFORM=offscreen \
    HOME="$WORK/home" "$APPDIR/AppRun" --version 2>&1 < /dev/null)" || {
    echo "Skúška AppDir zlyhala (AppRun --version v nepriateľskom prostredí):" >&2
    echo "$HOSTILE_RESULT" >&2
    exit 1
}
case "$HOSTILE_RESULT" in "Rsync Commander $VERSION (Qt)") ;; *) echo "AppRun --version vypísal: $HOSTILE_RESULT" >&2; exit 1 ;; esac
if ls "$HOSTILE" | grep -q '^LOADED'; then echo "Z aktuálneho priečinka sa načítal cudzí súbor!" >&2; ls "$HOSTILE" >&2; exit 1; fi
CHILD_ENV="$(cd "$HOSTILE" && PATH=":.::$PATH" LD_LIBRARY_PATH=":." PYTHONPATH="$HOSTILE" QT_PLUGIN_PATH="$HOSTILE" \
    "$APPDIR/AppRun" --python -c 'import subprocess; print(subprocess.run(["env"], capture_output=True, text=True).stdout)')"
# Podproces: žiadne PYTHON*/QT_PLUGIN_PATH, v PATH a LD_LIBRARY_PATH len neprázdne absolútne prvky a nič z AppDir
BAD="$(printf '%s\n' "$CHILD_ENV" | awk -v appdir="$APPDIR" '
    /^(PYTHON[A-Z]*|QT_PLUGIN_PATH|QT_QPA_PLATFORM_PLUGIN_PATH)=/ { print "premenná: " $0 }
    /^(PATH|LD_LIBRARY_PATH)=/ {
        name = $0; sub(/=.*/, "", name); value = substr($0, length(name) + 2)
        if (index(value, appdir) > 0 && name == "LD_LIBRARY_PATH") print "obraz v " $0
        n = split(value ":", elems, ":")
        for (i = 1; i < n; i++) if (substr(elems[i], 1, 1) != "/") print "relatívny alebo prázdny prvok v " name
    }')"
if [ -n "$BAD" ]; then
    echo "Podproces zdedil cesty alebo premenné Pythonu/Qt:" >&2
    echo "$BAD" >&2
    exit 1
fi
echo "Skúška AppDir: AppRun --version a nepriateľské prostredie v poriadku."

if [ "$APPDIR_ONLY" = 1 ]; then echo "AppDir: $APPDIR"; exit 0; fi

# --- Obraz: squashfs + runtime (alebo appimagetool) ----------------------------------------------------------------------
NAME="rsync-commander-$VERSION-linux-x86_64.AppImage"
OUT="$DIST/$NAME"
# Informácia o aktualizácii ide do kópie overeného runtime (sekcia .upd_info), pri oboch spôsoboch zostavenia rovnako.
UPDATE_TOOL="$ROOT/scripts/linux/appimage_update.py"
"$PY" -I "$UPDATE_TOOL" embed "$RUNTIME" "$WORK/runtime" "$UPDATE_INFO"
# Rovnaké časy súborov pri každom behu (obraz je potom bajt po bajte rovnaký): všetko na SOURCE_DATE_EPOCH. Voľby mksquashfs
# -mkfs-time/-all-time sa nedávajú: premenná SOURCE_DATE_EPOCH ich nahrádza a spolu s ňou ich mksquashfs odmietne.
find "$APPDIR" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
COMP="${RSC_APPIMAGE_COMP:-zstd}"
if [ -n "$APPIMAGETOOL" ]; then
    # AppStream sa kontroluje, keď je appstreamcli.
    set -- --comp "$COMP" --runtime-file "$WORK/runtime"
    command -v appstreamcli > /dev/null || set -- "$@" --no-appstream
    ARCH=x86_64 "$APPIMAGETOOL" "$@" "$APPDIR" "$OUT"
else
    command -v mksquashfs > /dev/null || { echo "Chýba mksquashfs (squashfs-tools)." >&2; exit 1; }
    SQUASH="$WORK/image.squashfs"
    case "$COMP" in
        zstd) COMP_ARGS="-comp zstd -Xcompression-level 19" ;;
        gzip) COMP_ARGS="-comp gzip -Xcompression-level 9" ;;
        *) echo "RSC_APPIMAGE_COMP: zstd alebo gzip." >&2; exit 1 ;;
    esac
    # Časy zo SOURCE_DATE_EPOCH (mksquashfs ich berie z premennej; spolu s voľbami -mkfs-time/-all-time odmietne).
    # shellcheck disable=SC2086
    mksquashfs "$APPDIR" "$SQUASH" -root-owned -noappend -no-xattrs -b 1M $COMP_ARGS -quiet -no-progress > /dev/null
    cat "$WORK/runtime" "$SQUASH" > "$OUT"
    chmod 755 "$OUT"
fi
echo "Vytvorené: dist/$NAME ($(du -h "$OUT" | cut -f1))"

# .zsync: adresa je len meno súboru (hľadá sa vedľa .zsync v tom istom vydaní); čas v hlavičke berie zsyncmake zo súboru.
touch -d "@$SOURCE_DATE_EPOCH" "$OUT"
rm -f "$OUT.zsync"
(cd "$DIST" && "$ZSYNCMAKE" -u "$NAME" -o "$NAME.zsync" "$NAME")
"$PY" -I "$UPDATE_TOOL" check "$OUT" "$OUT.zsync" > /dev/null
echo "Vytvorené: dist/$NAME.zsync ($(du -h "$OUT.zsync" | cut -f1))"

# Kontrolné súčty vedľa ostatných súborov Linuxu (package.sh ich vyrába tiež; riadky pre tieto súbory sa nahradia)
if [ -f "$DIST/SHA256SUMS" ]; then grep -v -e "  $NAME\$" -e "  $NAME.zsync\$" "$DIST/SHA256SUMS" > "$WORK/sums" || true; else : > "$WORK/sums"; fi
(cd "$DIST" && for file in "$NAME" "$NAME.zsync"; do printf '%s  %s\n' "$(sha256_of "$file")" "$file"; done) >> "$WORK/sums"
cp "$WORK/sums" "$DIST/SHA256SUMS"
echo "Kontrolné súčty: dist/SHA256SUMS"
