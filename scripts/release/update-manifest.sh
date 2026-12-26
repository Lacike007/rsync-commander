#!/bin/sh
# Podpísaný manifest pre aktualizáciu jedným klikom (zatiaľ Windows). Spúšťa sa pri vydaní nad priečinkom
# so súbormi na nahratie; výsledok sa nahrá do vydania spolu s nimi:
#   ./scripts/release/update-manifest.sh <priečinok vydania> <verzia> <tool-minimums.json | --no-minimums>
#   → rsync-commander-update.json a rsync-commander-update.json.sig (Ed25519, base64)
# Appka manifest stiahne z posledného vydania, overí podpis verejným kľúčom, ktorý nesie v sebe, a inštalátor
# nainštaluje len vtedy, keď jeho SHA-256 sedí s manifestom. Súkromný kľúč je len u vydavateľa:
# ~/.config/rsync-commander-release/update-signing/private.pem (a zaheslovaná záloha). Bez neho nové vydanie
# aktualizáciu jedným klikom neponúkne – len stránku vydania. Kľúč je zaheslovaný (protect-key.sh):
# openssl sa na heslo spýta pri podpise, preto sa skript spúšťa v Termináli.
#
# Tretí argument (povinný): súbor JSON s najnižšími bezpečnými verziami pomocných nástrojov. Dostane sa do podpísaného
# manifestu ako pole "tool_minimums" (appka ho číta len z manifestu s platným podpisom a minimá len ZVYŠUJE; staré appky
# pole ignorujú). Tvar: {"ghostscript": {"min": "10.4.0", "reason_sk": "…", "reason_en": "…", "block": true}}
# Povolené nástroje: ghostscript qpdf ffmpeg 7zip mkvtoolnix libreoffice tesseract rsync rclone; "block" smie byť pravda
# len pri tých, čo otvárajú cudzie súbory (všetky okrem rsync a rclone). Zlý súbor = skript skončí chybou, nič sa nepodpíše.
# Minimá NIE SÚ kumulatívne: appka číta zoznam z posledného vydania, takže ho treba pri každom vydaní znova priložiť (alebo
# výslovne dať --no-minimums / RSC_TOOL_MINIMUMS=none).
set -eu
DIR="$1"
VERSION="$2"
MINIMUMS="${3:-${RSC_TOOL_MINIMUMS:-}}"
# Minimá nie sú kumulatívne (každé vydanie nesie vlastný zoznam; appka berie zoznam z POSLEDNÉHO vydania), preto sa nesmú
# potichu vynechať: bez súboru treba výslovne --no-minimums (alebo RSC_TOOL_MINIMUMS=none).
if [ -z "$MINIMUMS" ]; then
    echo "Chýba súbor s najnižšími verziami nástrojov (tretí argument alebo RSC_TOOL_MINIMUMS)." >&2
    echo "Minimá nie sú kumulatívne: nové vydanie bez zoznamu zruší minimá z predchádzajúceho. Preneste zoznam z minulého vydania," >&2
    echo "alebo dajte výslovne --no-minimums (RSC_TOOL_MINIMUMS=none), ak ich vydanie naozaj nemá niesť." >&2
    exit 1
fi
case "$MINIMUMS" in --no-minimums|none) MINIMUMS="" ;; esac
[ -z "$MINIMUMS" ] || [ -f "$MINIMUMS" ] || { echo "Chýba súbor s minimami $MINIMUMS" >&2; exit 1; }
KEY="${RSC_UPDATE_KEY:-$HOME/.config/rsync-commander-release/update-signing/private.pem}"
OPENSSL="$(command -v /opt/homebrew/bin/openssl || command -v openssl)"
SETUP="rsync-commander-$VERSION-windows-x64-setup.exe"
[ -f "$DIR/$SETUP" ] || { echo "Chýba $DIR/$SETUP" >&2; exit 1; }
# Windows ARM64: x64 ostáva pod kľúčmi "windows", "windows-portable", "windows-cli-portable" (staré appky ich hľadajú
# presne tam), ARM64 má vlastné "windows-arm64", "windows-arm64-portable", "windows-arm64-cli-portable". Podpísané
# sú oba druhy. Vydanie bez ARM64 (RSC_NO_ARM64=1) vyrobí manifest bez týchto kľúčov – appka pre ARM64 vtedy
# oznámi, že inštalátor pre jej architektúru nie je.
# AppImage hľadá novú verziu cez .zsync v poslednom vydaní a AppImageUpdate overuje podpis: vydanie s AppImage musí mať .zsync,
# ktorý patrí práve k tomuto súboru, a platný podpis zverejneným kľúčom (scripts/linux/appimage-sign.sh, na Linuxe pred týmto
# skriptom). RSC_APPIMAGE_PUBLIC_KEY = iný verejný kľúč, len pre testy.
APPIMAGE="$DIR/rsync-commander-$VERSION-linux-x86_64.AppImage"
SOURCE="$(cd "$(dirname "$0")/../.." && pwd)"
if [ -f "$APPIMAGE" ]; then
    python3 -I "$SOURCE/scripts/linux/appimage_update.py" check "$APPIMAGE" "$APPIMAGE.zsync" \
        "${RSC_APPIMAGE_PUBLIC_KEY:-$SOURCE/linux/apt/rsync-commander.gpg}" > /dev/null || exit 1
