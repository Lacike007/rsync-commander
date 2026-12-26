#!/bin/sh
# Skúška scripts/release/update-manifest.sh s odhodeným kľúčom (nie vydavateľským): manifest s poľom tool_minimums a bez neho,
# zlé minimá zastavia vydanie, podpis sedí a staré čítanie (get.sh: grep/awk) manifest s novým poľom ešte vie prečítať.
#   sh scripts/testing/update_manifest_test.sh
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OPENSSL="$(command -v /opt/homebrew/bin/openssl || command -v openssl)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/rsc-manifest-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
failed=0
ok() { echo "ok    $1"; }
bad() { echo "FAIL  $1"; failed=$((failed + 1)); }

mkdir "$WORK/key" "$WORK/rel"
"$OPENSSL" genpkey -algorithm ed25519 -out "$WORK/key/private.pem" 2> /dev/null
"$OPENSSL" pkey -in "$WORK/key/private.pem" -pubout -out "$WORK/key/public.pem"
V=9.9.9
for name in "rsync-commander-$V-windows-x64-setup.exe" "rsync-commander-$V-linux-x86_64.tar.gz" "rsync-commander_${V}_all.deb" \
    "rsync-commander-cli_${V}_amd64.deb" RsyncCommander.zip "rsync-commander-$V-windows-x64-portable.zip" \
    "rsync-commander-$V-linux-x86_64-portable.tar.gz" "rsync-commander-$V-windows-x64-cli-portable.zip" \
    "rsync-commander-$V-linux-x86_64-cli-portable.tar.gz" "rsync-commander-$V-windows-arm64-setup.exe" \
    "rsync-commander-$V-windows-arm64-portable.zip" "rsync-commander-$V-windows-arm64-cli-portable.zip"; do
    echo "x" > "$WORK/rel/$name"
done
export RSC_UPDATE_KEY="$WORK/key/private.pem"

verify() {  # verify <manifest> <podpis base64>
    base64 -d < "$2" > "$WORK/sig.bin" 2> /dev/null || base64 -D < "$2" > "$WORK/sig.bin"
    "$OPENSSL" pkeyutl -verify -rawin -pubin -inkey "$WORK/key/public.pem" -in "$1" -sigfile "$WORK/sig.bin" > /dev/null 2>&1
}

# 1. bez minimov: pole v manifeste nie je (vydanie ako doteraz)
if sh "$ROOT/scripts/release/update-manifest.sh" "$WORK/rel" "$V" > /dev/null 2>&1; then bad "bez tretieho argumentu vydanie prešlo"; else ok "bez zoznamu minim a bez --no-minimums sa vydanie zastaví"; fi
[ ! -e "$WORK/rel/rsync-commander-update.json.sig" ] && ok "zastavené vydanie nevytvorilo podpis" || bad "podpis vznikol"
sh "$ROOT/scripts/release/update-manifest.sh" "$WORK/rel" "$V" --no-minimums > /dev/null
if ! grep -q tool_minimums "$WORK/rel/rsync-commander-update.json" && verify "$WORK/rel/rsync-commander-update.json" "$WORK/rel/rsync-commander-update.json.sig"; then
    ok "bez minim: manifest bez poľa, podpis sedí"
else bad "bez minim"; fi

RSC_TOOL_MINIMUMS=none sh "$ROOT/scripts/release/update-manifest.sh" "$WORK/rel" "$V" > /dev/null && ! grep -q tool_minimums "$WORK/rel/rsync-commander-update.json" \
    && ok "RSC_TOOL_MINIMUMS=none = vydanie bez minim" || bad "RSC_TOOL_MINIMUMS=none"

# 2. s minimami
cat > "$WORK/min.json" <<'JSON'
{"ghostscript": {"min": "10.4.0", "reason_sk": "diera v gs", "reason_en": "hole in gs", "block": true}, "ffmpeg": {"min": "7.1"}}
JSON
sh "$ROOT/scripts/release/update-manifest.sh" "$WORK/rel" "$V" "$WORK/min.json" > /dev/null
M="$WORK/rel/rsync-commander-update.json"
python3 -I - "$M" <<'PY' && ok "s minimami: pole tool_minimums je v manifeste" || bad "s minimami: pole chýba alebo má zlý tvar"
import json, sys
data = json.load(open(sys.argv[1]))
assert data["tool_minimums"]["ghostscript"]["min"] == "10.4.0" and data["tool_minimums"]["ghostscript"]["block"] is True
assert data["app"] == "rsync-commander" and data["version"] == "9.9.9" and set(data["sha256"]) >= {"macos", "linux", "windows"}
PY
verify "$M" "$WORK/rel/rsync-commander-update.json.sig" && ok "s minimami: podpis sedí (pole je v podpísanom obsahu)" || bad "s minimami: podpis nesedí"
cp "$M" "$WORK/tampered.json"
sed 's/"10.4.0"/"1.0.0"/' "$WORK/tampered.json" > "$WORK/tampered2.json"
verify "$WORK/tampered2.json" "$WORK/rel/rsync-commander-update.json.sig" && bad "zmenené minimum prešlo podpisom" || ok "zmenené minimum podpis zruší"

