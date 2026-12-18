#!/bin/sh
# Podpísaný manifest pre aktualizáciu jedným klikom (zatiaľ Windows). Spúšťa sa pri vydaní nad priečinkom
# so súbormi na nahratie; výsledok sa nahrá do vydania spolu s nimi:
#   ./scripts/release/update-manifest.sh <priečinok vydania> <verzia>
#   → rsync-commander-update.json a rsync-commander-update.json.sig (Ed25519, base64)
# Appka manifest stiahne z posledného vydania, overí podpis verejným kľúčom, ktorý nesie v sebe, a inštalátor
# nainštaluje len vtedy, keď jeho SHA-256 sedí s manifestom. Súkromný kľúč je len u vydavateľa:
# ~/.config/rsync-commander-release/update-signing/private.pem (a zaheslovaná záloha). Bez neho nové vydanie
# aktualizáciu jedným klikom neponúkne – len stránku vydania. Kľúč je zaheslovaný (protect-key.sh):
# openssl sa na heslo spýta pri podpise, preto sa skript spúšťa v Termináli.
set -eu
DIR="$1"
VERSION="$2"
KEY="${RSC_UPDATE_KEY:-$HOME/.config/rsync-commander-release/update-signing/private.pem}"
OPENSSL="$(command -v /opt/homebrew/bin/openssl || command -v openssl)"
SETUP="rsync-commander-$VERSION-windows-x64-setup.exe"
[ -f "$DIR/$SETUP" ] || { echo "Chýba $DIR/$SETUP" >&2; exit 1; }
[ -f "$KEY" ] || { echo "Chýba podpisový kľúč $KEY" >&2; exit 1; }
# Podpísané sú aj súčty pre Linux a macOS (všetky musia byť v priečinku): podľa nich ich overuje inštalácia jedným príkazom
# (scripts/get.sh), ktorá verejný kľúč nesie v sebe – podvrhnuté súbory vo vydaní tak neprejdú.
python3 - "$DIR" "$VERSION" "$SETUP" <<'PY'
import hashlib, json, os, sys
folder, version, setup = sys.argv[1:4]
names = {"windows": setup, "linux": f"rsync-commander-{version}-linux-x86_64.tar.gz",
         "deb": f"rsync-commander_{version}_all.deb", "deb-cli": f"rsync-commander-cli_{version}_amd64.deb", "macos": "RsyncCommander.zip",
         "windows-portable": f"rsync-commander-{version}-windows-x64-portable.zip",
         "linux-portable": f"rsync-commander-{version}-linux-x86_64-portable.tar.gz",
         "windows-cli-portable": f"rsync-commander-{version}-windows-x64-cli-portable.zip",
         "linux-cli-portable": f"rsync-commander-{version}-linux-x86_64-cli-portable.tar.gz"}
missing = [name for name in names.values() if not os.path.isfile(f"{folder}/{name}")]
if missing:
    # get.sh od 2.8 bez podpísaného súčtu inštaláciu odmietne – manifest musí pokryť všetky súbory.
    sys.exit(f"V {folder} chýba: " + ", ".join(missing))
digests = {kind: hashlib.sha256(open(f"{folder}/{name}", "rb").read()).hexdigest() for kind, name in names.items()}
manifest = {"app": "rsync-commander", "version": version, "files": names, "sha256": digests}
open(f"{folder}/rsync-commander-update.json", "w", encoding="utf-8").write(json.dumps(manifest, indent=1) + "\n")
PY
"$OPENSSL" pkeyutl -sign -rawin -inkey "$KEY" -in "$DIR/rsync-commander-update.json" -out "$DIR/update.sig.bin"
base64 < "$DIR/update.sig.bin" | tr -d '\n' > "$DIR/rsync-commander-update.json.sig"
# Kontrola verejným kľúčom – tým istým, ktorý nesie appka.
"$OPENSSL" pkeyutl -verify -rawin -pubin -inkey "$(dirname "$KEY")/public.pem" -in "$DIR/rsync-commander-update.json" \
    -sigfile "$DIR/update.sig.bin" > /dev/null
rm -f "$DIR/update.sig.bin"
cat "$DIR/rsync-commander-update.json"
