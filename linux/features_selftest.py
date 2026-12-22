#!/usr/bin/env python3
"""Test funkcií a doplnkov (rsc_features.py + features.json) bez Qt a bez siete: všetky jazyky, zhoda skupín s tabuľkami nástrojov,
výpočet stavu z falošných stavov, skladanie príkazov (nič sa nespúšťa), skrývanie položiek ponúk, výber z inštalátora.
    python3 linux/features_selftest.py"""
from __future__ import annotations

import json
import os
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_features as f  # noqa: E402

failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    failed += 0 if ok else 1
    print(("ok    " if ok else "FAIL  ") + what)


data = f.load()
check(len(data["groups"]) >= 10, "skupiny sa načítali")
check(f.validate(data) == [], f"obsah je v poriadku {f.validate(data)[:3]}")
check(f.load(Path("/nonexistent/features.json")) == {"core": [], "aliases": {}, "tools": {}, "groups": [], "helperTabs": {}}, "chýbajúci súbor nepadne")
check(set(data["helperTabs"]) == {"docs", "media", "net"} and "ffmpeg" in data["helperTabs"]["media"], "karty okna Pomocné nástroje sa načítali")
with tempfile.TemporaryDirectory() as folder:
    broken = Path(folder) / "features.json"
    broken.write_text(json.dumps({"tools": {"a": 5, "b": {"url": 3, "apt": "x", "platforms": ["zzz"]}},
                                  "groups": ["x", {"id": 5}, {"id": "g", "title": {"sk": 1}, "tools": [5, {"id": "b"}], "menu": ["nonsense", "tv"]}]}))
    loaded = f.load(broken)
    check(len(loaded["groups"]) == 1 and loaded["groups"][0]["menu"] == ["tv"] and loaded["tools"]["b"]["platforms"] == list(f.PLATFORMS)
          and loaded["tools"]["b"]["apt"] == [] and isinstance(f.validate(loaded), list), "poškodený súbor: typy sa ošetria, validate nepadne")
    broken.write_text("[1]")
    check(f.load(broken)["groups"] == [], "súbor, ktorý nie je objekt")

# --- skupiny a tabuľky nástrojov (každý systém: falošné riadky podľa skutočných tabuliek) ---
MAC_ROWS = ["rsync", "ssh", "tar", "7-Zip", "LibreOffice", "Ghostscript", "qpdf", "whisper.cpp", "ffmpeg", "MKVToolNix", "Ollama", "model:translate", "rclone", "Homebrew"]
LINUX_ROWS = ["core", "rsync", "ssh", "bsdtar", "7-Zip", "secret-tool", "gio", "libheif", "pdfunite", "qpdf", "Ghostscript", "tesseract", "whisper.cpp",
              "ffmpeg", "MKVToolNix", "Ollama", "model:translate", "rclone", "udisks2", "exfatprogs", "dosfstools", "ntfs-3g", "LibreOffice"]
WINDOWS_ROWS = ["core", "rsync", "ssh", "tar", "7-Zip", "HEIC", "pdfmerge", "Ghostscript", "whisper.cpp", "ffmpeg", "MKVToolNix", "Ollama", "model:translate", "rclone", "LibreOffice"]
for platform, rows in (("mac", MAC_ROWS), ("linux", LINUX_ROWS), ("windows", WINDOWS_ROWS)):
    errors = f.check_tables(data, platform, rows)
    check(errors == [], f"{platform}: skupiny zodpovedajú tabuľke nástrojov {errors[:2]}")
check(f.check_tables(data, "linux", LINUX_ROWS + ["novy-nastroj"]) != [], "nový riadok tabuľky bez skupiny sa zachytí")
check(f.check_tables(data, "linux", [r for r in LINUX_ROWS if r != "tesseract"]) != [], "nástroj skupiny chýbajúci v tabuľke sa zachytí")
check(f.row_id({"name": "Office", "id": ""}, data["aliases"]) == "LibreOffice" and f.row_id({"name": "x", "id": "model:translate"}) == "model:translate", "id a alias riadka")
check({g["id"] for g in f.groups_for(data, "mac")} >= {"transcribe", "translate", "cloud", "pdf", "video", "office", "tv", "ocr", "ai", "archives"}
      and "devices" not in {g["id"] for g in f.groups_for(data, "mac")} and "photos" not in {g["id"] for g in f.groups_for(data, "mac")}, "skupiny na macOS")
check("devices" in {g["id"] for g in f.groups_for(data, "linux")} and "photos" in {g["id"] for g in f.groups_for(data, "windows")}, "skupiny na Linuxe a Windowse")
# Pridanie skupiny = jeden záznam: nová skupina s existujúcim nástrojom prejde kontrolou.
extra = json.loads(json.dumps(data))
extra["groups"].append({"id": "extra", "title": {l: "x" for l in f.LANGS}, "summary": {l: "y" for l in f.LANGS}, "download": {}, "tools": [{"id": "qpdf", "optional": False}],
                        "model": None, "menu": [], "settings": None})
