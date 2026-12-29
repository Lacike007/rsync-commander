#!/bin/zsh
# Zostaví Rsync Commander.app do ./build.
#   ./scripts/build.sh            iba zostaví
#   ./scripts/build.sh install    + nainštaluje do ~/Applications, zaregistruje služby Findera a spustí
#   ./scripts/build.sh package    zostaví univerzálnu appku (Apple Silicon + Intel) a zabalí ju do zipu
set -euo pipefail

ROOT="${0:A:h:h}"
APP="$ROOT/build/Rsync Commander.app"
DEST="$HOME/Applications/Rsync Commander.app"
OLD=("$HOME/Applications/RsyncFinder.app" "$HOME/Applications/RS Commander.app")   # názvy appky do verzie 2.2 a vo verziách 2.5–2.6

cd "$ROOT"
if [[ "${1:-}" == "package" ]]; then
    swift build -c release --arch arm64 --arch x86_64
else
    swift build -c release
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/.build/release/RsyncCommander" "$APP/Contents/MacOS/RsyncCommander"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
[[ -f "$ROOT/Resources/AppIcon.icns" ]] || swift "$ROOT/scripts/make_icon.swift"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp -R "$ROOT"/Resources/*.lproj "$APP/Contents/Resources/"
# Ikony obľúbených (Microsoft Fluent Emoji 3D, MIT) aj s licenciou.
cp -R "$ROOT/Resources/Emoji" "$APP/Contents/Resources/Emoji"
# Rsync Commander v termináli (rscc): skript, jeho preklady a man stránka. Pomocník → Terminálová verzia…
# ho prepojí do ~/.local/bin; jadro si nájde v Contents/MacOS. Python 3 si používateľ inštaluje sám.
install -m 755 "$ROOT/linux/rscc.py" "$APP/Contents/Resources/rscc.py"
cp "$ROOT/linux/rscc_tui.py" "$ROOT/linux/rsc_devices.py" "$ROOT/linux/rsc_shred.py" "$ROOT/linux/rsc_trash.py" "$ROOT/linux/rsc_wipe.py" "$ROOT/linux/rsc_label.py" "$ROOT/linux/rsc_paths.py" "$ROOT/linux/rsc_info.py" "$ROOT/linux/rsc_mkv.py" "$ROOT/linux/rsc_pdf.py" "$ROOT/linux/rsc_translate.py" "$ROOT/linux/rsc_translate_media.py" "$ROOT/linux/rsc_transcribe.py" "$ROOT/linux/rsc_cloud.py" "$ROOT/linux/rsc_cloudui.py" "$ROOT/linux/rsc_cast.py" "$ROOT/linux/rsc_backup.py" "$ROOT/linux/rscc_mcp.py" "$ROOT/linux/l10n.json" "$ROOT/linux/tips.json" "$ROOT/linux/rsc_tips.py" "$ROOT/linux/features.json" "$ROOT/linux/rsc_features.py" "$ROOT/linux/rsc_toolupdates.py" "$ROOT/docs/rscc.1" "$APP/Contents/Resources/"
# Textual pre dvojpanelové rozhranie (MIT, Pygments BSD-2-Clause, typing_extensions PSF-2.0; licencie v *.dist-info).
"$ROOT/scripts/tui-vendor.sh"
rsync -a --exclude .stamp --exclude __pycache__ "$ROOT/build/tui-vendor/" "$APP/Contents/Resources/vendor/"
# GNU rsync (univerzálny, len systémové knižnice): appka nikdy neprenáša openrsyncom od Applu. S ním licencie.
if [[ "${1:-}" == "package" ]]; then
    RSYNC="$("$ROOT/scripts/mac-rsync.sh" --package)"
else
    RSYNC="$("$ROOT/scripts/mac-rsync.sh")"
fi
mkdir -p "$APP/Contents/Helpers" "$APP/Contents/Resources/licenses"
install -m 755 "$RSYNC" "$APP/Contents/Helpers/rsync"
cp "$ROOT/packaging/mac/THIRD-PARTY-NOTICES.txt" "$APP/Contents/Resources/"
cp "$ROOT/packaging/windows/licenses/GPL-3.0.txt" "$ROOT/packaging/windows/licenses/zlib-LICENSE.txt" "$APP/Contents/Resources/licenses/"
cp "$ROOT/build/mac-rsync/COPYING" "$APP/Contents/Resources/licenses/rsync-COPYING.txt"
cp "$ROOT/build/mac-rsync/COPYING.popt" "$APP/Contents/Resources/licenses/popt-COPYING.txt"
read -r RSYNC_VERSION RSYNC_SHA256 _ < "$ROOT/build/mac-rsync/stamp"
print "rsync $RSYNC_VERSION\nrsync-$RSYNC_VERSION.tar.gz SHA-256 $RSYNC_SHA256" > "$APP/Contents/Resources/licenses/rsync-VERSION.txt"
# Hardened runtime: do appky sa nedá vložiť cudzia knižnica (DYLD_INSERT_LIBRARIES), ktorá by čítala jej heslá.
# Podpis: vlastný certifikát „Rsync Commander“ zo samostatnej kľúčenky v ~/.config/rsync-commander-release/codesign
# (heslo k nej je v súbore vedľa, takže sa nič nepýta). Podpis tým istým certifikátom je pri každej verzii rovnaký,
# takže „Vždy povoliť“ pri heslách v Kľúčenke platí aj po aktualizácii. Bez certifikátu ad-hoc podpis (macOS sa
# potom po každom zostavení pýta znova). Apple ho neoverí ani tak – Gatekeeper sa správa ako pri ad-hoc podpise.
SIGNING="${RSC_SIGNING_DIR:-$HOME/.config/rsync-commander-release/codesign}"
if [[ -f "$SIGNING/signing.keychain-db" && -f "$SIGNING/keychain-password.txt" ]]; then
    security unlock-keychain -p "$(cat "$SIGNING/keychain-password.txt")" "$SIGNING/signing.keychain-db"
    sign=(--timestamp=none --keychain "$SIGNING/signing.keychain-db" --sign "Rsync Commander")
else
    echo "Podpisový certifikát nie je v $SIGNING – ad-hoc podpis."
    sign=(--sign -)
fi
# Najprv vnorený program, potom appka (jej podpis zahŕňa podpis rsyncu).
codesign --force --options runtime --identifier local.rsynccommander.rsync "${sign[@]}" "$APP/Contents/Helpers/rsync"
codesign --force --options runtime "${sign[@]}" "$APP"
codesign --verify --strict --deep "$APP"
echo "Zostavené: $APP"

if [[ "${1:-}" == "package" ]]; then
    ZIP="$ROOT/build/RsyncCommander.zip"
    rm -f "$ZIP"
    for binary in "$APP/Contents/Helpers/rsync" "$APP/Contents/MacOS/RsyncCommander"; do
        archs="$(lipo -archs "$binary")"
        [[ "$archs" == *x86_64* && "$archs" == *arm64* ]] || { echo "CHYBA: $binary nie je univerzálny ($archs)."; exit 1 }
    done
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "Zabalené: $ZIP ($(lipo -archs "$APP/Contents/MacOS/RsyncCommander"))"
    # Kontrolný súčet do poznámok k vydaniu, aby si stiahnutý zip dal každý overiť.
    (cd "$ROOT/build" && shasum -a 256 RsyncCommander.zip | tee RsyncCommander.zip.sha256)
fi

if [[ "${1:-}" == "install" ]]; then
    pkill -x RsyncCommander 2>/dev/null || true
    pkill -x RsyncFinder 2>/dev/null || true
    pkill -x RSCommander 2>/dev/null || true
    rm -rf $OLD
    mkdir -p "$HOME/Applications"
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
    /System/Library/CoreServices/pbs -update
    open "$DEST"
    echo "Nainštalované a spustené: $DEST"
fi
