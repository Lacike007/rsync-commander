#!/bin/zsh
# Zostaví Rsync Commander.app do ./build.
#   ./scripts/build.sh            iba zostaví
#   ./scripts/build.sh install    + nainštaluje do ~/Applications, zaregistruje služby Findera a spustí
#   ./scripts/build.sh package    zostaví univerzálnu appku (Apple Silicon + Intel) a zabalí ju do zipu
set -euo pipefail

ROOT="${0:A:h:h}"
APP="$ROOT/build/Rsync Commander.app"
DEST="$HOME/Applications/Rsync Commander.app"
OLD="$HOME/Applications/RsyncFinder.app"   # názov appky do verzie 2.2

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
# Hardened runtime: do appky sa nedá vložiť cudzia knižnica (DYLD_INSERT_LIBRARIES), ktorá by čítala jej heslá.
codesign --force --options runtime --sign - "$APP"
echo "Zostavené: $APP"

if [[ "${1:-}" == "package" ]]; then
    ZIP="$ROOT/build/RsyncCommander.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "Zabalené: $ZIP ($(lipo -archs "$APP/Contents/MacOS/RsyncCommander"))"
    # Kontrolný súčet do poznámok k vydaniu, aby si stiahnutý zip dal každý overiť.
    (cd "$ROOT/build" && shasum -a 256 RsyncCommander.zip | tee RsyncCommander.zip.sha256)
fi

if [[ "${1:-}" == "install" ]]; then
    pkill -x RsyncCommander 2>/dev/null || true
    pkill -x RsyncFinder 2>/dev/null || true
    rm -rf "$OLD"
    mkdir -p "$HOME/Applications"
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
    /System/Library/CoreServices/pbs -update
    open "$DEST"
    echo "Nainštalované a spustené: $DEST"
fi
