#!/bin/sh
# Stiahne Textual a jeho závislosti (pevné verzie a SHA-256 z packaging/tui/requirements.txt) do priečinka,
# ktorý sa pribalí vedľa rscc.py ako vendor/ – rscc si ho pridá do sys.path. Všetko je čistý Python (jeden
# priečinok pre Linux, macOS aj Windows). Licencie ostávajú v *.dist-info (licenses/, LICENSE…).
#   ./scripts/tui-vendor.sh [cieľ]     predvolene build/tui-vendor; znova sa sťahuje len po zmene pinov
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-$ROOT/build/tui-vendor}"
REQUIREMENTS="$ROOT/packaging/tui/requirements.txt"
if command -v sha256sum > /dev/null; then STAMP="$(sha256sum "$REQUIREMENTS" | cut -d' ' -f1)"
else STAMP="$(shasum -a 256 "$REQUIREMENTS" | cut -d' ' -f1)"; fi
if [ -f "$TARGET/.stamp" ] && [ "$(cat "$TARGET/.stamp")" = "$STAMP" ]; then
    exit 0
fi
PYTHON="$(command -v python3 || command -v python)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# Vlastné venv len pre pip: systémový Python (Homebrew, Debian) inštaláciu cez pip inak odmietne (PEP 668).
"$PYTHON" -m venv "$WORK/venv" > "$WORK/venv.log" 2>&1 || {
    cat "$WORK/venv.log" >&2
    echo "Python venv sa nedá vytvoriť – na Debiane/Ubuntu: sudo apt install python3-venv" >&2
    exit 1
}
"$WORK/venv/bin/python" -m pip install --quiet --disable-pip-version-check --no-deps --only-binary=:all: \
    --require-hashes --no-compile --target "$WORK/vendor" -r "$REQUIREMENTS" 2> "$WORK/pip.log" || {
    # Windows venv má python v Scripts\
    "$WORK/venv/Scripts/python" -m pip install --quiet --disable-pip-version-check --no-deps --only-binary=:all: \
        --require-hashes --no-compile --target "$WORK/vendor" -r "$REQUIREMENTS" || { cat "$WORK/pip.log" >&2; exit 1; }
}
rm -rf "$WORK/vendor/bin"
find "$WORK/vendor" -name __pycache__ -type d -prune -exec rm -rf {} +
rm -rf "$TARGET"
mkdir -p "$(dirname "$TARGET")"
mv "$WORK/vendor" "$TARGET"
echo "$STAMP" > "$TARGET/.stamp"
echo "Textual: $TARGET ($(du -sk "$TARGET" | cut -f1) kB)"