check(f.validate(extra) == [], "pridanie skupiny je jeden záznam")

# --- stav ---
def st(found=True, warning=False):
    return {"found": found, "warning": warning}

by_id = {g["id"]: g for g in data["groups"]}
s = f.group_state(by_id["transcribe"], data, "mac", {"whisper.cpp": st(False), "ffmpeg": st(False)})
check(s["state"] == "missing" and s["missing"] == ["whisper.cpp", "ffmpeg", "model:transcribe"], f"prepis: nič nie je {s}")
s = f.group_state(by_id["transcribe"], data, "mac", {"whisper.cpp": st(True, True), "ffmpeg": st(True)})
check(s["state"] == "missing" and s["missing"] == ["model:transcribe"] and s["warnings"] == [], "prepis: whisper je, model chýba (upozornenie na model nie je upozornenie na nástroj)")
s = f.group_state(by_id["transcribe"], data, "mac", {"whisper.cpp": st(True), "ffmpeg": st(True)})
check(s["state"] == "ready" and not s["missing"], "prepis hotový")
s = f.group_state(by_id["translate"], data, "linux", {"Ollama": st(True, True), "model:translate": st(True)})
check(s["state"] == "attention" and s["warnings"] == ["Ollama"], "Ollama nebeží = upozornenie, nie chýba")
s = f.group_state(by_id["translate"], data, "linux", {"Ollama": st(True), "model:translate": st(False)})
check(s["state"] == "missing" and s["missing"] == ["model:translate"], "preklad: chýba model")
s = f.group_state(by_id["pdf"], data, "linux", {"Ghostscript": st(True), "qpdf": st(False), "pdfunite": st(False)})
check(s["state"] == "ready" and s["optional_missing"] == ["qpdf", "pdfunite"], "PDF: nepovinné nie sú dôvod na „chýba“")
s = f.group_state(by_id["pdf"], data, "mac", {"Ghostscript": st(True, True), "qpdf": st(True)})
check(s["state"] == "attention" and s["warnings"] == ["Ghostscript"] and s["optional_missing"] == [], "príliš stará Ghostscript = upozornenie; pdfunite na macOS neexistuje")
s = f.group_state(by_id["archives"], data, "mac", {"tar": st(False), "7-Zip": st(False)})
check(s["state"] == "ready" and s["optional_missing"] == ["7-Zip"] and s["missing"] == [], "tar je súčasť systému: nikdy nechýba")
s = f.group_state(by_id["ocr"], data, "mac", {})
check(s["state"] == "builtin" and f.group_state(by_id["ai"], data, "windows", {})["state"] == "builtin", "skupina bez nástrojov na tomto systéme = súčasť systému")
check(f.group_state(by_id["ocr"], data, "linux", {})["state"] == "missing", "OCR na Linuxe: tesseract chýba")
check(f.installable_missing({"missing": ["whisper.cpp", "model:transcribe"], "optional_missing": ["ffmpeg"]}) == ["whisper.cpp", "ffmpeg"], "modely sa nikdy nesťahujú tlačidlom Nainštalovať")
check(f.group_state(by_id["video"], data, "linux", {})["missing"] == ["MKVToolNix"], "stav bez známych riadkov = chýba")

# --- príkazy ---
T = data["tools"]
check(f.manual_command(T["ffmpeg"], "mac") == ["brew", "install", "ffmpeg"] and f.manual_command(T["LibreOffice"], "mac") == ["brew", "install", "--cask", "libreoffice"], "ručný príkaz mac")
check(f.manual_command(T["MKVToolNix"], "windows") == ["winget", "install", "-e", "--id", "MoritzBunkus.MKVToolNix"] and f.manual_command(T["whisper.cpp"], "windows") is None, "ručný príkaz windows")
check(f.manual_command(T["LibreOffice"], "linux") == ["sudo", "apt", "install", "libreoffice-writer", "libreoffice-calc", "libreoffice-impress"] and f.manual_command(T["Ollama"], "linux") is None, "ručný príkaz linux")
state = f.group_state(by_id["transcribe"], data, "mac", {"whisper.cpp": st(False), "ffmpeg": st(False)})
# Od Pythonu 3.13 na Windowse „/opt“ bez písmena disku nie je úplná cesta.
BREW = ("C:" if os.name == "nt" else "") + "/opt/homebrew/bin/brew"
plan = f.install_plan(by_id["transcribe"], data, "mac", state, brew=BREW)
check(plan["run"] == [[BREW, "install", "whisper-cpp", "ffmpeg"]] and plan["settings"] and plan["manual"] == [], f"plán mac {plan}")
check(f.install_plan(by_id["transcribe"], data, "mac", state, brew=None)["run"] == [] and f.install_plan(by_id["transcribe"], data, "mac", state, brew="brew")["run"] == []
      and f.install_plan(by_id["transcribe"], data, "mac", state, brew=None)["manual"] == ["whisper.cpp", "ffmpeg"], "bez brew s plnou cestou sa nič nespustí")
