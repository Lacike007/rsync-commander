"""„Zvukové stopy a titulky…“ pre súbory MKV (a MKA, MKS, WebM): zoznam stôp z `mkvmerge -J`, uloženie NOVÉHO súboru
bez odškrtnutých stôp (`mkvmerge`) a uloženie titulkov zvlášť (`mkvextract`). Spoločné pre okno Qt (rsync_commander.py);
na macOS to isté robí MKVTracks.swift. Čistý Python bez Qt.

MKVToolNix (GPL) sa len spúšťa, nepribaľuje sa. Zásady (bezpečnosť):
- programy sa spúšťajú so zoznamom argumentov (žiadny shell), stdin do null, cesta k filmu vždy absolútna (nikdy nezačne „-“);
- metadáta súboru sú nedôveryhodné: JSON sa číta opatrne (každé pole voliteľné, typ sa overuje), texty bez riadiacich znakov
  a skrátené; názvy výstupných súborov sa skladajú len zo znakov [A-Za-z0-9_-] z jazyka;
- originál sa nikdy neprepíše: výstup má voľné meno „<názov> (upravené)<prípona>“ (2, 3, …), píše sa do čiastočného súboru
  a pod konečným menom sa objaví až po úspechu, bez prepísania cudzieho súboru; po zrušení či chybe sa čiastočné súbory zmažú;
- priebeh sa číta z riadkov „#GUI#progress NN%“ (`--gui-mode`), beh sa dá zrušiť (terminate, po 3 s kill).

Texty pre používateľa idú cez T(); volajúci si nastaví vlastný preklad (rsc_mkv.T = …).
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unicodedata
from typing import Callable

T: Callable[[str], str] = lambda text: text  # noqa: E731

EXTENSIONS = (".mkv", ".mka", ".mks", ".webm")
IDENTIFY_TIMEOUT = 60.0
IDENTIFY_MAX_OUTPUT = 16 << 20
KILL_AFTER = 3.0
TYPES = ("video", "audio", "subtitles")
# kodek titulkov (codec_id) → prípona súboru; S_VOBSUB sa ukladá ako dvojica .idx + .sub
SUBTITLE_EXTENSIONS = {"S_TEXT/UTF8": "srt", "S_TEXT/ASCII": "srt", "S_TEXT/ASS": "ass", "S_TEXT/SSA": "ssa",
                       "S_TEXT/WEBVTT": "vtt", "S_HDMV/PGS": "sup", "S_VOBSUB": "idx", "S_HDMV/TEXTST": "textst",
                       "S_DVBSUB": "sub"}
# 3-písmenový kód → 2-písmenový (z nástroja mkv v tools; len bežné jazyky, inak ostane pôvodný kód)
_LANGS = {"cs": "cze ces", "sk": "slo slk", "en": "eng", "de": "ger deu", "hu": "hun", "pl": "pol", "fr": "fre fra",
          "es": "spa", "it": "ita", "ru": "rus", "uk": "ukr", "pt": "por", "nl": "dut nld", "sv": "swe", "da": "dan",
          "no": "nor nob nno", "fi": "fin", "hr": "hrv", "sr": "srp", "sl": "slv", "ro": "rum ron", "bg": "bul",
          "el": "gre ell", "tr": "tur", "ja": "jpn", "zh": "chi zho", "ko": "kor", "ar": "ara", "he": "heb",
          "hi": "hin", "th": "tha", "vi": "vie", "id": "ind", "et": "est", "lv": "lav", "lt": "lit"}
CODE2 = {c3: c2 for c2, c3s in _LANGS.items() for c3 in c3s.split()}


class MkvError(Exception):
    """Čitateľná správa pre používateľa."""


def is_mkv(path: str) -> bool:
    return os.path.splitext(path)[1].lower() in EXTENSIONS


# ------------------------------------------------------------------------------------------ rozbor `mkvmerge -J`

def clean(value, limit: int = 200) -> str:
    """Text z metadát súboru: len reťazec, bez riadiacich a formátovacích znakov (aj bidi), najviac `limit` znakov."""
    if not isinstance(value, str):
        return ""
    text = "".join(" " if ch in "\r\n\t" else ch for ch in value
                   if ch in "\r\n\t" or unicodedata.category(ch)[0] != "C")
    return " ".join(text.split())[:limit]


def _language(props: dict) -> str:
    ietf = clean(props.get("language_ietf"), 40).split("-")[0].lower()
    old = clean(props.get("language"), 40).lower()
    code = ietf or old or "und"
    code = CODE2.get(code, code)
    return code if code.isascii() and all(ch.isalnum() or ch in "_-" for ch in code) else "und"


def _detail(kind: str, props: dict) -> str:
    if kind == "audio":
        channels = props.get("audio_channels")
        if isinstance(channels, int) and not isinstance(channels, bool) and 0 < channels < 100:
            return {1: "mono", 2: "stereo", 6: "5.1", 8: "7.1"}.get(channels, f"{channels}ch")
    elif kind == "video":
        size = clean(props.get("pixel_dimensions"), 20)
        if size and all(ch.isdigit() or ch == "x" for ch in size):
            return size.replace("x", "×")
    return ""


def parse_tracks(json_text: str) -> list[dict]:
    """Stopy video, zvuk a titulky z výstupu `mkvmerge -J`: [{id, type, lang, codec, codec_id, detail, name, default, forced}].
    Iné druhy stôp (tlačidlá) sa vynechajú – mkvmerge ich pri výbere stôp ponechá. Zlý JSON či súbor, ktorý mkvmerge
    nepozná, dá MkvError."""
    try:
        data = json.loads(json_text)
    except (ValueError, RecursionError, TypeError):
        raise MkvError(T("mkvmerge nevie prečítať tento súbor."))
    if not isinstance(data, dict):
        raise MkvError(T("mkvmerge nevie prečítať tento súbor."))
    container = data.get("container")
    if not isinstance(container, dict) or container.get("recognized") is not True:
        errors = data.get("errors")
        detail = clean(errors[0], 300) if isinstance(errors, list) and errors else ""
        raise MkvError(T("Súbor nie je video, ktoré mkvmerge pozná.") + (" " + detail if detail else ""))
    tracks: list[dict] = []
    seen: set[int] = set()
    raw = data.get("tracks")
    for item in raw if isinstance(raw, list) else []:
        if not isinstance(item, dict):
            continue
        tid, kind = item.get("id"), item.get("type")
        if not isinstance(tid, int) or isinstance(tid, bool) or tid < 0 or tid in seen or kind not in TYPES:
            continue
        seen.add(tid)
        props = item.get("properties")
        props = props if isinstance(props, dict) else {}
        tracks.append({"id": tid, "type": kind, "lang": _language(props), "codec": clean(item.get("codec"), 80) or "?",
                       "codec_id": clean(props.get("codec_id"), 80), "detail": _detail(kind, props),
                       "name": clean(props.get("track_name")), "default": props.get("default_track") is True,
                       "forced": props.get("forced_track") is True})
    if not tracks:
        raise MkvError(T("V súbore nie je žiadna stopa."))
    return tracks


def load_tracks(mkvmerge: str, path: str, cancel: threading.Event | None = None) -> list[dict]:
    """Spustí `mkvmerge -J` (vo vlákne na pozadí – súbor môže byť na pomalom disku) a rozbere výstup."""
    try:
        process = subprocess.Popen([mkvmerge, "-J", os.path.abspath(path)], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                   stderr=subprocess.DEVNULL, **_flags())
    except OSError as error:
        raise MkvError(str(error))
    timer = threading.Timer(IDENTIFY_TIMEOUT, process.kill)
    timer.start()
    try:
        out = process.stdout.read(IDENTIFY_MAX_OUTPUT + 1)
        process.wait()
    finally:
        timer.cancel()
        process.stdout.close()
    if len(out) > IDENTIFY_MAX_OUTPUT:
        raise MkvError(T("mkvmerge nevie prečítať tento súbor."))
    return parse_tracks(out.decode("utf-8", "replace"))


def _flags() -> dict:
    return {"creationflags": 0x08000000} if sys.platform == "win32" else {}   # CREATE_NO_WINDOW


# ------------------------------------------------------------------------------------------ mená súborov

def _exists(path: str) -> bool:
    return os.path.lexists(path)


def free_output(src: str, exists: Callable[[str], bool] = _exists) -> str:
    """Voľné meno vedľa originálu: „<názov> (upravené).mkv“, potom „(upravené 2)“, 3, … Prípona originálu malými písmenami."""
    stem, ext = os.path.splitext(os.path.abspath(src))
    ext = ext.lower()
    n = 1
    while True:
        path = f"{stem} (upravené{'' if n == 1 else ' ' + str(n)}){ext}"
        if not exists(path) and os.path.normcase(path) != os.path.normcase(os.path.abspath(src)):
            return path
        n += 1


def subtitle_extension(codec_id: str) -> str:
    return SUBTITLE_EXTENSIONS.get(codec_id, "sub")


def subtitle_targets(src: str, tracks: list[dict], ids: list[int] | set[int], exists: Callable[[str], bool] = _exists) -> list[tuple[int, str]]:
    """[(číslo stopy, cesta)] pre vybrané titulky: „<film>.<jazyk>[.forced].<prípona>“; kolízia (súbor už leží alebo rovnaké
    meno v tej istej dávke) → „<film>.<jazyk>[.forced].2.<prípona>“, 3, … Poradie podľa čísla stopy."""
    stem = os.path.splitext(os.path.abspath(src))[0]
    used: set[str] = set()
    out: list[tuple[int, str]] = []
    for track in sorted((t for t in tracks if t["type"] == "subtitles" and t["id"] in set(ids)), key=lambda t: t["id"]):
        lang = "".join(ch for ch in str(track.get("lang") or "und") if ch.isascii() and (ch.isalnum() or ch in "_-")) or "und"
        base = f"{stem}.{lang}" + (".forced" if track.get("forced") else "")
        ext = subtitle_extension(str(track.get("codec_id") or ""))
        n = 1
        while True:
            path = f"{base}{'' if n == 1 else '.' + str(n)}.{ext}"
            companion = path[:-3] + "sub" if ext == "idx" else None   # VobSub: .idx + .sub
            if path.lower() not in used and not exists(path) and not (companion and exists(companion)):
                break
            n += 1
        used.add(path.lower())
        out.append((track["id"], path))
    return out


# ------------------------------------------------------------------------------------------ príkazy

def remux_args(mkvmerge: str, src: str, out: str, tracks: list[dict], keep_ids: set[int] | list[int],
               default_ids: set[int] | list[int]) -> list[str]:
    """`mkvmerge --gui-mode -o <výstup> [výber stôp] [predvolené stopy] <film>`. V každom druhu, ktorý film má, sa ponechajú
    len `keep_ids` (nič → --no-video/--no-audio/--no-subtitles). Predvolenú stopu dostane z ponechaných zvukov a titulkov
    tá z `default_ids` (ostatné 0); ak nie je zvolená žiadna zvuková, predvolená je prvá ponechaná. Film je posledný, cesta absolútna."""
    keep, defaults = set(keep_ids), set(default_ids)
    args = [mkvmerge, "--gui-mode", "-o", out]
    for kind, option, none in (("video", "--video-tracks", "--no-video"), ("audio", "--audio-tracks", "--no-audio"),
                               ("subtitles", "--subtitle-tracks", "--no-subtitles")):
        of_kind = [t["id"] for t in tracks if t["type"] == kind]
        if not of_kind:
            continue
        kept = [i for i in of_kind if i in keep]
        args += [option, ",".join(str(i) for i in kept)] if kept else [none]
    for kind in ("audio", "subtitles"):
        kept = [t["id"] for t in tracks if t["type"] == kind and t["id"] in keep]
        chosen = next((i for i in kept if i in defaults), kept[0] if kind == "audio" and kept else None)
        for i in kept:
            args += ["--default-track-flag", f"{i}:{1 if i == chosen else 0}"]
    return args + [os.path.abspath(src)]


def extract_args(mkvextract: str, src: str, targets: list[tuple[int, str]]) -> list[str]:
    """`mkvextract --gui-mode tracks <film> <číslo>:<súbor> …`."""
    return [mkvextract, "--gui-mode", "tracks", os.path.abspath(src)] + [f"{tid}:{path}" for tid, path in targets]


def parse_gui_line(line: str) -> tuple[str, object] | None:
    """Riadok `--gui-mode` → ("progress", 0–100) | ("warning", text) | ("error", text); iné riadky None."""
    line = line.strip()
    if line.startswith("#GUI#progress"):
        try:
            return "progress", max(0, min(100, int(float(line.split()[-1].rstrip("%")))))
        except ValueError:
            return None
    if line.startswith("#GUI#warning"):
        return "warning", clean(line[len("#GUI#warning"):], 300)
    if line.startswith("#GUI#error"):
        return "error", clean(line[len("#GUI#error"):], 300)
    return None


# ------------------------------------------------------------------------------------------ beh

def run_gui(args: list[str], progress: Callable[[int], None] | None = None,
            cancel: threading.Event | None = None) -> tuple[int, list[str], list[str], bool]:
    """Spustí mkvmerge/mkvextract s `--gui-mode`; vráti (kód, varovania, chyby, zrušené). Čítanie výstupu beží vo vlastnom
    vlákne, takže sa dá zrušiť aj vtedy, keď program mlčí. Zrušenie: terminate, po KILL_AFTER s kill."""
    warnings: list[str] = []
    errors: list[str] = []
    process = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               text=True, encoding="utf-8", errors="replace", **_flags())

    def read() -> None:
        for line in process.stdout:
            event = parse_gui_line(line)
            if event is None:
                continue
            kind, value = event
            if kind == "progress" and progress:
                progress(value)   # type: ignore[arg-type]
            elif kind == "warning" and len(warnings) < 20:
                warnings.append(str(value))
            elif kind == "error" and len(errors) < 20:
                errors.append(str(value))
    reader = threading.Thread(target=read, daemon=True)
    reader.start()
    cancelled = False
    while True:
        try:
            process.wait(0.1)
            break
        except subprocess.TimeoutExpired:
            if cancel is not None and cancel.is_set():
                cancelled = True
                process.terminate()
                try:
                    process.wait(KILL_AFTER)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
                break
    reader.join(5)
    process.stdout.close()
    return process.returncode, warnings, errors, cancelled


def _remove(*paths: str) -> None:
    for path in paths:
        try:
            os.remove(path)
        except OSError:
            pass


def _make_workdir(folder: str) -> str:
    """Súkromný (0700) pracovný priečinok v cieľovom priečinku (ten istý zväzok). Nástroje píšu len do neho – nikdy
    priamo na odhadnuteľné meno v priečinku, kde môže ležať cudzí (aj symbolický) odkaz."""
    return tempfile.mkdtemp(prefix=".rsc-mkv-", dir=folder)


def _remove_workdir(path: str) -> None:
    shutil.rmtree(path, ignore_errors=True)


def _link_new(src: str, target: str) -> None:
    """Súbor `src` → `target` bez prepísania a bez nasledovania odkazu: tvrdý odkaz zlyhá (FileExistsError), ak meno už
    je (aj ako symbolický odkaz); súborový systém bez tvrdých odkazov: kontrola a premenovanie (na Windowse premenovanie
    nič neprepíše)."""
    try:
        os.link(src, target)
    except FileExistsError:
        raise
    except OSError:
        if os.path.lexists(target):
            raise FileExistsError(target)
        os.rename(src, target)
        return
    os.remove(src)


def _publish(part: str, out: str, exists: Callable[[str], bool] = _exists) -> str:
    """Hotový súbor → konečné meno bez prepísania cudzieho súboru; ak meno už je, nájde sa ďalšie voľné. Vráti konečnú cestu."""
    for _ in range(1000):
        target = out if not exists(out) else free_output(out.rsplit(" (", 1)[0] + os.path.splitext(out)[1])
        try:
            _link_new(part, target)
        except FileExistsError:
            out = target
            continue
        return target
    raise MkvError(T("Nepodarilo sa nájsť voľné meno súboru."))


def _publish_numbered(tmp: str, path: str) -> str:
    """Ako `_publish` pre titulky: obsadené meno → „<názov>.2.<prípona>“, 3, …"""
    stem, ext = os.path.splitext(path)
    for n in range(1, 1000):
        target = path if n == 1 else f"{stem}.{n}{ext}"
        if os.path.lexists(target):
            continue
        try:
            _link_new(tmp, target)
        except FileExistsError:
            continue
        return target
    raise MkvError(T("Nepodarilo sa nájsť voľné meno súboru."))


def remux(mkvmerge: str, src: str, tracks: list[dict], keep_ids, default_ids,
          progress: Callable[[int], None] | None = None, cancel: threading.Event | None = None) -> dict:
    """Uloží nový súbor bez odškrtnutých stôp. Vráti {"ok", "paths", "warnings", "error", "cancelled"}."""
    result: dict = {"ok": False, "paths": [], "warnings": [], "error": "", "cancelled": False}
    if not set(keep_ids) & {t["id"] for t in tracks}:
        result["error"] = T("Ponechajte aspoň jednu stopu.")
        return result
    out = free_output(src)
    try:
        work = _make_workdir(os.path.dirname(out))
    except OSError as error:
        result["error"] = str(error)
        return result
    part = os.path.join(work, "out" + os.path.splitext(out)[1])
    try:
        try:
            code, warnings, errors, cancelled = run_gui(remux_args(mkvmerge, src, part, tracks, keep_ids, default_ids), progress, cancel)
        except OSError as error:
            result["error"] = str(error)
            return result
        result["warnings"] = warnings
        if cancelled:
            result["cancelled"] = True
            return result
        if code not in (0, 1) or not os.path.isfile(part):
            result["error"] = " ".join(errors) or T("mkvmerge skončil s chybou %d") % code
            return result
        try:
            final = _publish(part, out)
        except (OSError, MkvError) as error:
            result["error"] = str(error)
            return result
        result.update(ok=True, paths=[final])
        return result
    finally:
        _remove_workdir(work)


def extract(mkvextract: str, src: str, tracks: list[dict], ids, progress: Callable[[int], None] | None = None,
            cancel: threading.Event | None = None) -> dict:
    """Uloží vybrané titulky vedľa filmu. Pri zrušení či chybe sa zmažú súbory, ktoré tento beh vytvoril."""
    result: dict = {"ok": False, "paths": [], "warnings": [], "error": "", "cancelled": False}
    targets = subtitle_targets(src, tracks, ids)
    if not targets:
        result["error"] = T("Zaškrtnite aspoň jedny titulky.")
        return result
    try:
        work = _make_workdir(os.path.dirname(targets[0][1]))
    except OSError as error:
        result["error"] = str(error)
        return result
    tmp_targets = [(tid, os.path.join(work, os.path.basename(p))) for tid, p in targets]
    published: list[str] = []
    try:
        try:
            code, warnings, errors, cancelled = run_gui(extract_args(mkvextract, src, tmp_targets), progress, cancel)
        except OSError as error:
            result["error"] = str(error)
            return result
        result["warnings"] = warnings
        if cancelled:
            result["cancelled"] = True
            return result
        if code not in (0, 1) or not all(os.path.isfile(p) for _, p in tmp_targets):
            result["error"] = " ".join(errors) or T("mkvextract skončil s chybou %d") % code
            return result
        try:
            for (_, tmp), (_, path) in zip(tmp_targets, targets):
                final = _publish_numbered(tmp, path)
                published.append(final)
                if path.endswith(".idx") and os.path.isfile(tmp[:-3] + "sub"):   # VobSub: .idx + .sub
                    stem = final[:-3]
                    companion = stem + "sub"
                    try:
                        _link_new(tmp[:-3] + "sub", companion)
                    except FileExistsError:
                        raise MkvError(T("Nepodarilo sa nájsť voľné meno súboru."))
                    published.append(companion)
        except (OSError, MkvError) as error:
            _remove(*published)
            result["error"] = str(error)
            return result
        result.update(ok=True, paths=published)
        return result
    finally:
        _remove_workdir(work)
