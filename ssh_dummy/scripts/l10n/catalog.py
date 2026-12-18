"""Spoločný katalóg textov okna pre macOS (scripts/l10n/en.py) a okna Qt (EN v linux/rsync_commander.py).

Použitie:  python3 scripts/l10n/catalog.py          → scripts/l10n/catalog.json  {kľúč: angličtina}
           python3 scripts/l10n/catalog.py --check  → skontroluje preklady fr/es/cs/pl.json (chýbajúce, zástupné znaky)

Kľúčom je slovenský text so zástupnými znakmi %@ (v okne Qt sú %s a %d, tu sa zjednotia na %@).
Preklady v scripts/l10n/<jazyk>.json majú ten istý kľúč a %@ v tom istom poradí (%1$@, %2$@ pri zmene poradia
pozná len okno pre macOS; okno Qt vtedy použije angličtinu).
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.realpath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
LANGUAGES = ("fr", "es", "cs", "pl")


def qt_english() -> dict:
    source = open(os.path.join(ROOT, "linux", "rsync_commander.py"), encoding="utf-8").read()
    block = source[source.index("EN = {"):source.index("def T(text")]
    names: dict = {}
    exec(block, names)  # noqa: S102 – vlastný zdroják, len slovník textov
    return names["EN"]


def mac_english() -> dict:
    names: dict = {}
    exec(open(os.path.join(HERE, "en.py"), encoding="utf-8").read(), names)  # noqa: S102
    return names["EN"]


def normalize(key: str) -> str:
    return re.sub(r"%[sd]", "%@", key)


def catalog() -> dict:
    result = {}
    for key, value in qt_english().items():
        result[normalize(key)] = re.sub(r"%[sd]", "%@", value)
    result.update(mac_english())
    return dict(sorted(result.items()))


def placeholders(text: str) -> list:
    return re.findall(r"%(?:\d\$)?@", text)


def check() -> int:
    source = catalog()
    problems = 0
    for language in LANGUAGES:
        path = os.path.join(HERE, f"{language}.json")
        if not os.path.exists(path):
            print(f"{language}: chýba {path}")
            problems += 1
            continue
        table = json.load(open(path, encoding="utf-8"))
        missing = [k for k in source if k not in table]
        bad = [k for k, v in table.items() if k in source and
               sorted(p.replace("1$", "").replace("2$", "").replace("3$", "") for p in placeholders(v)) != sorted(placeholders(k))]
        print(f"{language}: {len(table)} textov, chýba {len(missing)}, zlé zástupné znaky {len(bad)}")
        for k in (missing[:5] + bad[:5]):
            print("   ", json.dumps(k, ensure_ascii=False)[:120])
        problems += len(missing) + len(bad)
    return 1 if problems else 0


def build() -> None:
    """linux/l10n.json pre okno Qt: {jazyk: {kľúč: preklad}} len s kľúčmi, ktoré okno Qt používa."""
    qt_keys = {normalize(k) for k in qt_english()}
    tables = {}
    for language in LANGUAGES:
        path = os.path.join(HERE, f"{language}.json")
        table = json.load(open(path, encoding="utf-8")) if os.path.exists(path) else {}
        tables[language] = {k: v for k, v in sorted(table.items()) if k in qt_keys}
    json.dump(tables, open(os.path.join(ROOT, "linux", "l10n.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=0)
    print("linux/l10n.json:", ", ".join(f"{k} {len(v)}" for k, v in tables.items()))


if __name__ == "__main__":
    if "--check" in sys.argv:
        sys.exit(check())
    if "--build" in sys.argv:
        build()
        sys.exit(0)
    data = catalog()
    json.dump(data, open(os.path.join(HERE, "catalog.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(f"{len(data)} textov → scripts/l10n/catalog.json")
