#!/bin/sh
# Zdrojové kódy balíkov MSYS2 pribalených vo Windows inštalátore (rsync, bash, coreutils, msys2-runtime,
# libiconv, libintl, libidn2, gcc-libs…), aby sa dali priložiť ku každému vydaniu vedľa inštalátora
# (GPL/LGPL: zodpovedajúci zdrojový kód; repo.msys2.org staré archívy časom maže).
#   ./scripts/release/gpl-sources.sh <priečinok vydania> [VERSIONS.txt]
# Zoznam balíkov berie z <priečinok vydania>/rsync-commander-windows-packages.txt (kópia
# build\windows\RsyncCommander\tools\VERSIONS.txt, ktorú vyrobí scripts/windows/bundle-tools.sh a CI ju dá
# do artefaktu rsync-commander-windows-setup), alebo z cesty v druhom argumente. Ak je v priečinku aj
# rsync-commander-windows-arm64-packages.txt (zoznam z ARM64 zostavenia – tie isté x64 balíky MSYS2, na ARM64
# emulované), berú sa zdroje z oboch zoznamov, takže ku každému inštalátoru vo vydaní sú zdroje presne jeho balíkov.
# Výsledok: <priečinok vydania>/sources/*.src.tar.zst a sources/SHA256SUMS-sources.txt. Ktorýkoľvek chýbajúci
# archív skript zastaví (kód 1) – vydanie bez zdrojov nevydávať.
# Nahratie: do samostatného repozitára Lacike007/rsync-commander-sources (vydanie appky ostáva prehľadné,
# GPL dovoľuje zdroje na inom mieste, ak je pri inštalátore jasný odkaz – ten ide do poznámok vydania):
#   gh release create v<verzia> -R Lacike007/rsync-commander-sources --title "Sources for Rsync Commander <verzia>" \
#       --notes "…" <priečinok vydania>/sources/*
set -eu
DIR="${1:?použitie / usage: gpl-sources.sh <priečinok vydania> [VERSIONS.txt]}"
LIST="${2:-$DIR/rsync-commander-windows-packages.txt}"
[ -f "$LIST" ] || { echo "Chýba zoznam balíkov $LIST / package list missing" >&2; exit 1; }
BASE="https://repo.msys2.org/msys/sources/"
OUT="$DIR/sources"
mkdir -p "$OUT"
if command -v sha256sum > /dev/null; then SHA="sha256sum"; else SHA="shasum -a 256"; fi

# Riadky „    https://repo.msys2.org/msys/sources/<base>-<verzia>.src.tar.zst“ z VERSIONS.txt (bez duplicít).
LISTS="$LIST"
[ -f "$DIR/rsync-commander-windows-arm64-packages.txt" ] && [ -z "${2:-}" ] && LISTS="$LIST $DIR/rsync-commander-windows-arm64-packages.txt"
# shellcheck disable=SC2086
URLS="$(cat $LISTS | sed -n 's|^[[:space:]]*\(https://repo\.msys2\.org/msys/sources/[A-Za-z0-9._+-]*\.src\.tar\.zst\)[[:space:]]*$|\1|p' | sort -u)"
[ -n "$URLS" ] || { echo "V $LIST nie je žiadny zdrojový archív MSYS2 / no source archives listed" >&2; exit 1; }

FAILED=""
for url in $URLS; do
    name="${url#"$BASE"}"
    case "$name" in */*|.*|"") echo "Podozrivé meno súboru: $name" >&2; exit 1 ;; esac
    if [ -s "$OUT/$name" ]; then
        echo "ok    $name (už stiahnutý)"
        continue
    fi
    if curl -fsSL --retry 3 -o "$OUT/$name.part" "$url"; then
        mv "$OUT/$name.part" "$OUT/$name"
        echo "ok    $name"
    else
        rm -f "$OUT/$name.part"
        echo "CHÝBA / MISSING  $url" >&2
        FAILED="$FAILED $name"
    fi
done
if [ -n "$FAILED" ]; then
    echo "Nepodarilo sa stiahnuť zdroje:$FAILED" >&2
    echo "Starší archív už MSYS2 možno zmazal – hľadajte ho v zrkadlách alebo zostavte inštalátor nanovo s aktuálnymi balíkmi." >&2
    exit 1
fi
# macOS appka: GNU rsync zostavený z nezmeneného archívu + skript, ktorým sa zostavuje (GPL: aj ten patrí k zdrojom).
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VERSION="$(sed -n 's/^VERSION=//p' "$ROOT/scripts/mac-rsync.sh")"
WANT="$(sed -n 's/^SHA256=//p' "$ROOT/scripts/mac-rsync.sh")"
TAR="rsync-$VERSION.tar.gz"
if [ -f "$ROOT/build/mac-rsync/source/$TAR" ]; then
    cp "$ROOT/build/mac-rsync/source/$TAR" "$OUT/$TAR"
else
    curl -fsSL --proto '=https' --retry 3 --connect-timeout 20 --max-time 600 -o "$OUT/$TAR" "https://download.samba.org/pub/rsync/src/$TAR"
fi
[ "$($SHA "$OUT/$TAR" | cut -d' ' -f1)" = "$WANT" ] || { echo "SHA-256 $TAR nesedí s scripts/mac-rsync.sh" >&2; exit 1; }
cp "$ROOT/scripts/mac-rsync.sh" "$OUT/rsync-macos-build.sh"
cp "$ROOT/packaging/mac-rsync/mtime-after-rename.patch" "$OUT/"
cp "$ROOT/packaging/mac-rsync/rsync-release-key.asc" "$OUT/rsync-release-key.asc"
echo "ok    $TAR (macOS) + rsync-macos-build.sh"
(cd "$OUT" && $SHA -- *.src.tar.zst "$TAR" rsync-macos-build.sh mtime-after-rename.patch rsync-release-key.asc > SHA256SUMS-sources.txt)
echo "Hotovo: $(echo "$URLS" | wc -l | tr -d ' ') archívov v $OUT, súčty v $OUT/SHA256SUMS-sources.txt"
echo "Nahrať / upload:  gh release create v<verzia> -R Lacike007/rsync-commander-sources --title \"Sources for Rsync Commander <verzia>\" --notes \"…\" \"$OUT\"/*"
