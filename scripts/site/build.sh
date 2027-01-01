#!/bin/sh
# Zostaví webovú stránku projektu (site/) do zadaného priečinka: doplní verziu a odtlačok kľúča apt repozitára
# a pribalí snímky obrazovky z docs/screenshots. Volá ho scripts/linux/apt-repo.sh (stránka je koreň gh-pages
# spolu s apt repozitárom); na náhľad ho možno spustiť aj samostatne:
#
#   ./scripts/site/build.sh                      → build/site-preview (otvoriť build/site-preview/index.html)
#   ./scripts/site/build.sh <priečinok> [verzia] [odtlačok kľúča]
#
# Stránka nenačítava nič z iných webov (žiadne cudzie písma ani skripty) – Content-Security-Policy to vynucuje.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/build/site-preview}"
VERSION="${2:-$(sed -n 's/^VERSION = "\(.*\)"$/\1/p' "$ROOT/linux/rsync_commander.py")}"
KEY="${3:-7F315B667CEBC34F2885D1167FFC8235A57362CD}"
printf '%s' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "Zlá verzia: $VERSION" >&2; exit 1; }
printf '%s' "$KEY" | grep -Eq '^[0-9A-F]{40}$' || { echo "Zlý odtlačok kľúča: $KEY" >&2; exit 1; }

LANGS="sk cs fr es pl"   # angličtina je koreň stránky; snímky sú v docs/screenshots/<jazyk>
PAGES="index.html features.html privacy.html"
for lang in $LANGS; do mkdir -p "$OUT/$lang"; PAGES="$PAGES $lang/index.html $lang/features.html"; done
mkdir -p "$OUT/assets/screenshots" "$OUT/assets/flags"
for page in $PAGES; do
    sed -e "s/@VERSION@/$VERSION/g" -e "s/@KEY@/$KEY/g" "$ROOT/site/$page" > "$OUT/$page"
    if grep -q '@[A-Z]*@' "$OUT/$page"; then echo "Nedoplnená značka v $page" >&2; exit 1; fi
done
cp "$ROOT/site/style.css" "$ROOT/site/site.js" "$OUT/assets/"
cp "$ROOT"/site/flags/*.svg "$OUT/assets/flags/"
cp "$ROOT/docs/icon.png" "$OUT/assets/icon.png"
cp "$ROOT/docs/social-preview.png" "$OUT/assets/social-preview.png"
for lang in en $LANGS; do
    rm -rf "$OUT/assets/screenshots/$lang"
    cp -R "$ROOT/docs/screenshots/$lang" "$OUT/assets/screenshots/"
done
# Každý obrázok, na ktorý stránka odkazuje, musí existovať.
for page in $PAGES; do
    dir="$(dirname "$OUT/$page")"
    for ref in $(grep -o 'src="[^"]*"' "$OUT/$page" | sed 's/^src="//; s/"$//'); do
        [ -f "$dir/$ref" ] || { echo "Chýba $ref (z $page)" >&2; exit 1; }
    done
done
echo "Stránka je v $OUT (verzia $VERSION)."
