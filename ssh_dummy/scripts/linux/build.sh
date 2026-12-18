#!/bin/sh
# Zostaví jadro Rsync Commandera pre Linux do build/linux/rsynccommander (jeden súbor, Swift knižnice sú vnútri).
#   ./scripts/linux/build.sh            so Swiftom nainštalovaným v systéme
#   ./scripts/linux/build.sh --docker   v oficiálnom kontajneri swift:6.0.3-noble, na hostiteľovi netreba nič okrem Dockeru
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

if [ "${1:-}" = "--docker" ]; then
    exec docker run --rm -v "$ROOT":/src -w /src swift:6.0.3-noble ./scripts/linux/build.sh
fi

# Swift zo swiftly nemusí byť v PATH tohto shellu (jeho env.sh je pre bash, sh ho nenačíta).
SWIFTLY_BIN="${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/bin"
[ -x "$SWIFTLY_BIN/swift" ] && PATH="$SWIFTLY_BIN:$PATH"
command -v swift > /dev/null || { echo "Swift nie je nainštalovaný – pozri ./scripts/linux/install-deps.sh --build alebo použi --docker." >&2; exit 1; }
swift build -c release --static-swift-stdlib
mkdir -p build/linux
cp "$(swift build -c release --static-swift-stdlib --show-bin-path)/RsyncCommander" build/linux/rsynccommander
# Bez ladiacich údajov: jadro má o ~16 MB menej (balíky .deb, tar.gz aj prenosné verzie sú menšie).
if command -v strip > /dev/null; then strip build/linux/rsynccommander; fi
echo "Zostavené: $ROOT/build/linux/rsynccommander"
