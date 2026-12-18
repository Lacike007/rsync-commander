#!/bin/sh
# Zaheslovanie súkromného kľúča pre podpis aktualizácií (jednorazovo, spúšťa vydavateľ sám v Termináli):
#   ./scripts/release/protect-key.sh
# Kľúč sa prepíše zašifrovanou podobou (PKCS#8, AES-256, heslo cez scrypt). update-manifest.sh sa potom
# pri každom vydaní na heslo spýta. Heslo sa nikam neukladá – bez neho sa nové vydanie podpísať nedá.
set -eu
KEY="${RSC_UPDATE_KEY:-$HOME/.config/rsync-commander-release/update-signing/private.pem}"
OPENSSL="$(command -v /opt/homebrew/bin/openssl || command -v openssl)"
[ -f "$KEY" ] || { echo "Chýba $KEY" >&2; exit 1; }
if grep -q "ENCRYPTED PRIVATE KEY" "$KEY"; then echo "Kľúč už je zaheslovaný: $KEY"; exit 0; fi
TMP="$KEY.new"
trap 'rm -f "$TMP"' EXIT
umask 077
echo "Zadaj nové heslo pre podpisový kľúč (dvakrát):"
"$OPENSSL" pkcs8 -topk8 -v2 aes-256-cbc -scrypt -in "$KEY" -out "$TMP"
# Kontrola: zo zašifrovaného kľúča musí vyjsť ten istý verejný kľúč.
echo "Ešte raz heslo na kontrolu:"
"$OPENSSL" pkey -in "$TMP" -pubout | cmp -s - "$(dirname "$KEY")/public.pem" \
    || { echo "Kontrola nesedí, kľúč som nezmenil." >&2; exit 1; }
mv "$TMP" "$KEY"
chmod 600 "$KEY"
echo "Hotovo: $KEY je zaheslovaný."
