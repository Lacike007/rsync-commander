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

import ctypes
import errno
import json
import os
import select
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unicodedata
from typing import Callable

T: Callable[[str], str] = lambda text: text  # noqa: E731


def human_size(size: int) -> str:
    """Veľkosť ako „1,5 GB“ (SI); volajúci si nastaví vlastné formátovanie (rsc_mkv.human_size = …)."""
    value, unit = float(size), "B"
    for unit in ("B", "kB", "MB", "GB", "TB"):
        if value < 1000 or unit == "TB":
            break
        value /= 1000
    return f"{int(value)} B" if unit == "B" else f"{value:.1f} {unit}"

EXTENSIONS = (".mkv", ".mka", ".mks", ".webm")
IDENTIFY_TIMEOUT = 60.0
IDENTIFY_MAX_OUTPUT = 16 << 20
KILL_AFTER = 3.0
MAX_TRACKS = 500
MAX_LINE = 1 << 20
STALE_AFTER = 86400.0
WORK_MARKER = ".rsc-mkv-work"
WORK_KEEP = ".keep"
# čo v pracovnom priečinku vytvárajú naše nástroje (výstup, súbory titulkov); čokoľvek iné čistenie nechá na pokoji
WORK_EXTENSIONS = {".mkv", ".mka", ".mks", ".webm", ".srt", ".ass", ".ssa", ".vtt", ".sup", ".idx", ".sub", ".textst"}
CONTAINERS = ("Matroska", "WebM")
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


class OutputLimit(MkvError):
    """Nástroj prekročil povolenú veľkosť výstupu (`reason` = "size") alebo čas (`reason` = "time"); nástroj je už zabitý."""

    def __init__(self, reason: str) -> None:
        super().__init__(reason)
        self.reason = reason


class Cancel(threading.Event):
    """Zrušenie práce: `set()` = pokojné (nástroj dostane SIGTERM, po KILL_AFTER SIGKILL); `kill()` = hneď SIGKILL celej skupiny
    (druhé Ctrl+C alebo SIGTERM počas upratovania). Pracovný priečinok sa zmaže v oboch prípadoch."""

    def __init__(self) -> None:
        super().__init__()
        self.hard = threading.Event()

    def kill(self) -> None:
        self.hard.set()
        self.set()


class _Either:
    """Zrušenie používateľom alebo vlastná poistka (málo miesta na disku); `hard` preberá od používateľa."""

    def __init__(self, user: threading.Event | None, own: threading.Event) -> None:
        self.user, self.own = user, own
        self.hard = getattr(user, "hard", None)

    def is_set(self) -> bool:
        return self.own.is_set() or self.user_is_set()

    def user_is_set(self) -> bool:
        return self.user is not None and self.user.is_set()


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
    if container.get("type") not in CONTAINERS:
        raise MkvError(T("Súbor nie je Matroska ani WebM."))
    tracks: list[dict] = []
    seen: set[int] = set()
    raw = data.get("tracks")
    if isinstance(raw, list) and len(raw) > MAX_TRACKS:
        raise MkvError(T("Súbor má priveľa stôp."))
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
    """Spustí `mkvmerge -J` (vo vlákne na pozadí – súbor môže byť na pomalom disku) a rozbere výstup. Pri zrušení, po
    vypršaní času aj pri príliš dlhom výstupe sa celá skupina procesov hneď zabije."""
    sweep_stale(os.path.dirname(os.path.abspath(path)))
    try:
        process = subprocess.Popen([mkvmerge, "-J", os.path.abspath(path)], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                   stderr=subprocess.DEVNULL, **_flags())
    except OSError as error:
        raise MkvError(str(error))
    done = threading.Event()
    started = time.monotonic()

    def watch() -> None:
        while not done.wait(0.1):
            if (cancel is not None and cancel.is_set()) or time.monotonic() - started > IDENTIFY_TIMEOUT:
                _kill_group(process)
                return
    watcher = threading.Thread(target=watch, daemon=True)
    watcher.start()
    chunks: list[bytes] = []
    size = 0
    try:
        while True:
            chunk = process.stdout.read(65536)
            if not chunk:
                break
            chunks.append(chunk)
            size += len(chunk)
            if size > IDENTIFY_MAX_OUTPUT:
                _kill_group(process)   # nečakať na časovač
                break
        _kill_group(process)   # najprv skupina (kým zombie drží pid), až potom zber
        process.wait()
    finally:
        done.set()
        _kill_group(process)
        process.stdout.close()
    if cancel is not None and cancel.is_set():
        raise MkvError(T("mkvmerge nevie prečítať tento súbor."))
    if size > IDENTIFY_MAX_OUTPUT:
        raise MkvError(T("mkvmerge nevie prečítať tento súbor."))
    return parse_tracks(b"".join(chunks).decode("utf-8", "replace"))


