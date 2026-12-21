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
    tour = data.get("tour") if isinstance(data.get("tour"), list) else []
    news = data.get("whatsNew") if isinstance(data.get("whatsNew"), dict) else {}
    return {"tour": [clean_card(c) for c in tour if isinstance(c, dict)],
            "whatsNew": {str(k): [clean_card(c) for c in v if isinstance(c, dict)] for k, v in news.items() if isinstance(v, list)}}


def clean_card(card: dict) -> dict:
    """Karta s istými typmi: text a názov sú slovníky jazyk → reťazec, id/symbol/emoji reťazce (poškodený súbor nikdy nezhodí okno)."""
    def table(value) -> dict:
        return {str(k): v for k, v in value.items() if isinstance(v, str)} if isinstance(value, dict) else {}
    return {"id": card["id"] if isinstance(card.get("id"), str) else "",
            "symbol": card["symbol"] if isinstance(card.get("symbol"), str) else "",
            "emoji": card["emoji"] if isinstance(card.get("emoji"), str) else "",
            "action": card["action"] if isinstance(card.get("action"), str) else "",
            "title": table(card.get("title")), "text": table(card.get("text"))}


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
            out.extend(e for e in entries if isinstance(e, dict))
    return out


def minor_tuple(version: str) -> tuple:
    parts = [int(n) for n in re.findall(r"\d+", version or "")[:2]]
    return tuple(parts + [0] * (2 - len(parts)))


def decide(last_seen: str | None, current: str, existing_settings: bool, data: dict, pending_tour: bool = False) -> str:
    """'tour' | 'whatsnew' | 'none'.
    last_seen – uložená verzia (None = nikdy); existing_settings – existujú staršie nastavenia (už niekto appku používal);
    pending_tour – prvé spustenie vôbec prebehlo bez tipov (napr. so súbormi v argumentoch): tipy sa ukážu pri ďalšom štarte.
    Prvé spustenie vôbec → tour. Novšia major.minor než naposledy videná → whatsnew (ak má verzia záznamy).
    Záplata a návrat na staršiu verziu nič."""
    if not last_seen:
        if pending_tour:
            return "tour" if data.get("tour") else "none"
        if existing_settings:
            # Používateľ z verzie bez tipov: ako aktualizácia, nie ako nový.
            return "whatsnew" if whats_new(data, current) else "none"
        return "tour" if data.get("tour") else "none"
    if minor_tuple(current) > minor_tuple(last_seen) and whats_new(data, current):
        return "whatsnew"
    return "none"


def mark_pending(last_seen: str | None, existing_settings: bool, pending_tour: bool) -> bool:
    """Má sa pri preskočenom štarte (so súbormi v argumentoch) zapísať „tour čaká“? Len na úplne prvom spustení vôbec."""
    return not last_seen and not existing_settings and not pending_tour


def validate(data: dict) -> list:
    """Zoznam chýb: každá karta/položka musí mať neprázdny text vo všetkých šiestich jazykoch."""
    errors = []
    groups = [("tour", data.get("tour", []))] + [(f"whatsNew {v}", e) for v, e in data.get("whatsNew", {}).items()]
    for name, items in groups:
        for index, item in enumerate(items if isinstance(items, list) else []):
            if not isinstance(item, dict):
                errors.append(f"{name}[{index}]")
                continue
            for field in ("title", "text"):
                for lang in LANGS:
                    value = item.get(field, {}).get(lang) if isinstance(item.get(field), dict) else None
                    if not isinstance(value, str) or not value.strip():
                        errors.append(f"{name}[{index}].{field}.{lang}")
    return errors
