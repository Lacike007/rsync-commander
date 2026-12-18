#!/bin/sh
# Číslo verzie na všetkých miestach naraz:
#   ./scripts/release/set-version.sh 2.8.0     → Info.plist (aj číslo zostavenia +1), linux/rsync_commander.py, linux/rscc.py,
#                                                 nové vydanie navrchu linux/rsync-commander.metainfo.xml
#   ./scripts/release/set-version.sh --check   → len skontroluje, že všade je to isté číslo (test.sh, pred vydaním)
# Windows inštalátor, .deb a tar.gz berú verziu z linux/rsync_commander.py, appka pre macOS z Info.plist.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
[ $# -eq 1 ] || { echo "použitie: $0 <verzia> | --check" >&2; exit 2; }
python3 - "$ROOT" "$1" <<'PY'
import datetime, plistlib, re, sys
root, wanted = sys.argv[1], sys.argv[2]
plist_path = f"{root}/Resources/Info.plist"
py_path = f"{root}/linux/rsync_commander.py"
rscc_path = f"{root}/linux/rscc.py"
meta_path = f"{root}/linux/rsync-commander.metainfo.xml"
plist = plistlib.load(open(plist_path, "rb"))
py = open(py_path, encoding="utf-8").read()
meta = open(meta_path, encoding="utf-8").read()
rscc = open(rscc_path, encoding="utf-8").read()
found = {
    "Info.plist": plist["CFBundleShortVersionString"],
    "rsync_commander.py": re.search(r'^VERSION = "([^"]*)"$', py, re.M).group(1),
    "rscc.py": re.search(r'^VERSION = "([^"]*)"$', rscc, re.M).group(1),
    "metainfo (posledné vydanie)": re.search(r'<release version="([^"]*)"', meta).group(1),
}
if wanted == "--check":
    for place, version in found.items():
        print(f"{place}: {version}")
    if len(set(found.values())) != 1:
        sys.exit("Verzie sa líšia – spustite scripts/release/set-version.sh <verzia>.")
    sys.exit(0)
if not re.fullmatch(r"\d+(\.\d+){1,3}", wanted):
    sys.exit(f"Neplatná verzia: {wanted}")
# Info.plist sa upravuje textovo, aby ostal jeho tvar (plistlib by ho preformátoval).
text = open(plist_path, encoding="utf-8").read()
text = re.sub(r"(<key>CFBundleShortVersionString</key>\s*<string>)[^<]*", rf"\g<1>{wanted}", text)
if found["Info.plist"] != wanted:
    build = int(plist.get("CFBundleVersion", "0")) + 1
    text = re.sub(r"(<key>CFBundleVersion</key>\s*<string>)[^<]*", rf"\g<1>{build}", text)
open(plist_path, "w", encoding="utf-8").write(text)
open(py_path, "w", encoding="utf-8").write(re.sub(r'^VERSION = "[^"]*"$', f'VERSION = "{wanted}"', py, count=1, flags=re.M))
open(rscc_path, "w", encoding="utf-8").write(re.sub(r'^VERSION = "[^"]*"$', f'VERSION = "{wanted}"', rscc, count=1, flags=re.M))
if f'<release version="{wanted}"' not in meta:
    today = datetime.date.today().isoformat()
    meta = re.sub(r'(\n(\s*)<release version=)', rf'\n\g<2><release version="{wanted}" date="{today}"/>\1', meta, count=1)
    open(meta_path, "w", encoding="utf-8").write(meta)
print(f"Verzia {wanted}: Info.plist, linux/rsync_commander.py, linux/rscc.py, linux/rsync-commander.metainfo.xml")
PY