def _flags() -> dict:
    """Windows: bez okna konzoly. POSIX: vlastná skupina procesov, aby sa pri zrušení dal zabiť celý strom."""
    if sys.platform == "win32":
        return {"creationflags": 0x08000000}   # CREATE_NO_WINDOW
    return {"start_new_session": True}


def _wait_exit(process: subprocess.Popen, timeout: float) -> bool:
    """Čaká do `timeout`, kým vedúci proces skončí, BEZ zberu (POSIX waitid WNOWAIT): zombie drží pid, takže následné
    `killpg` nezasiahne cudziu skupinu. True = skončil. Bez waitid (macOS s Pythonom pred 3.13) sa čaká cez kqueue."""
    if sys.platform != "win32" and not hasattr(os, "waitid") and hasattr(select, "kqueue"):
        return _wait_exit_kqueue(process, timeout)
    if sys.platform == "win32" or not hasattr(os, "waitid"):
        try:
            process.wait(timeout)
            return True
        except subprocess.TimeoutExpired:
            return False
    end = time.monotonic() + timeout
    while True:
        try:
            if os.waitid(os.P_PID, process.pid, os.WEXITED | os.WNOWAIT | os.WNOHANG) is not None:
                return True
        except ChildProcessError:
            return True
        if time.monotonic() >= end:
            return False
        time.sleep(0.02)


def _wait_exit_kqueue(process: subprocess.Popen, timeout: float) -> bool:
    """NOTE_EXIT len oznámi koniec, proces nezoberie. Už skončený (zombie) sa nedá zaregistrovať (ESRCH) = skončil."""
    if process.returncode is not None:
        return True
    queue = select.kqueue()
    try:
        watch = select.kevent(process.pid, filter=select.KQ_FILTER_PROC, flags=select.KQ_EV_ADD | select.KQ_EV_ONESHOT, fflags=select.KQ_NOTE_EXIT)
        try:
            events = queue.control([watch], 1, max(0.0, timeout))
        except ProcessLookupError:
            return True
        for event in events:
            if event.flags & select.KQ_EV_ERROR:
                return event.data == errno.ESRCH
            return True
        return False
    finally:
        queue.close()


def _kill_group(process: subprocess.Popen, sig: int | None = None) -> None:
    """Zabije proces (POSIX: celú jeho skupinu, ktorú `_flags` založil). Tichý, ak už skončil."""
    try:
        if process.returncode is not None:
            return   # už zobraný: pid mohol dostať iný proces
        if sys.platform == "win32":
            (process.terminate if sig == signal.SIGTERM else process.kill)()
        else:
            os.killpg(process.pid, sig if sig is not None else signal.SIGKILL)
    except (OSError, ProcessLookupError):
        pass