state = f.group_state(by_id["office"], data, "mac", {"LibreOffice": st(False)})
check(f.install_plan(by_id["office"], data, "mac", state, brew=BREW)["run"] == [[BREW, "install", "--cask", "libreoffice"]], "cask")
state = f.group_state(by_id["pdf"], data, "linux", {"Ghostscript": st(False), "qpdf": st(False), "pdfunite": st(True)})
plan = f.install_plan(by_id["pdf"], data, "linux", state, apt_installer=["/usr/bin/pkexec", "/usr/bin/apt-get", "install", "-y"])
check(plan["run"] == [["/usr/bin/pkexec", "/usr/bin/apt-get", "install", "-y", "ghostscript", "qpdf"]] and plan["show"] == plan["run"], f"plán linux {plan}")
plan = f.install_plan(by_id["pdf"], data, "linux", state, apt_installer=None)
check(plan["run"] == [] and plan["show"] == [["sudo", "apt", "install", "ghostscript", "qpdf"]] and plan["manual"] == ["Ghostscript", "qpdf"], "bez pkexec: len príkaz pre Terminál")
state = f.group_state(by_id["translate"], data, "linux", {"Ollama": st(False)})
plan = f.install_plan(by_id["translate"], data, "linux", state, apt_installer=["/usr/bin/pkexec", "/usr/bin/apt-get", "install", "-y"])
check(plan["run"] == [] and plan["manual"] == ["Ollama"] and plan["settings"], "Ollama na Linuxe nemá balík apt: len návod; model vedie do Nastavení")
state = f.group_state(by_id["transcribe"], data, "windows", {"whisper.cpp": st(False), "ffmpeg": st(False)})
plan = f.install_plan(by_id["transcribe"], data, "windows", state,
                      winget=lambda pid: ["C:\\w\\winget.exe", "install", "--id", pid, "-e"])
check(plan["run"] == [["C:\\w\\winget.exe", "install", "--id", "Gyan.FFmpeg", "-e"]] and plan["settings"] and plan["manual"] == [], f"plán windows (whisper.cpp = Nastavenia) {plan}")
plan = f.install_plan(by_id["transcribe"], data, "windows", state, winget=lambda pid: None)
check(plan["run"] == [] and plan["manual"] == ["ffmpeg"], "bez wingetu sa nič nespustí")
evil = json.loads(json.dumps(data))
evil["tools"]["ffmpeg"]["apt"] = ["ok; rm -rf /", "--option"]
evil["tools"]["ffmpeg"]["winget"] = "x y"
evil["tools"]["ffmpeg"]["brew"] = ["-evil"]
check(f.apt_commands([evil["tools"]["ffmpeg"]], ["pkexec"]) == ([], []) and f.brew_commands([evil["tools"]["ffmpeg"]], "/b/brew") == []
      and f.winget_commands([evil["tools"]["ffmpeg"]], lambda i: ["w", i]) == [], "zlé názvy balíkov sa do príkazu nedostanú")
state = f.group_state(by_id["video"], data, "linux", {})
steps = f.guide(by_id["video"], data, "linux", state)
check(steps == [{"tool": "MKVToolNix", "command": "sudo apt install mkvtoolnix", "url": "https://mkvtoolnix.download/downloads.html", "license": "GPL", "optional": False}], f"návod {steps}")
check(all(not s["url"] or s["url"].startswith("https://") for p in f.PLATFORMS for g in data["groups"]
          for s in f.guide(g, data, p, {"missing": [e["id"] for e in g["tools"]], "optional_missing": []})), "návod: len https")
check({x["tool"]: x["license"] for x in f.licence_line(by_id["pdf"], data, "mac")} == {"Ghostscript": "AGPL", "qpdf": None}, "licencie len tam, kde ich repo uvádza")

