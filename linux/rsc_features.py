"""Funkcie a doplnky: skupiny funkcií podľa toho, čo chce človek ROBIŤ (nie podľa nástrojov), zo spoločného súboru features.json.
Čistá logika bez Qt – používa ju okno (FeaturesDialog) aj test (linux/features_selftest.py). Rovnaký súbor číta aj appka pre macOS.

Nič sa tu neinštaluje: modul len zloží presné príkazy (na zobrazenie a po potvrdení na spustenie), vypočíta stav skupiny
z riadkov tabuľky pomocných nástrojov a rozhodne, ktoré položky ponúk sa skryjú. Pridať skupinu = jeden záznam v features.json.
"""
from __future__ import annotations

import json
import os
import re
from pathlib import Path

import rsc_tips
import rsc_toolupdates

LANGS = rsc_tips.LANGS
HERE = Path(__file__).resolve().parent
PLATFORMS = ("mac", "linux", "windows")
# Kľúče ponúk, ktoré appka naozaj vie skryť (každý má v okne/appke miesto, kde sa kontroluje). Skupina môže skryť len tieto.
MENU_KEYS = ("transcribe", "translate", "tv", "mkv", "pdf", "ocr", "ai", "cloud")
HIDDEN_SETTING = "featuresHidden"          # QSettings / UserDefaults: čiarkou oddelené id skrytých skupín
INSTALLER_FILE = "installer-features.txt"   # Windows: súbor od inštalátora v priečinku appky (riadok groups=a,b,c)
INSTALLER_DONE = "installerFeaturesApplied"  # QSettings: ktorý súbor od inštalátora už bol použitý (veľkosť:čas)


def platform_name(sys_platform: str) -> str:
    return "windows" if sys_platform == "win32" else ("mac" if sys_platform == "darwin" else "linux")