def _sweep_one_fd(pfd: int, name: str, max_age: float, now: float) -> bool:
    """Jeden kandidát cez deskriptory (POSIX): otvorenie s O_NOFOLLOW voči otvorenému rodičovi, takže výmena priečinka za
    odkaz po kontrole nič nezmení. True = zmazaný."""
    dfd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | getattr(os, "O_CLOEXEC", 0), dir_fd=pfd)
    try:
        info = os.fstat(dfd)
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or now - info.st_mtime < max_age:
            return False
        entries = []
        newest = info.st_mtime
        with os.scandir(dfd) as scan:
            for entry in scan:
                if not entry.is_file(follow_symlinks=False):
                    return False
                entries.append(entry.name)
                newest = max(newest, entry.stat(follow_symlinks=False).st_mtime)
        if now - newest < max_age:
            return False   # bežiaca úloha tam ešte zapisuje (výstup mkvmerge sa mení stále)
        if not entries or WORK_MARKER not in entries or WORK_KEEP in entries:
            return False
        if any(n != WORK_MARKER and os.path.splitext(n)[1].lower() not in WORK_EXTENSIONS for n in entries):
            return False
        mfd = os.open(WORK_MARKER, os.O_RDONLY | os.O_NOFOLLOW | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_CLOEXEC", 0), dir_fd=dfd)
        try:
            if not stat.S_ISREG(os.fstat(mfd).st_mode) or not os.read(mfd, 64).startswith(b"rsc-mkv "):
                return False
        finally:
            os.close(mfd)
        for n in entries:
            if n != WORK_MARKER:
                os.unlink(n, dir_fd=dfd)
        os.unlink(WORK_MARKER, dir_fd=dfd)
    finally:
        os.close(dfd)
    os.rmdir(name, dir_fd=pfd)
    return True


def sweep_stale(folder: str, max_age: float = STALE_AFTER, now: float | None = None) -> list[str]:
    """Zmaže v `folder` zabudnuté pracovné priečinky `.rsc-mkv-*` (po páde appky). Len skutočný priečinok (nie odkaz), ktorý
    má našu značku, nemá `.keep`, je starší ako `max_age` a obsahuje len súbory, aké vytvárajú naše nástroje (obyčajné
    súbory so známou príponou; vnorený priečinok, odkaz či iný súbor = nechať). Maže sa súbor po súbore bez nasledovania
    odkazov, nikdy rekurzívne. POSIX: všetko cez deskriptory (openat/unlinkat), takže výmena priečinka za odkaz medzi
    kontrolou a zmazaním nič nezasiahne. Vráti zmazané cesty."""
    removed: list[str] = []
    now = time.time() if now is None else now
    try:
        names = os.listdir(folder)
    except OSError:
        return removed
    names = [n for n in names if n.startswith(".rsc-mkv-")]
    if not names:
        return removed
    use_fd = os.unlink in os.supports_dir_fd and os.rmdir in os.supports_dir_fd and os.open in os.supports_dir_fd and hasattr(os, "O_DIRECTORY")
    pfd = -1
    if use_fd:
        try:
            pfd = os.open(folder, os.O_RDONLY | os.O_DIRECTORY | getattr(os, "O_CLOEXEC", 0))
        except OSError:
            return removed
    try:
        for name in names:
            path = os.path.join(folder, name)
            try:
                if use_fd:
                    if _sweep_one_fd(pfd, name, max_age, now):
                        removed.append(path)
                elif _sweep_one_path(path, max_age, now):
                    removed.append(path)
            except OSError:
                continue
    finally:
        if pfd >= 0:
            os.close(pfd)
    return removed


def _sweep_one_path(path: str, max_age: float, now: float) -> bool:
    """Náhrada bez deskriptorov (Windows): ako `_sweep_one_fd`, ale podľa ciest."""
    info = os.lstat(path)
    if not stat.S_ISDIR(info.st_mode) or (hasattr(os, "getuid") and info.st_uid != os.getuid()) or now - info.st_mtime < max_age:
        return False
    entries = []
    newest = info.st_mtime
    with os.scandir(path) as scan:
        for entry in scan:
            if not entry.is_file(follow_symlinks=False):
                return False
            entries.append(entry.name)
            newest = max(newest, entry.stat(follow_symlinks=False).st_mtime)
    if now - newest < max_age:
        return False
    if not entries or WORK_MARKER not in entries or WORK_KEEP in entries:
        return False
    if any(n != WORK_MARKER and os.path.splitext(n)[1].lower() not in WORK_EXTENSIONS for n in entries):
        return False
    with open(os.path.join(path, WORK_MARKER), "rb") as marker:
        if not marker.read(64).startswith(b"rsc-mkv "):
            return False
    for n in entries:
        if n != WORK_MARKER:
            os.unlink(os.path.join(path, n))
    os.unlink(os.path.join(path, WORK_MARKER))
    os.rmdir(path)
    return True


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
            if (path.lower() not in used and not exists(path)
                    and not (companion and (companion.lower() in used or exists(companion)))):
                break
            n += 1
        used.add(path.lower())
        if companion:
            used.add(companion.lower())   # aj .sub patrí tejto stope (iné titulky .sub s rovnakým menom ho neprepíšu)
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
            cancel: threading.Event | None = None,
            limits: tuple[str, int, float] | None = None) -> tuple[int, list[str], list[str], bool]:
    """Spustí mkvmerge/mkvextract s `--gui-mode`; vráti (kód, varovania, chyby, zrušené). Čítanie výstupu beží vo vlastnom
    vlákne, takže sa dá zrušiť aj vtedy, keď program mlčí. Zrušenie: terminate celej skupiny, po KILL_AFTER s kill.
    Riadok dlhší ako MAX_LINE sa zahodí (nikdy sa nečíta celý do pamäte).
    `limits` = (súbor, najviac bajtov, najviac sekúnd): keď súbor počas zápisu narastie nad strop alebo beh trvá dlhšie, celá skupina
    sa zabije a vyhodí sa OutputLimit (pre nástroj, ktorý píše do súkromného priečinka a nesmie zaplniť disk)."""
    warnings: list[str] = []
    errors: list[str] = []
    process = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               text=True, encoding="utf-8", errors="replace", **_flags())

    def read() -> None:
        while True:
            line = process.stdout.readline(MAX_LINE)
            if not line:
                return
            if len(line) >= MAX_LINE and not line.endswith("\n"):
                while True:   # zvyšok obrovského riadku sa zahodí
                    rest = process.stdout.readline(MAX_LINE)
                    if not rest or rest.endswith("\n"):
                        break
                continue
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
    limit_hit = ""
    started = time.monotonic()
    while True:
        if _wait_exit(process, 0.1):
            break
        if limits is not None:
            try:
                too_big = os.path.getsize(limits[0]) > limits[1]
            except OSError:
                too_big = False
            if too_big or time.monotonic() - started > limits[2]:
                limit_hit = "size" if too_big else "time"
                _kill_group(process)
                break
        if cancel is not None and cancel.is_set():
            if _wait_exit(process, 0):
                break   # nástroj skončil sám v tom istom okamihu: nič sa nezabíja, výsledok sa posúdi podľa kódu (a prípadného zrušenia používateľom)
            cancelled = True
            _kill_group(process, signal.SIGTERM)
            hard = getattr(cancel, "hard", None)
            end = time.monotonic() + KILL_AFTER
            exited = False
            while not (hard is not None and hard.is_set()) and time.monotonic() < end:
                if _wait_exit(process, 0.05):
                    exited = True
                    break
            if not exited and not _wait_exit(process, 0):
                _kill_group(process)
            break
    _kill_group(process)   # zvyšky skupiny (podprocesy) – PRED zberom vedúceho
    process.wait()
    reader.join(5)
    process.stdout.close()
    if limit_hit:
        raise OutputLimit(limit_hit)
    # Zrušené tesne po skončení: výsledok sa zahodí (rovnako ako v Swifte), ale len keď to chcel používateľ. Poistka pri plnom disku
    # (`own`) zahadzuje len vtedy, keď nástroj naozaj dostal signál (vetva vyššie); sám dokončený výstup ostáva.
    late = getattr(cancel, "user_is_set", None) or (cancel.is_set if cancel is not None else None)
    if late is not None and late():
        cancelled = True
    return process.returncode, warnings, errors, cancelled