# --- skrývanie ---
check(f.parse_hidden("tv, ai,,x y,../z") == {"tv", "ai"} and f.parse_hidden(None) == set() and f.parse_hidden(["tv", 5]) == {"tv", "5"}, "čítanie uložených skrytých skupín")
check(f.serialize_hidden({"tv", "ai"}) == "ai,tv" and f.parse_hidden(f.serialize_hidden({"tv", "ai"})) == {"tv", "ai"}, "uloženie je okružné")
check(f.menu_hidden(data, {"tv"}, "tv") and not f.menu_hidden(data, set(), "tv") and not f.menu_hidden(data, {"tv"}, "pdf"), "položky TV sa skryjú len so skupinou TV")
check(not f.menu_hidden(data, {"zzz"}, "tv") and not f.menu_hidden(data, {"tv"}, "neznamy"), "neznáma skupina ani kľúč nič neskryje")
check(f.set_group_hidden(set(), "tv", True) == {"tv"} and f.set_group_hidden({"tv"}, "tv", False) == set(), "prepínač skupiny")
check(all(f.menu_hidden(data, {g["id"]}, k) for g in data["groups"] for k in g["menu"]), "každý kľúč ponuky sa dá skryť svojou skupinou")
check(f.tidy_separators(["sep", "item", "sep", "sep", "item", "sep"]) == [False, True, True, False, True, False], "oddeľovače: úvodný, dvojitý a záverečný zmiznú")
check(f.tidy_separators(["item", "sep", "hidden", "sep", "item"]) == [True, True, False, False, True], "oddeľovače medzi skrytými položkami")
check(f.tidy_separators(["hidden", "sep", "hidden"]) == [False, False, False], "samé skryté = ani oddeľovač")

# --- inštalátor ---
check(f.parse_installer_choice("groups=transcribe,tv, nonsense ,transcribe\n", data) == ["transcribe", "tv"], "výber z inštalátora")
check(f.parse_installer_choice("groups=\n", data) == [] and f.parse_installer_choice("zle", data) is None and f.parse_installer_choice("", data) is None, "prázdny výber je platný, poškodený nič")
check(f.parse_installer_choice("groups=devices,ocr", data, "windows") == ["ocr"], "skupina, ktorá na tomto systéme nie je, sa zahodí")
hidden = f.hidden_after_choice(data, ["transcribe"])
check("tv" in hidden and "translate" in hidden and "transcribe" not in hidden and "office" not in hidden and "archives" not in hidden, "nevybrané skupiny s ponukami sa skryjú, ostatné nie")
check(f.hidden_after_choice(data, [g["id"] for g in data["groups"]]) == set(), "vybrané všetko = nič sa neskryje")
check(not f.choice_is_explicit(data, [g["id"] for g in f.groups_for(data, "windows")]) and f.choice_is_explicit(data, ["tv"]) and f.choice_is_explicit(data, []), "výber „všetko“ nie je zámerný výber")
check(f.installer_token(10, 20) == "10:20" and f.installer_file(None) is None and f.installer_file("/a").endswith(f.INSTALLER_FILE), "token a cesta súboru od inštalátora")

# --- inštalátor pre Windows (packaging/windows/installer.iss) je zosúladený s features.json (generuje ho skript; tu sa len kontroluje) ---
iss = (Path(__file__).resolve().parent.parent / "packaging" / "windows" / "installer.iss").read_text(encoding="utf-8")
windows_groups = f.groups_for(data, "windows")
languages_in_iss = ("en", "sk", "cs", "fr", "es", "pl")
check(all(f"[Languages]" in iss and f'Name: "{l}";' in iss for l in languages_in_iss), "inštalátor má všetkých šesť jazykov")
missing_msgs = [f"{lang}.FeatGroup{g['id'][:1].upper() + g['id'][1:]}={g['title'][lang]}" for g in windows_groups for lang in f.LANGS
                if f"{lang}.FeatGroup{g['id'][:1].upper() + g['id'][1:]}={g['title'][lang]}\n" not in iss]
check(not missing_msgs, f"inštalátor: názvy skupín vo všetkých jazykoch zodpovedajú features.json {missing_msgs[:2]}")
import re as _re
ids_in_iss = _re.findall(r"^\s+\d+: Result := '([a-z0-9_-]+)';$", iss, _re.M)
check(ids_in_iss == [g["id"] for g in windows_groups] and f"FeatureCount = {len(windows_groups)};" in iss, f"inštalátor: zoznam skupín je rovnaký ako pre Windows vo features.json {ids_in_iss}")
check(all(f"{lang}.Features{part}=" in iss for lang in f.LANGS for part in ("Caption", "Sub", "Desc")), "inštalátor: text stránky vo všetkých jazykoch")
check("not WizardSilent" in iss and "not WasUpgrade" in iss and "ShouldSkipPage" in iss and "IsUpgrade" in iss.split("ShouldSkipPage", 1)[1][:200],
      "inštalátor: tichá inštalácia a aktualizácia nezapíšu výber ani nezobrazia stránku")
check(f.INSTALLER_FILE in iss and "groups=" in iss and f.INSTALLER_FILE in iss.split("[UninstallDelete]")[1][:200], "inštalátor: súbor s výberom sa pri odinštalovaní zmaže a meno sedí s appkou")
sys.exit(1 if failed else 0)