fi
ARM64="${RSC_NO_ARM64:+0}"
ARM64="${ARM64:-1}"
[ -f "$KEY" ] || { echo "Chýba podpisový kľúč $KEY" >&2; exit 1; }
# Podpísané sú aj súčty pre Linux a macOS (všetky musia byť v priečinku): podľa nich ich overuje inštalácia jedným príkazom
# (scripts/get.sh), ktorá verejný kľúč nesie v sebe – podvrhnuté súbory vo vydaní tak neprejdú.
python3 - "$DIR" "$VERSION" "$SETUP" "$ARM64" "$MINIMUMS" <<'PY'
import hashlib, json, os, re, sys
folder, version, setup, arm64, minimums_file = sys.argv[1:6]
names = {"windows": setup, "linux": f"rsync-commander-{version}-linux-x86_64.tar.gz",
         "deb": f"rsync-commander_{version}_all.deb", "deb-cli": f"rsync-commander-cli_{version}_amd64.deb", "macos": "RsyncCommander.zip",
         "windows-portable": f"rsync-commander-{version}-windows-x64-portable.zip",
         "linux-portable": f"rsync-commander-{version}-linux-x86_64-portable.tar.gz",
         "windows-cli-portable": f"rsync-commander-{version}-windows-x64-cli-portable.zip",
         "linux-cli-portable": f"rsync-commander-{version}-linux-x86_64-cli-portable.tar.gz"}
if arm64 == "1":
    names.update({"windows-arm64": f"rsync-commander-{version}-windows-arm64-setup.exe",
                  "windows-arm64-portable": f"rsync-commander-{version}-windows-arm64-portable.zip",
                  "windows-arm64-cli-portable": f"rsync-commander-{version}-windows-arm64-cli-portable.zip"})
# AppImage (Linux): do manifestu ide, len keď je vo vydaní (zostavuje sa v CI, až keď je pripnutý Python).
appimage = f"rsync-commander-{version}-linux-x86_64.AppImage"
if os.path.isfile(f"{folder}/{appimage}"):
    names["appimage"] = appimage
missing = [name for name in names.values() if not os.path.isfile(f"{folder}/{name}")]
if missing:
    # get.sh od 2.8 bez podpísaného súčtu inštaláciu odmietne – manifest musí pokryť všetky súbory.
    sys.exit(f"V {folder} chýba: " + ", ".join(missing))
digests = {kind: hashlib.sha256(open(f"{folder}/{name}", "rb").read()).hexdigest() for kind, name in names.items()}
manifest = {"app": "rsync-commander", "version": version, "files": names, "sha256": digests}
if minimums_file:
    # Rovnaké pravidlá ako v appke (linux/rsc_toolupdates.py parse_tool_minimums), ale prísnejšie: zlý záznam vydanie zastaví.
    ids = {"ghostscript", "qpdf", "ffmpeg", "7zip", "mkvtoolnix", "libreoffice", "tesseract", "rsync", "rclone"}
    blockable = ids - {"rsync", "rclone"}
    try:
        minimums = json.load(open(minimums_file, encoding="utf-8"))
    except (OSError, ValueError) as error:
        sys.exit(f"Súbor s minimami sa nedá prečítať: {error}")
    if not isinstance(minimums, dict) or not minimums or len(minimums) > 32:
        sys.exit("Súbor s minimami musí byť neprázdny objekt (najviac 32 nástrojov)")
    for tool, entry in minimums.items():
        if tool not in ids:
            sys.exit(f"Neznámy nástroj v minimách: {tool!r} (povolené: {', '.join(sorted(ids))})")
        if not isinstance(entry, dict) or set(entry) - {"min", "reason_sk", "reason_en", "block"}:
            sys.exit(f"{tool}: záznam smie mať len min, reason_sk, reason_en, block")
        if not isinstance(entry.get("min"), str) or not re.fullmatch(r"[0-9]{1,4}(\.[0-9]{1,4}){0,3}", entry["min"]):
            sys.exit(f"{tool}: min musí byť číslo verzie ako 10.4.0")
        for key in ("reason_sk", "reason_en"):
            text = entry.get(key, "")
            if not isinstance(text, str) or len(text) > 160 or not text.isprintable() or re.search(r"[<>&]", text):
                sys.exit(f"{tool}: {key} musí byť obyčajný text do 160 znakov bez <, > a &")
        if "block" in entry and (not isinstance(entry["block"], bool) or (entry["block"] and tool not in blockable)):
            sys.exit(f"{tool}: block musí byť true/false a true smie byť len pri nástrojoch, čo otvárajú cudzie súbory")
    manifest["tool_minimums"] = minimums
open(f"{folder}/rsync-commander-update.json", "w", encoding="utf-8").write(json.dumps(manifest, indent=1) + "\n")
PY
"$OPENSSL" pkeyutl -sign -rawin -inkey "$KEY" -in "$DIR/rsync-commander-update.json" -out "$DIR/update.sig.bin"
base64 < "$DIR/update.sig.bin" | tr -d '\n' > "$DIR/rsync-commander-update.json.sig"
# Kontrola verejným kľúčom – tým istým, ktorý nesie appka.
"$OPENSSL" pkeyutl -verify -rawin -pubin -inkey "$(dirname "$KEY")/public.pem" -in "$DIR/rsync-commander-update.json" \
    -sigfile "$DIR/update.sig.bin" > /dev/null
rm -f "$DIR/update.sig.bin"
cat "$DIR/rsync-commander-update.json"
# Upozornenia až za výpisom manifestu, aby ich nebolo možné prehliadnuť.
[ -f "$APPIMAGE" ] || echo "UPOZORNENIE: v manifeste CHÝBA AppImage (${APPIMAGE##*/} nie je v $DIR)." >&2
[ "$ARM64" = 1 ] || \
    echo "UPOZORNENIE: v manifeste CHÝBAJÚ súbory pre Windows ARM64 (RSC_NO_ARM64) – ARM64 appka nedostane aktualizáciu." >&2
