#!/bin/zsh
# Zostaví RsyncFinder.app do ./build. S parametrom "install" ju aj nainštaluje
# do ~/Applications, zaregistruje služby Findera a spustí.
set -euo pipefail

ROOT="${0:A:h:h}"
APP="$ROOT/build/RsyncFinder.app"
DEST="$HOME/Applications/RsyncFinder.app"

cd "$ROOT"
swift build -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/.build/release/RsyncFinder" "$APP/Contents/MacOS/RsyncFinder"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
[[ -f "$ROOT/Resources/AppIcon.icns" ]] || swift "$ROOT/scripts/make_icon.swift"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"
echo "Zostavené: $APP"

if [[ "${1:-}" == "install" ]]; then
    pkill -x RsyncFinder 2>/dev/null || true
    mkdir -p "$HOME/Applications"
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
    /System/Library/CoreServices/pbs -update
    open "$DEST"
    echo "Nainštalované a spustené: $DEST"
fi
