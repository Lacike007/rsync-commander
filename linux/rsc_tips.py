"""Tipy na začiatok a „Čo je nové“: načítanie spoločného súboru tips.json a rozhodnutie, čo ukázať.
Čistá logika bez Qt – používa ju okno aj test (linux/tips_selftest.py). Rovnaký súbor číta aj appka pre macOS."""
from __future__ import annotations

import json
import re
from pathlib import Path

LANGS = ("sk", "en", "fr", "es", "cs", "pl")
HERE = Path(__file__).resolve().parent


def load(path: Path | None = None) -> dict:
    """Obsah tips.json; pri chybe prázdna štruktúra (okno sa bez tipov len nezobrazí)."""
    try:
        data = json.loads((path or HERE / "tips.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {"tour": [], "whatsNew": {}}
    if not isinstance(data, dict):
        return {"tour": [], "whatsNew": {}}
    return {"tour": data.get("tour") if isinstance(data.get("tour"), list) else [],
            "whatsNew": data.get("whatsNew") if isinstance(data.get("whatsNew"), dict) else {}}


def text(table, lang: str) -> str:
    """Text v jazyku; chýbajúci jazyk padne na angličtinu, potom slovenčinu."""
    if not isinstance(table, dict):
        return ""
    for code in (lang, "en", "sk"):
        value = table.get(code)
        if isinstance(value, str) and value.strip():
            return value
    return ""


def major_minor(version: str) -> str:
    parts = re.findall(r"\d+", version or "")
    return ".".join(parts[:2])


def whats_new(data: dict, version: str) -> list:
    """Položky „Čo je nové“ pre major.minor danej verzie (kľúč 3.5.0 platí pre 3.5.x)."""
    key = major_minor(version)
    out: list = []
    for name, entries in data.get("whatsNew", {}).items():
        if major_minor(name) == key and isinstance(entries, list):
            out.extend(entries)
    return out


def decide(last_seen: str | None, current: str, existing_settings: bool, data: dict) -> str:
    """'tour' | 'whatsnew' | 'none'.
    last_seen – uložená verzia (None = nikdy); existing_settings – existujú staršie nastavenia (už niekto appku používal).
    Prvé spustenie vôbec → tour. Iná major.minor než naposledy videná → whatsnew (ak má verzia záznamy). Záplata nič."""
    if not last_seen:
        if existing_settings:
            # Používateľ z verzie bez tipov: ako aktualizácia, nie ako nový.
            return "whatsnew" if whats_new(data, current) else "none"
        return "tour" if data.get("tour") else "none"
    if major_minor(last_seen) != major_minor(current) and whats_new(data, current):
        return "whatsnew"
    return "none"


def validate(data: dict) -> list:
    """Zoznam chýb: každá karta/položka musí mať neprázdny text vo všetkých šiestich jazykoch."""
    errors = []
    groups = [("tour", data.get("tour", []))] + [(f"whatsNew {v}", e) for v, e in data.get("whatsNew", {}).items()]
    for name, items in groups:
        for index, item in enumerate(items):
            for field in ("title", "text"):
                for lang in LANGS:
                    value = item.get(field, {}).get(lang) if isinstance(item.get(field), dict) else None
                    if not isinstance(value, str) or not value.strip():
                        errors.append(f"{name}[{index}].{field}.{lang}")
    return errors
