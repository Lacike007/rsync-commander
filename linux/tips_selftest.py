"""Test tipov na začiatok: tips.json má všetky jazyky, rozhodnutie čo ukázať (prvý štart / aktualizácia / záplata).
Spúšťa scripts/test.sh. Bez Qt."""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_tips as t  # noqa: E402

failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    if not ok:
        failed += 1
    print("ok  " if ok else "FAIL", what)


data = t.load()
check(6 <= len(data["tour"]) <= 8, "6 až 8 kariet")
check(t.validate(data) == [], f"všetky jazyky vyplnené {t.validate(data)[:3]}")
check(len({c["id"] for c in data["tour"]}) == len(data["tour"]), "id kariet sú jedinečné")
check(all(c.get("symbol") and c.get("emoji") for c in data["tour"]), "každá karta má symbol aj emoji")
check(len(t.whats_new(data, "3.5.0")) >= 3 and t.whats_new(data, "3.5.7") == t.whats_new(data, "3.5.0"), "Čo je nové pre 3.5.x")
check(t.whats_new(data, "3.6.0") == [], "pre 3.6 zatiaľ nič")
broken = {"tour": [{"title": {"sk": "a"}, "text": {}}], "whatsNew": {}}
check(len(t.validate(broken)) > 6, "chýbajúci jazyk sa zachytí")
check(t.load(Path("/nonexistent/tips.json")) == {"tour": [], "whatsNew": {}}, "chýbajúci súbor nepadne")
check(t.text({"sk": "x", "en": ""}, "fr") == "x", "záloha na slovenčinu")
check(t.decide(None, "3.5.0", False, data) == "tour", "prvý štart → tour")
check(t.decide(None, "3.5.0", True, data) == "whatsnew", "starší používateľ bez uloženej verzie → čo je nové")
check(t.decide("3.4.0", "3.5.0", True, data) == "whatsnew", "aktualizácia 3.4 → 3.5")
check(t.decide("3.5.0", "3.5.0", True, data) == "none", "rovnaká verzia")
check(t.decide("3.5.0", "3.5.2", True, data) == "none", "záplata")
check(t.decide("3.4.0", "3.6.0", True, data) == "none", "nová verzia bez záznamov")
check(t.decide(None, "3.5.0", False, {"tour": [], "whatsNew": {}}) == "none", "bez kariet nič")
sys.exit(1 if failed else 0)