def _match_mode(source: str, result: str) -> None:
    """Výsledok dostane práva originálu (len čítanie a zápis), aby z privátneho filmu nevznikla otvorenejšia kópia (mkvmerge
    píše podľa umask). Len POSIX; zlyhanie (FAT, exFAT, sieťový disk) úlohu nezruší."""
    if os.name != "posix":
        return
    try:
        os.chmod(result, stat.S_IMODE(os.stat(source).st_mode) & 0o666)
    except OSError:
        pass


# Údaj shutil.disk_usage na macOS (APFS) nepočíta „vyčistiteľné“ miesto, ktoré systém uvoľní na požiadanie: pri zdanlivo plnom
# disku by sa úprava zbytočne odmietla alebo zabila. Tam sa údaj nepovažuje za dôkaz (žiadna kontrola ani poistka) a rozhodne
# až chyba samotného nástroja. Testy si príznak prepínajú.
DISK_FIGURE_RELIABLE = sys.platform != "darwin"


def looks_disk_full(text: str) -> bool:
    """Text chyby nástroja (alebo strerror) hovorí o plnom disku: „No space left on device“."""
    low = str(text).lower()
    return "no space left" in low or os.strerror(errno.ENOSPC).lower() in low


def free_space(folder: str) -> int | None:
    """Voľné miesto v bajtoch, alebo None, keď nie je spoľahlivo známe: chyba alebo pripojenie, ktoré hlási celkovú veľkosť 0
    (niektoré sieťové a virtuálne disky); na macOS vždy None (pozri DISK_FIGURE_RELIABLE). Celkom > 0 a voľné 0 je naozaj plný disk (0)."""
    if not DISK_FIGURE_RELIABLE:
        return None
    try:
        usage = shutil.disk_usage(folder)
    except OSError:
        return None
    return usage.free if usage.total > 0 else None