def load(path: Path | None = None) -> dict:
    """Obsah features.json s istými typmi; pri chybe prázdna štruktúra (okno sa bez skupín len nezobrazí)."""
    empty: dict = {"core": [], "aliases": {}, "tools": {}, "groups": [], "helperTabs": {}}
    try:
        raw = json.loads((path or HERE / "features.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return empty
    if not isinstance(raw, dict):
        return empty

    def table(value) -> dict:
        return {str(k): v for k, v in value.items() if isinstance(v, str)} if isinstance(value, dict) else {}

    def strings(value) -> list[str]:
        return [x for x in value if isinstance(x, str)] if isinstance(value, list) else []

    tools: dict = {}
    for name, tool in (raw.get("tools") if isinstance(raw.get("tools"), dict) else {}).items():
        if not isinstance(tool, dict):
            continue
        tools[str(name)] = {
            "license": tool["license"] if isinstance(tool.get("license"), str) else None,
            "url": tool["url"] if isinstance(tool.get("url"), str) else "",
            "brew": strings(tool.get("brew")), "brewCask": strings(tool.get("brewCask")),
            "winget": tool["winget"] if isinstance(tool.get("winget"), str) else None,
            "apt": strings(tool.get("apt")),
            "platforms": [p for p in strings(tool.get("platforms")) if p in PLATFORMS] or list(PLATFORMS),
            "system": tool.get("system") is True,
            "installVia": table(tool.get("installVia")),
        }
    groups: list = []
    for group in raw.get("groups") if isinstance(raw.get("groups"), list) else []:
        if not isinstance(group, dict) or not isinstance(group.get("id"), str):
            continue
        entries = []
        for entry in group.get("tools") if isinstance(group.get("tools"), list) else []:
            if isinstance(entry, dict) and isinstance(entry.get("id"), str):
                entries.append({"id": entry["id"], "optional": entry.get("optional") is True})
        groups.append({
            "id": group["id"], "title": table(group.get("title")), "summary": table(group.get("summary")),
            "download": table(group.get("download")), "tools": entries,
            "model": group["model"] if group.get("model") in ("transcribe", "translate") else None,
            "menu": [k for k in strings(group.get("menu")) if k in MENU_KEYS],
            "settings": group["settings"] if isinstance(group.get("settings"), str) else None,
        })
    tabs = raw.get("helperTabs") if isinstance(raw.get("helperTabs"), dict) else {}
    return {"core": strings(raw.get("core")), "aliases": table(raw.get("aliases")), "tools": tools, "groups": groups,
            "helperTabs": {str(k): strings(v) for k, v in tabs.items()}}


def text(table, lang: str) -> str:
    return rsc_tips.text(table, lang)


def validate(data: dict) -> list[str]:
    """Chyby v obsahu: všetky jazyky, https adresy, známe nástroje a kľúče ponúk, jedinečné id."""
    errors: list[str] = []
    seen: set[str] = set()
    for group in data["groups"]:
        gid = group["id"]
        if gid in seen:
            errors.append(f"{gid}: duplicate id")
        seen.add(gid)
        for field in ("title", "summary"):
            for lang in LANGS:
                if not group[field].get(lang, "").strip():
                    errors.append(f"{gid}.{field}.{lang}")
        if group["download"]:
            for lang in LANGS:
                if not group["download"].get(lang, "").strip():
                    errors.append(f"{gid}.download.{lang}")
        for entry in group["tools"]:
            if entry["id"] not in data["tools"]:
                errors.append(f"{gid}: unknown tool {entry['id']}")
        if len({e["id"] for e in group["tools"]}) != len(group["tools"]):
            errors.append(f"{gid}: tool listed twice")
        for key in group["menu"]:
            if key not in MENU_KEYS:
                errors.append(f"{gid}: unknown menu key {key}")
    for name, tool in data["tools"].items():
        if tool["url"] and not tool["url"].startswith("https://"):
            errors.append(f"{name}: url is not https")
        if not tool["system"] and not tool["url"]:
            errors.append(f"{name}: no url")
        for package in tool["apt"] + tool["brew"] + tool["brewCask"]:
            if not rsc_toolupdates.valid_package(package):
                errors.append(f"{name}: bad package {package}")
        if tool["winget"] and not valid_winget_id(tool["winget"]):
            errors.append(f"{name}: bad winget id")
    used = {k for g in data["groups"] for k in g["menu"]}
    for key in MENU_KEYS:
        if key not in used:
            errors.append(f"menu key {key} has no group")
    in_groups = {e["id"] for g in data["groups"] for e in g["tools"]}
    for name in data["tools"]:
        if name not in in_groups:
            errors.append(f"tool {name} is in no group")
    return errors


def valid_winget_id(value: str) -> bool:
    return re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.+-]*", value or "") is not None


# --- ktoré skupiny a nástroje platia na tomto systéme -------------------------------------------------------------------

def group_tools(group: dict, data: dict, platform: str) -> list[dict]:
    """Nástroje skupiny, ktoré na tomto systéme existujú: [{id, optional, tool}]."""
    result = []
    for entry in group["tools"]:
        tool = data["tools"].get(entry["id"])
        if tool and platform in tool["platforms"]:
            result.append({"id": entry["id"], "optional": entry["optional"], "tool": tool})
    return result


def group_applies(group: dict, data: dict, platform: str) -> bool:
    """Skupina sa ukáže, keď má na tomto systéme aspoň jeden nástroj, model alebo položku ponuky."""
    return bool(group_tools(group, data, platform) or group["menu"] or group["model"])


def groups_for(data: dict, platform: str) -> list[dict]:
    return [g for g in data["groups"] if group_applies(g, data, platform)]


def row_id(row: dict, aliases: dict | None = None) -> str:
    """Stabilné id riadka tabuľky nástrojov (názvy sa prekladajú, preto má riadok „id“, keď je jeho názov preložený)."""
    name = str(row.get("id") or row.get("name") or "")
    return (aliases or {}).get(name, name)


def check_tables(data: dict, platform: str, row_ids: list[str]) -> list[str]:
    """Zhoda skupín s tabuľkou nástrojov: každý nástroj skupiny pre tento systém je v tabuľke a každý riadok tabuľky je v nejakej
    skupine alebo medzi „core“ (rsync, ssh…). Modelové riadky majú id „model:…“."""
    errors: list[str] = []
    ids = set(row_ids)
    in_groups: set[str] = set()
    for group in data["groups"]:
        for item in group_tools(group, data, platform):
            in_groups.add(item["id"])
            if item["id"] not in ids:
                errors.append(f"{platform}: tool {item['id']} of group {group['id']} is not in the tools table")
        if group["model"] and "model:" + group["model"] not in ids and group["model"] != "transcribe":
            errors.append(f"{platform}: model row of group {group['id']} is not in the tools table")
    for rid in row_ids:
        if rid.startswith("model:"):
            if rid[6:] not in {g["model"] for g in data["groups"] if g["model"]}:
                errors.append(f"{platform}: model row {rid} is in no group")
        elif rid not in in_groups and rid not in data["core"]:
            errors.append(f"{platform}: tools table row {rid} is in no group")
    return errors


# --- stav skupiny --------------------------------------------------------------------------------------------------------

def tool_state_from_row(row: dict) -> dict:
    """Z riadka tabuľky: {found, warning}."""
    return {"found": bool(row.get("found")), "warning": bool(row.get("warning"))}


def group_state(group: dict, data: dict, platform: str, states: dict[str, dict]) -> dict:
    """Stav skupiny z `states` (id nástroja → {found, warning}; model prekladu pod kľúčom „model:translate“).
    state: ready | attention (všetko je, no niečo upozorňuje) | missing (chýba potrebná časť) | builtin (nič netreba nainštalovať).
    missing = chýbajúce potrebné časti (aj model), optional_missing = chýbajúce nepovinné, warnings = nájdené s upozornením."""
    items = group_tools(group, data, platform)
    missing: list[str] = []
    optional_missing: list[str] = []
    warnings: list[str] = []
    for item in items:
        state = states.get(item["id"]) or {"found": False, "warning": False}
        if item["tool"]["system"]:
            continue
        if not state["found"]:
            (optional_missing if item["optional"] else missing).append(item["id"])
        elif state["warning"] and not (group["model"] == "transcribe" and item["id"] == "whisper.cpp"):
            warnings.append(item["id"])
    if group["model"] == "transcribe":
        whisper = states.get("whisper.cpp") or {"found": False, "warning": False}
        if not whisper["found"] or whisper["warning"]:
            missing.append("model:transcribe")
    elif group["model"] == "translate":
        if not (states.get("model:translate") or {}).get("found"):
            missing.append("model:translate")
    if missing:
        kind = "missing"
    elif warnings:
        kind = "attention"
    elif not items and not group["model"]:
        kind = "builtin"
    else:
        kind = "ready"
    return {"state": kind, "missing": missing, "optional_missing": optional_missing, "warnings": warnings}


def installable_missing(state: dict) -> list[str]:
    """Nástroje (nie modely), ktoré chýbajú a dali by sa nainštalovať: potrebné aj nepovinné."""
    return [i for i in state["missing"] + state["optional_missing"] if not i.startswith("model:")]


# --- príkazy ---------------------------------------------------------------------------------------------------------------

def manual_command(tool: dict, platform: str) -> list[str] | None:
    """Príkaz, ktorým sa nástroj nainštaluje ručne (na zobrazenie): brew / winget / apt. None = žiadny balík."""
    if platform == "mac":
        if tool["brew"]:
            return ["brew", "install", *tool["brew"]]
        if tool["brewCask"]:
            return ["brew", "install", "--cask", *tool["brewCask"]]
    elif platform == "windows":
        if tool["winget"]:
            return ["winget", "install", "-e", "--id", tool["winget"]]
    elif tool["apt"]:
        return ["sudo", "apt", "install", *tool["apt"]]
    return None


def brew_commands(tools: list[dict], brew: str | None) -> list[list[str]]:
    """Mac: `brew install <vzorce>` a `brew install --cask <cask>` (jeden príkaz na druh). Bez brew s plnou cestou nič."""
    if not brew or not os.path.isabs(brew):
        return []
    formulae = [p for t in tools for p in t["brew"] if rsc_toolupdates.valid_package(p)]
    casks = [p for t in tools for p in t["brewCask"] if rsc_toolupdates.valid_package(p)]
    commands: list[list[str]] = []
    if formulae:
        commands.append([brew, "install", *dict.fromkeys(formulae)])
    if casks:
        commands.append([brew, "install", "--cask", *dict.fromkeys(casks)])
    return commands


def apt_commands(tools: list[dict], installer: list[str] | None) -> tuple[list[list[str]], list[list[str]]]:
    """Linux: (príkazy na spustenie, príkazy na zobrazenie). `installer` = apt_installer() (pkexec apt-get install -y); None = bez pkexec:
    nič sa nespustí a ukáže sa `sudo apt install …` pre Terminál."""
    packages = list(dict.fromkeys(p for t in tools for p in t["apt"] if rsc_toolupdates.valid_package(p)))
    if not packages:
        return [], []
    if installer:
        command = [*installer, *packages]
        return [command], [command]
    return [], [["sudo", "apt", "install", *packages]]


def winget_commands(ids_and_tools: list[dict], make) -> list[list[str]]:
    """Windows: jeden príkaz winget na nástroj (`make(id)` = ffmpeg_install_command; None, keď winget nie je)."""
    commands: list[list[str]] = []
    for tool in ids_and_tools:
        if tool["winget"] and valid_winget_id(tool["winget"]):
            command = make(tool["winget"])
            if command:
                commands.append(command)
    return commands


def install_plan(group: dict, data: dict, platform: str, state: dict, *, brew: str | None = None,
                 apt_installer: list[str] | None = None, winget=None) -> dict:
    """Čo sa dá pre túto skupinu nainštalovať: {run: [príkazy po potvrdení], show: [príkazy na zobrazenie], settings: bool, manual: [id]}.
    `settings` = potrebné kroky vedú do Nastavení (model; whisper.cpp na Windowse má vlastný inštalátor v Nastaveniach).
    `manual` = chýbajúce nástroje, pre ktoré tento systém nemá automatický spôsob (ich návod je v „Ako na to ručne“)."""
    wanted = installable_missing(state)
    settings = any(i.startswith("model:") for i in state["missing"])
    run: list[list[str]] = []
    show: list[list[str]] = []
    covered: set[str] = set()   # nástroje, ktoré sa po potvrdení nainštalujú (alebo majú vlastný inštalátor v Nastaveniach)
    if platform == "mac":
        ids = [i for i in wanted if data["tools"][i]["brew"] or data["tools"][i]["brewCask"]]
        run = brew_commands([data["tools"][i] for i in ids], brew)
        show = run
        covered = set(ids) if run else set()
    elif platform == "windows":
        make = winget or (lambda _id: None)
        for item_id in wanted:
            tool = data["tools"][item_id]
            if tool["installVia"].get("windows") == "settings":
                settings = True
                covered.add(item_id)
            elif tool["winget"] and valid_winget_id(tool["winget"]):
                command = make(tool["winget"])
                if command:
                    run.append(command)
                    covered.add(item_id)
        show = [c for c in run]
    else:
        ids = [i for i in wanted if data["tools"][i]["apt"]]
        run, show = apt_commands([data["tools"][i] for i in ids], apt_installer)
        covered = set(ids) if run else set()
    return {"run": run, "show": show, "settings": settings, "manual": [i for i in wanted if i not in covered]}


# --- návod „Ako na to ručne“ ---------------------------------------------------------------------------------------------

def guide(group: dict, data: dict, platform: str, state: dict) -> list[dict]:
    """Kroky návodu pre chýbajúce nástroje (a pri nájdených žiadne): [{tool, command (text alebo None), url, license}].
    Text viet je v okne (prekladá sa tam); tu len údaje, aby oba systémy ukázali to isté."""
    steps = []
    for item_id in state["missing"] + state["optional_missing"]:
        tool = data["tools"].get(item_id)
        if tool is None:
            continue
        command = manual_command(tool, platform)
        steps.append({"tool": item_id, "command": rsc_toolupdates.command_text(command) if command else None,
                      "url": tool["url"] if rsc_toolupdates.https_only(tool["url"]) else "",
                      "license": tool["license"], "optional": item_id in state["optional_missing"]})
    return steps


def licence_line(group: dict, data: dict, platform: str) -> list[dict]:
    """Licencia každého nástroja skupiny na tomto systéme: [{tool, license (alebo None), bundled False}]. Appka žiadny z nich nepribaľuje."""
    return [{"tool": i["id"], "license": i["tool"]["license"]} for i in group_tools(group, data, platform) if not i["tool"]["system"]]


# --- skrývanie položiek ponúk ---------------------------------------------------------------------------------------------

def parse_hidden(value) -> set[str]:
    """Skryté skupiny z uloženej hodnoty (čiarkou oddelený text alebo zoznam)."""
    if isinstance(value, (list, tuple)):
        parts = [str(v) for v in value]
    elif isinstance(value, str):
        parts = value.split(",")
    else:
        parts = []
    return {p.strip() for p in parts if re.fullmatch(r"[A-Za-z0-9_-]+", p.strip() or "")}


def serialize_hidden(hidden: set[str]) -> str:
    return ",".join(sorted(hidden))


def menu_hidden(data: dict, hidden: set[str], key: str) -> bool:
    """Je položka ponuky `key` skrytá? Skrytá je, keď sú skryté VŠETKY skupiny, ktoré ju majú (jedna skupina = jeden vypínač)."""
    owners = [g["id"] for g in data["groups"] if key in g["menu"]]
    return bool(owners) and all(o in hidden for o in owners)


def set_group_hidden(hidden: set[str], group_id: str, is_hidden: bool) -> set[str]:
    result = set(hidden)
    (result.add if is_hidden else result.discard)(group_id)
    return result


def tidy_separators(kinds: list[str]) -> list[bool]:
    """Ktoré položky ponuky ostanú viditeľné po skrytí: `kinds` = „item“ (viditeľná položka), „hidden“, „sep“ (oddeľovač).
    Oddeľovač zmizne na začiatku, na konci a ak by susedil s iným oddeľovačom."""
    visible = [k == "item" for k in kinds]
    last_item = False
    pending: int | None = None
    for index, kind in enumerate(kinds):
        if kind == "sep":
            if last_item and pending is None:
                pending = index
        elif kind == "item":
            if pending is not None:
                visible[pending] = True
                pending = None
            last_item = True
    return visible


# --- výber z inštalátora (Windows) -------------------------------------------------------------------------------------------

def parse_installer_choice(content: str, data: dict, platform: str = "windows") -> list[str] | None:
    """Súbor od inštalátora: riadok `groups=a,b,c` = čo si človek vybral. None = súbor nič nehovorí (chýba, poškodený).
    Neznáme id sa zahodia; prázdny zoznam (`groups=`) je platný: nič nevybral."""
    for line in (content or "").splitlines():
        match = re.fullmatch(r"\s*groups\s*=\s*([A-Za-z0-9_,\s-]*)", line)
        if match:
            known = {g["id"] for g in groups_for(data, platform)}
            chosen = [p.strip() for p in match.group(1).split(",") if p.strip()]
            return [p for p in dict.fromkeys(chosen) if p in known]
    return None


def hidden_after_choice(data: dict, chosen: list[str], platform: str = "windows") -> set[str]:
    """Nevybrané skupiny, ktoré majú položky ponuky, sa skryjú (skupiny len s nástrojmi sa neskrývajú – nič nepridávajú do ponúk)."""
    return {g["id"] for g in groups_for(data, platform) if g["menu"] and g["id"] not in chosen}


def choice_is_explicit(data: dict, chosen: list[str], platform: str = "windows") -> bool:
    """Človek v inštalátore niečo odškrtol (inak len klikol Ďalej s predvoleným „všetko“: Funkcie sa samy neotvoria, hlási ich posledná karta tipov)."""
    return {g["id"] for g in groups_for(data, platform)} - set(chosen) != set()


def installer_token(size: int, mtime_ns: int) -> str:
    return f"{size}:{mtime_ns}"


def installer_file(app_folder: str | None) -> str | None:
    return os.path.join(app_folder, INSTALLER_FILE) if app_folder else None