# 3. staré čítanie manifestu v get.sh (awk na blok sha256, grep na verziu) nové pole nezmýli
grep -qF "\"version\": \"$V\"" "$M" && ok "get.sh: verzia sa nájde" || bad "get.sh: verzia"
digest="$(awk -v kind='"macos":' '/"sha256": \{/ { block = 1; next } block && /\}/ { block = 0 }
    block && $1 == kind { gsub(/[",]/, "", $2); print $2 }' "$M")"
[ "$(printf '%s' "$digest" | wc -c | tr -d ' ')" = 64 ] && ok "get.sh: súčet pre macos sa nájde aj s poľom tool_minimums" || bad "get.sh: súčet ($digest)"

# 4. zlé súbory s minimami zastavia vydanie a nič nepodpíšu
reject() {  # reject <popis> <obsah JSON>
    rm -f "$WORK/rel/rsync-commander-update.json" "$WORK/rel/rsync-commander-update.json.sig"
    printf '%s' "$2" > "$WORK/bad.json"
    if sh "$ROOT/scripts/release/update-manifest.sh" "$WORK/rel" "$V" "$WORK/bad.json" > /dev/null 2>&1; then bad "$1 prešlo"
    elif [ -e "$WORK/rel/rsync-commander-update.json.sig" ]; then bad "$1: vznikol podpis"
    else ok "$1: vydanie sa zastaví"; fi
}
reject "neznámy nástroj" '{"evil": {"min": "1.0"}}'
reject "zlé číslo verzie" '{"ghostscript": {"min": "10.4-beta"}}'
reject "chýba min" '{"ghostscript": {"block": true}}'
reject "block pri rclone" '{"rclone": {"min": "1.70", "block": true}}'
reject "dôvod so značkou" '{"ghostscript": {"min": "10.4", "reason_en": "<b>x</b>"}}'
reject "dlhý dôvod" "{\"ghostscript\": {\"min\": \"10.4\", \"reason_en\": \"$(printf 'x%.0s' $(seq 1 161))\"}}"
reject "cudzí kľúč v zázname" '{"ghostscript": {"min": "10.4", "evil": 1}}'
reject "prázdny objekt" '{}'
reject "nie je objekt" '[1]'
reject "nie je JSON" 'nie json'
rm -f "$WORK/rel/rsync-commander-update.json" "$WORK/rel/rsync-commander-update.json.sig"
if sh "$ROOT/scripts/release/update-manifest.sh" "$WORK/rel" "$V" "$WORK/neexistuje.json" > /dev/null 2>&1; then bad "chýbajúci súbor prešiel"; else ok "chýbajúci súbor s minimami zastaví vydanie"; fi

# 5. upozornenie, keď v manifeste chýba AppImage alebo ARM64
warn="$(sh "$ROOT/scripts/release/update-manifest.sh" "$WORK/rel" "$V" --no-minimums 2>&1 > /dev/null)"
case "$warn" in *AppImage*) ok "chýbajúci AppImage: upozornenie" ;; *) bad "bez upozornenia na AppImage" ;; esac
case "$warn" in *ARM64*) bad "upozornenie na ARM64, hoci je v manifeste" ;; *) ok "s ARM64 bez upozornenia naň" ;; esac
# Skúšobný AppImage s platným podpisom skúšobným kľúčom.
RSC_APPIMAGE_PUBLIC_KEY="$WORK/appimage-key.gpg"
export RSC_APPIMAGE_PUBLIC_KEY
python3 - "$ROOT" "$WORK/rel/rsync-commander-$V-linux-x86_64.AppImage" "$RSC_APPIMAGE_PUBLIC_KEY" <<'PY'
import base64, hashlib, os, sys
root, path, key = sys.argv[1:]
sys.dont_write_bytecode = True
sys.path.insert(0, root + "/scripts/linux")
import appimage_update as u
open(key, "wb").write(base64.b64decode(u.SAMPLE_KEY))
name = os.path.basename(path)
def write(target, data):
    open(target, "wb").write(data)
    header = f"zsync: 0.6.2\nFilename: {name}\nLength: {len(data)}\nURL: {name}\nSHA-1: {hashlib.sha1(data).hexdigest()}\n\n"
    open(target + ".zsync", "wb").write(header.encode())
signed = u.signed_sample()
write(path, signed)
# Tie isté sekcie podpisu, ale iný obsah; .zsync k nemu sedí
write(path + ".changed", signed + b"x")
write(path + ".unsigned", u.embed(u.sample(), u.SAMPLE_UPDATE))
PY
warn="$(RSC_NO_ARM64=1 sh "$ROOT/scripts/release/update-manifest.sh" "$WORK/rel" "$V" --no-minimums 2>&1 > /dev/null)"
case "$warn" in *ARM64*) ok "vydanie bez ARM64: upozornenie" ;; *) bad "bez upozornenia na ARM64: $warn" ;; esac
case "$warn" in *AppImage*) bad "upozornenie na AppImage, hoci je v manifeste" ;; *) ok "s podpísaným AppImage bez upozornenia naň" ;; esac

# 6. AppImage bez podpisu, s cudzím .zsync alebo bez neho vydanie zastaví a nič sa nepodpíše
stops() {
    rm -f "$WORK/rel/rsync-commander-update.json" "$WORK/rel/rsync-commander-update.json.sig"
    if sh "$ROOT/scripts/release/update-manifest.sh" "$WORK/rel" "$V" --no-minimums > /dev/null 2>&1 || [ -e "$WORK/rel/rsync-commander-update.json" ]; then
        bad "$1: prešiel"; else ok "$1: vydanie sa zastaví"; fi
}
A="$WORK/rel/rsync-commander-$V-linux-x86_64.AppImage"
cp "$A" "$WORK/signed"
mv "$A.unsigned" "$A"
stops "AppImage s cudzím .zsync"
mv "$A.unsigned.zsync" "$A.zsync"
stops "nepodpísaný AppImage"
mv "$A.changed" "$A"
mv "$A.changed.zsync" "$A.zsync"
stops "AppImage zmenený po podpise"
cp "$WORK/signed" "$A"
rm "$A.zsync"
stops "AppImage bez .zsync"

[ "$failed" = 0 ] && echo "všetko prešlo" || echo "zlyhalo: $failed"
[ "$failed" = 0 ]
