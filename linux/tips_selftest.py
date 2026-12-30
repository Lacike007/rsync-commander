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
check(6 <= len(data["tour"]) <= 9, "6 až 9 kariet")
check(data["tour"][-1]["action"] == "features" and data["tour"][-1]["id"] == "features", "posledná karta vedie do okna Funkcie")
check(t.validate(data) == [], f"všetky jazyky vyplnené {t.validate(data)[:3]}")
check(len({c["id"] for c in data["tour"]}) == len(data["tour"]), "id kariet sú jedinečné")
check(all(c.get("symbol") and c.get("emoji") for c in data["tour"]), "každá karta má symbol aj emoji")
check(len(t.whats_new(data, "3.5.0")) >= 3 and t.whats_new(data, "3.5.7") == t.whats_new(data, "3.5.0"), "Čo je nové pre 3.5.x")
check(len(t.whats_new(data, "3.6.0")) >= 3 and t.whats_new(data, "3.7.0") == [], "Čo je nové pre 3.6, pre 3.7 zatiaľ nič")
broken = {"tour": [{"title": {"sk": "a"}, "text": {}}], "whatsNew": {}}
check(len(t.validate(broken)) > 6, "chýbajúci jazyk sa zachytí")
check(t.load(Path("/nonexistent/tips.json")) == {"tour": [], "whatsNew": {}}, "chýbajúci súbor nepadne")
check(t.text({"sk": "x", "en": ""}, "fr") == "x", "záloha na slovenčinu")
check(t.decide(None, "3.5.0", False, data) == "tour", "prvý štart → tour")
check(t.decide(None, "3.5.0", True, data) == "whatsnew", "starší používateľ bez uloženej verzie → čo je nové")
check(t.decide("3.4.0", "3.5.0", True, data) == "whatsnew", "aktualizácia 3.4 → 3.5")
check(t.decide("3.5.0", "3.5.0", True, data) == "none", "rovnaká verzia")
check(t.decide("3.5.0", "3.5.2", True, data) == "none", "záplata")
check(t.decide("3.4.0", "3.7.0", True, data) == "none", "nová verzia bez záznamov")
check(t.decide(None, "3.5.0", False, {"tour": [], "whatsNew": {}}) == "none", "bez kariet nič")
check(t.decide(None, "3.5.0", True, data, pending_tour=True) == "tour", "prvý štart bol preskočený (súbory v argumentoch) → ďalší štart ukáže tour")
check(t.decide("3.6.0", "3.5.0", True, data) == "none" and t.decide("3.5.0", "3.4.0", True, data) == "none", "návrat na staršiu verziu neukáže Čo je nové")
check(t.mark_pending(None, False, False) and not t.mark_pending(None, True, False) and not t.mark_pending("3.5.0", False, False)
      and not t.mark_pending(None, False, True), "poznačenie „tour čaká“ len na úplne prvom štarte")
import json, tempfile
with tempfile.TemporaryDirectory() as folder:
    corrupt = Path(folder) / "tips.json"
    corrupt.write_text(json.dumps({"tour": ["x", 5, None, {"id": 3, "title": "t", "text": {"sk": 5, "en": "ok"}}],
                                   "whatsNew": {"3.5.0": ["y", {"title": [], "text": {"sk": "a"}}], "3.6.0": "nie zoznam"}}))
    loaded = t.load(corrupt)
    check(len(loaded["tour"]) == 1 and isinstance(loaded["tour"][0]["title"], dict) and loaded["tour"][0]["text"] == {"en": "ok"},
          "poškodený tips.json: nedictové karty sa zahodia, typy sú ošetrené")
    check(isinstance(t.validate(loaded), list) and all(isinstance(c["id"], str) for c in loaded["tour"]), "poškodený tips.json: validate nepadne")
    check(t.text(loaded["tour"][0]["title"], "sk") == "" and len(t.whats_new(loaded, "3.5.0")) == 1, "poškodený tips.json: text a whats_new nepadnú")
    check(isinstance(t.validate({"tour": ["x"], "whatsNew": {"3.5.0": [1]}}), list), "validate zvládne aj ručne zostavené nedictové položky")
sys.exit(1 if failed else 0)