def _space_margin(source_size: int) -> int:
    """Pod touto rezervou voľného miesta sa úprava zastaví skôr, než disk celkom zaplní."""
    return max(16 << 20, min(256 << 20, source_size // 50))


def output_bound(source_size: int, tracks: list[dict], keep_ids) -> int | None:
    """Horná hranica veľkosti výstupu, ak sa dá spoľahlivo určiť: keď sa neodstráni žiadna stopa, výstup nie je väčší ako
    originál plus réžia kontajnera (2 % + 32 MB). Keď sa niečo odstráni, veľkosť stôp nepoznáme (mkvmerge -J ju nedáva), takže
    None – vtedy stráži priebeh (poistka pri nízkom mieste) a jasná chyba pri plnom disku, nie odhad, ktorý by zbytočne odmietol úpravu."""
    if {t["id"] for t in tracks} <= set(keep_ids) and source_size > 0:
        return source_size + source_size // 50 + (32 << 20)
    return None


def _remove(*paths: str) -> None:
    for path in paths:
        try:
            os.remove(path)
        except OSError:
            pass


def _make_workdir(folder: str) -> str:
    """Súkromný (0700) pracovný priečinok v cieľovom priečinku (ten istý zväzok). Nástroje píšu len do neho – nikdy
    priamo na odhadnuteľné meno v priečinku, kde môže ležať cudzí (aj symbolický) odkaz."""
    path = tempfile.mkdtemp(prefix=".rsc-mkv-", dir=folder)
    try:   # značka „pracovný priečinok appky“: čistenie zmaže len priečinky s ňou (uid na FAT/exFAT/SMB nepovie nič)
        fd = os.open(os.path.join(path, WORK_MARKER), os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        with os.fdopen(fd, "w") as marker:
            marker.write("rsc-mkv " + os.urandom(8).hex() + "\n")
    except OSError:
        pass
    return path


def _remove_workdir(path: str) -> None:
    """Zmaže pracovný priečinok aj vtedy, keď počas mazania príde ďalší signál: mazanie sa dokončí, až potom sa prerušenie zopakuje."""
    interrupted = None
    for _ in range(50):
        try:
            shutil.rmtree(path, ignore_errors=True)
            break
        except KeyboardInterrupt as stop:
            interrupted = stop
    if interrupted is not None:
        raise interrupted


_RENAME_NOREPLACE = 1


def _renameat2_noreplace(src: str, target: str) -> bool | None:
    """Linux: renameat2(RENAME_NOREPLACE) – atomicky a bez prepísania. True = hotovo; False = nepodporuje to súborový
    systém či jadro alebo funkcia chýba (skúsi sa ďalší postup); FileExistsError, ak meno už je."""
    if not sys.platform.startswith("linux"):
        return False
    try:
        libc = ctypes.CDLL(None, use_errno=True)
        func = libc.renameat2
    except (OSError, AttributeError):
        return False
    func.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint]
    func.restype = ctypes.c_int
    at_fdcwd = -100
    if func(at_fdcwd, os.fsencode(src), at_fdcwd, os.fsencode(target), _RENAME_NOREPLACE) == 0:
        return True
    err = ctypes.get_errno()
    if err == errno.EEXIST:
        raise FileExistsError(target)
    if err in (errno.ENOSYS, errno.EINVAL, errno.ENOTSUP, errno.EPERM, errno.EOPNOTSUPP):
        return False
    raise OSError(err, os.strerror(err), target)


def _reserve_and_replace(src: str, target: str) -> None:
    """Posledná možnosť na POSIX: meno sa najprv zabere prázdnym súborom (O_CREAT|O_EXCL – nenásleduje odkaz, zlyhá, ak
    meno už je) a až potom sa naň premenuje hotový súbor. Zlyhanie ho uvoľní."""
    fd = os.open(target, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)   # FileExistsError, ak meno už je
    os.close(fd)
    try:
        os.replace(src, target)
    except OSError:
        try:
            os.remove(target)
        except OSError:
            pass
        raise


def _link_new(src: str, target: str) -> None:
    """Súbor `src` → `target` bez prepísania a bez nasledovania odkazu. Tvrdý odkaz zlyhá (FileExistsError), ak meno už
    je (aj ako symbolický odkaz). Súborový systém bez tvrdých odkazov (SMB, FAT…): na Linuxe renameat2(RENAME_NOREPLACE),
    inak zabratie mena prázdnym súborom a premenovanie naň; nikdy obyčajná kontrola a premenovanie. Windows: os.rename
    nič neprepíše."""
    try:
        os.link(src, target)
    except FileExistsError:
        raise
    except OSError:
        if os.name != "posix":
            os.rename(src, target)   # Windows: zlyhá, ak cieľ existuje
            return
        if _renameat2_noreplace(src, target):
            return
        _reserve_and_replace(src, target)
        return
    try:
        os.remove(src)   # tvrdý odkaz už existuje: zlyhanie odstránenia zdroja nie je zlyhaním uverejnenia
    except OSError:
        pass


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


def _keep_workdir(work: str, src: str) -> str:
    """Pracovný priečinok s hotovým súborom sa už nikdy nezmaže automaticky: značka preč, `.keep` dnu a, ak sa dá
    (Linux, renameat2 bez prepísania), viditeľné meno „<film> – nedokončené uloženie (rsc)“. Vráti výslednú cestu."""
    _remove(os.path.join(work, WORK_MARKER))
    try:
        open(os.path.join(work, WORK_KEEP), "a").close()
    except OSError:
        pass
    stem = os.path.splitext(os.path.abspath(src))[0]
    for n in range(1, 100):
        target = f"{stem} – nedokončené uloženie (rsc)" + ("" if n == 1 else f" {n}")
        try:
            if not _renameat2_noreplace(work, target):
                break
        except FileExistsError:
            continue
        except OSError:
            break
        return target
    return work


def _rescue_finished(part: str, src: str, reason: str) -> tuple[str, bool]:
    """Hotový súbor sa nepodarilo uložiť z iného dôvodu než „meno je obsadené“: nikdy sa nezmaže. Pokúsi sa ho dať na
    viditeľné meno „<názov> (upravené – nedokončené uloženie).<prípona>“ vedľa filmu; inak ostane pracovný priečinok.
    Vráti (správa, ponechať pracovný priečinok)."""
    stem, ext = os.path.splitext(os.path.abspath(src))
    for n in range(1, 100):
        target = f"{stem} (upravené – nedokončené uloženie{'' if n == 1 else ' ' + str(n)}){ext.lower()}"
        try:
            _link_new(part, target)
        except FileExistsError:
            continue
        except OSError:
            break
        return T("Hotový súbor sa nepodarilo uložiť: %s. Ostal ako „%s“.") % (reason, target), False
    return T("Hotový súbor sa nepodarilo uložiť: %s. Ostal v priečinku „%s“.") % (reason, _keep_workdir(os.path.dirname(part), src)), True


def remux(mkvmerge: str, src: str, tracks: list[dict], keep_ids, default_ids,
          progress: Callable[[int], None] | None = None, cancel: threading.Event | None = None) -> dict:
    """Uloží nový súbor bez odškrtnutých stôp. Vráti {"ok", "paths", "warnings", "error", "cancelled"}."""
    result: dict = {"ok": False, "paths": [], "warnings": [], "error": "", "cancelled": False}
    if not set(keep_ids) & {t["id"] for t in tracks}:
        result["error"] = T("Ponechajte aspoň jednu stopu.")
        return result
    out = free_output(src)
    try:
        source_size = os.path.getsize(src)
    except OSError:
        source_size = 0
    bound, free = output_bound(source_size, tracks, keep_ids), free_space(os.path.dirname(out))
    if bound is not None and free is not None and free < bound:
        result["error"] = T("Na disku nie je dosť voľného miesta na uloženie upraveného súboru (treba aspoň %s, voľné je %s).") % (human_size(bound), human_size(free))
        return result
    try:
        work = _make_workdir(os.path.dirname(out))
    except OSError as error:
        result["error"] = str(error)
        return result
    part = os.path.join(work, "out" + os.path.splitext(out)[1])
    keep_work = False
    full = threading.Event()   # poistka: voľné miesto kleslo pod rezervu → úprava sa zastaví a čiastočný súbor sa zmaže
    margin = _space_margin(source_size)

    def watched(percent: int) -> None:
        if progress:
            progress(percent)
        left = free_space(work)
        if left is not None and left < margin:
            full.set()

    errors_seen: list[str] = []

    def disk_is_full() -> bool:
        left = free_space(work)
        return full.is_set() or (left is not None and left < margin) or looks_disk_full(" ".join(errors_seen))
    try:
        try:
            code, warnings, errors, cancelled = run_gui(remux_args(mkvmerge, src, part, tracks, keep_ids, default_ids), watched, _Either(cancel, full))
        except OSError as error:
            result["error"] = str(error)
            return result
        result["warnings"] = warnings
        errors_seen.extend(errors)
        if cancelled and full.is_set() and not (cancel is not None and cancel.is_set()):
            # nástroj zastavila naša poistka (nie používateľ): čiastočný výstup sa nikdy nezverejní
            result["error"] = T("Na disku došlo voľné miesto, úprava sa zastavila a čiastočný súbor sa zmazal.")
            return result
        if cancelled:
            result["cancelled"] = True
            return result
        if code not in (0, 1) or not os.path.isfile(part):
            result["error"] = T("Na disku došlo voľné miesto, úprava sa zastavila a čiastočný súbor sa zmazal.") if disk_is_full() \
                else " ".join(errors) or T("mkvmerge skončil s chybou %d") % code
            return result
        _match_mode(src, part)
        try:
            final = _publish(part, out)
        except MkvError as error:
            result["error"] = str(error)
            return result
        except OSError as error:
            result["error"], keep_work = _rescue_finished(part, src, str(error))
            return result
        result.update(ok=True, paths=[final])
        return result
    finally:
        if not keep_work:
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
    keep_work = False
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
        for _, tmp in tmp_targets:
            _match_mode(src, tmp)
            if tmp.endswith(".idx"):
                _match_mode(src, tmp[:-3] + "sub")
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
        except MkvError as error:   # meno obsadené: čo vzniklo v tomto behu sa zmaže
            _remove(*published)
            result["error"] = str(error)
            return result
        except OSError as error:   # iná chyba: nič sa nemaže, hotové súbory ostanú a zvyšok v pracovnom priečinku
            keep_work = True
            result["paths"] = published
            result["error"] = T("Hotový súbor sa nepodarilo uložiť: %s. Ostal v priečinku „%s“.") % (error, _keep_workdir(work, src))
            return result
        result.update(ok=True, paths=published)
        return result
    finally:
        if not keep_work:
            _remove_workdir(work)


# ------------------------------------------------------------------------------------------ viac filmov naraz
# Výber sa robí podľa JAZYKA (rovnaký pre všetky filmy): čo ponechať zo zvuku a z titulkov, predvolený jazyk zvuku,
# či ponechať video a či uložiť titulky aj zvlášť. Čisté funkcie (bez vstupu/výstupu) sú `batch_languages` a `batch_plan`;
# `run_batch` ich použije na každý film a robí to isté, čo okno jedného filmu (remux, extract, bezpečné uloženie).

def batch_languages(films: list[list[dict]]) -> dict[str, list[tuple[str, int]]]:
    """Zjednotenie jazykov zo všetkých filmov: {"audio": [(jazyk, počet filmov)], "subtitles": [...]}. Počet = v koľkých
    filmoch je aspoň jedna stopa toho jazyka. Poradie: viac filmov skôr, potom podľa kódu."""
    out: dict[str, list[tuple[str, int]]] = {}
    for kind in ("audio", "subtitles"):
        counts: dict[str, int] = {}
        for tracks in films:
            for lang in {str(t.get("lang") or "und") for t in tracks if t.get("type") == kind}:
                counts[lang] = counts.get(lang, 0) + 1
        out[kind] = sorted(counts.items(), key=lambda item: (-item[1], item[0]))
    return out


def batch_plan(tracks: list[dict], audio_langs, subtitle_langs, default_audio: str | None = None,
               keep_video: bool = True) -> dict:
    """Čo z jedného filmu ponechať. Vráti {"keep": {id}, "defaults": {id}, "skip": text, "changes": bool}.
    `skip` (neprázdny) = film sa nespracuje: zvuk v ňom je, ale žiadna zvuková stopa by neostala (alebo by neostalo vôbec nič).
    Predvolený zvuk: stopa jazyka `default_audio` (ak je viac, tá, čo bola predvolená v súbore, inak prvá); ak taký jazyk
    film nemá, ostane pôvodná predvolená, ak sa ponecháva, inak prvá ponechaná. Predvolené titulky ostanú, len keď sa
    ponechávajú. `changes` = niečo by sa odstránilo alebo zmenilo predvolenie (inak nový súbor nemá zmysel)."""
    audio_langs, subtitle_langs = set(audio_langs), set(subtitle_langs)
    keep: set[int] = set()
    for t in tracks:
        lang = str(t.get("lang") or "und")
        if t["type"] == "video" and keep_video:
            keep.add(t["id"])
        elif t["type"] == "audio" and lang in audio_langs:
            keep.add(t["id"])
        elif t["type"] == "subtitles" and lang in subtitle_langs:
            keep.add(t["id"])
    has_audio = any(t["type"] == "audio" for t in tracks)
    kept_audio = [t for t in tracks if t["type"] == "audio" and t["id"] in keep]
    if has_audio and not kept_audio:
        return {"keep": keep, "defaults": set(), "skip": T("by neostala žiadna zvuková stopa"), "changes": False}
    if not keep:
        return {"keep": keep, "defaults": set(), "skip": T("nič by neostalo"), "changes": False}
    defaults: set[int] = set()
    if kept_audio:
        pool = [t for t in kept_audio if default_audio and str(t.get("lang") or "und") == default_audio]
        chosen = (next((t for t in pool if t.get("default")), None) or (pool[0] if pool else None)
                  or next((t for t in kept_audio if t.get("default")), None) or kept_audio[0])
        defaults.add(chosen["id"])
    first_sub = next((t for t in tracks if t["type"] == "subtitles" and t["id"] in keep and t.get("default")), None)
    if first_sub:
        defaults.add(first_sub["id"])
    dropped = any(t["id"] not in keep for t in tracks)
    flags_changed = any(bool(t.get("default")) != (t["id"] in defaults) for t in tracks
                        if t["type"] in ("audio", "subtitles") and t["id"] in keep)
    return {"keep": keep, "defaults": defaults, "skip": "", "changes": dropped or flags_changed}


def run_batch(mkvmerge: str, mkvextract: str, files: list[str], options: dict,
              progress: Callable[[int, str], None] | None = None, cancel: threading.Event | None = None) -> dict:
    """Spracuje filmy jeden po druhom. `options`: audio (jazyky), subtitles (jazyky), default_audio, keep_video, extract_subs.
    `progress(percent, text)`: celkový priebeh a „n/m: názov“. Zrušenie zastaví aktuálny film (jeho nedokončený súbor sa
    zmaže) aj zvyšné; hotové ostanú. Vráti {"ok", "cancelled", "paths", "warnings", "items": [{file, status, paths, reason}],
    "done", "skipped", "failed"}; status = done | skipped | failed | cancelled."""
    result: dict = {"ok": True, "cancelled": False, "paths": [], "warnings": [], "items": [], "done": 0, "skipped": 0, "failed": 0}
    total = len(files)
    for index, path in enumerate(files):
        name = os.path.basename(path)
        label = f"{index + 1}/{total}: {name}"
        item = {"file": path, "status": "done", "paths": [], "reason": ""}

        def report(percent: int, low: int = 0, high: int = 100) -> None:
            if progress:
                progress((index * 100 + low + (high - low) * percent // 100) // total, label)
        if cancel is not None and cancel.is_set():
            result["cancelled"] = True
            item["status"] = "cancelled"
            result["items"].append(item)
            continue
        report(0)
        try:
            tracks = load_tracks(mkvmerge, path, cancel)
        except MkvError as error:
            if cancel is not None and cancel.is_set():
                result["cancelled"] = True
                item["status"] = "cancelled"
            else:
                item.update(status="failed", reason=str(error))
            result["items"].append(item)
            continue
        plan = batch_plan(tracks, options.get("audio", ()), options.get("subtitles", ()), options.get("default_audio"),
                          bool(options.get("keep_video", True)))
        extract_ids = {t["id"] for t in tracks if t["type"] == "subtitles" and t["id"] in plan["keep"]} if options.get("extract_subs") else set()
        if plan["skip"] or (not plan["changes"] and not extract_ids):
            item.update(status="skipped", reason=plan["skip"] or T("nič sa neodstráni"))
            result["items"].append(item)
            continue
        mid = 90 if (plan["changes"] and extract_ids) else 100
        outcomes = []
        if plan["changes"]:
            outcomes.append(remux(mkvmerge, path, tracks, plan["keep"], plan["defaults"], lambda p: report(p, 0, mid), cancel))
        if extract_ids and not (outcomes and (outcomes[-1]["cancelled"] or not outcomes[-1]["ok"])):
            outcomes.append(extract(mkvextract, path, tracks, extract_ids, lambda p: report(p, mid if mid < 100 else 0, 100), cancel))
        for outcome in outcomes:
            item["paths"] += outcome["paths"]
            result["warnings"] += outcome["warnings"]
        bad = next((o for o in outcomes if o["cancelled"] or not o["ok"]), None)
        if bad is not None and bad["cancelled"]:
            result["cancelled"] = True
            item["status"] = "cancelled"
        elif bad is not None:
            item.update(status="failed", reason=bad["error"] or "?")
        result["paths"] += item["paths"]
        result["items"].append(item)
    for item in result["items"]:
        if item["status"] in ("done", "skipped", "failed"):
            result[item["status"]] += 1
    result["ok"] = result["failed"] == 0 and not result["cancelled"]
    if progress and not result["cancelled"]:
        progress(100, f"{total}/{total}")
    return result
