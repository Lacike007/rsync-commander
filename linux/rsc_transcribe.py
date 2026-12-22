"""Prepis reči na text cez LOKÁLNY whisper.cpp (`whisper-cli`), bez Qt, len štandardná knižnica (Linux, macOS, Windows).
Spoločné pre `rscc transcribe`, `rscc transcribe-serve` (appka na macOS) a okno Qt (rsync_commander.py).

Čo modul robí navyše oproti jednému volaniu whisper-cli:
- číta segmenty, ktoré whisper-cli vypisuje počas behu (`[00:00:03.600 --> 00:00:06.280]   text`), a každý hotový segment
  hneď uloží do pracovného stavu (JSON v súkromnom priečinku <dáta>/transcribe, atómovo cez dočasný súbor): pád alebo koniec
  appky stratí najviac segment, ktorý sa práve rozpoznával;
- Stop nechá stav; „pokračovať“ spustí whisper-cli znova od konca posledného hotového segmentu (`-ot` v ms) a pripíše ďalšie;
- výsledné .txt/.srt/.vtt (aj čiastočné „meno (čiastočný).txt“) vznikajú z jedného kódu zo všetkých segmentov;
- stav patrí k dvojici súbor + model + jazyk + režim (preklad do angličtiny); zmena zdroja (veľkosť, čas zmeny) ho neguje.

Zásady (bezpečnosť), nemeniť bez testov (linux/transcribe_selftest.py):
- názvy súborov aj výstup whisperu sú nedôveryhodné: riadiace a smerové znaky sa zahodia, text je len obyčajný text, riadok má
  strop dĺžky, segment strop znakov, celý prepis strop počtu segmentov a bajtov; nič neprechádza cez shell;
- whisper-cli a ffmpeg bežia ako vlastná skupina procesov (start_new_session), v súkromnom pracovnom priečinku (mkdtemp 0700),
  so stdin zo /dev/null; pri Stop, chybe aj SIGTERM sa zabije celá skupina a pracovný priečinok sa zmaže;
- súbor so stavmi je v skutočnom priečinku (nie odkaz) vlastnenom používateľom s právami 0700; výsledok sa nikdy neprepíše
  (voľné meno cez rsc_pdf.place_free); originál sa nemení.
"""
from __future__ import annotations

import collections
import contextlib
import hashlib
import json
import os
import queue
import re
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

import rsc_paths
import rsc_pdf
from rsc_info import FFPROBE_FORMATS

T: Callable[[str], str] = lambda text: text  # noqa: E731

ON_WINDOWS = sys.platform == "win32"
EN_TEXTS = {
    "Priečinok pre rozpracované prepisy nie je bezpečný: %s": "The folder for unfinished transcripts is not safe: %s",
    "Súbor sa nedá prečítať: %s": "The file cannot be read: %s",
    "Cesta musí byť absolútna a ukazovať na bežný súbor.": "The path must be absolute and point to a regular file.",
    "Prepis reči potrebuje whisper.cpp (whisper-cli) na tomto počítači. Nič sa neposiela na internet.":
        "Speech to text needs whisper.cpp (whisper-cli) on this computer. Nothing is sent to the internet.",
    "whisper.cpp je nainštalovaný, ale chýba model. Stiahnite ho v Nastavenia → AI → Prepis reči (alebo nastavte RSC_WHISPER_MODEL).":
        "whisper.cpp is installed but no model was found. Download one in Settings → AI → Speech to Text (or set RSC_WHISPER_MODEL).",
    "Model „%s“ sa nenašiel.": "The model “%s” was not found.",
    "Model nie je model whisper.cpp (ggml): %s": "This is not a whisper.cpp (ggml) model: %s",
    "Neznámy jazyk: %s": "Unknown language: %s",
    "Model %s vie len angličtinu – zvoľte viacjazyčný model (bez .en v názve).":
        "The model %s knows English only – choose a multilingual model (without .en in its name).",
    "Preklad do angličtiny vie len viacjazyčný model (bez .en v názve).":
        "Translation into English needs a multilingual model (without .en in its name).",
    "Neznámy formát výstupu: %s": "Unknown output format: %s",
    "Na prepis formátu „%s“ cez whisper.cpp treba ffmpeg, alebo použite súbor WAV.":
        "Transcribing the “%s” format with whisper.cpp needs ffmpeg, or use a WAV file.",
    "%s skončil s chybou %s": "%s ended with error %s",
    "V súbore „%s“ sa nenašla žiadna reč.": "No speech was found in “%s”.",
    "Zdrojový súbor sa zmenil, uložený prepis sa nedá dokončiť.": "The source file changed, the saved transcript cannot be continued.",
    "Uložený stav prepisu je poškodený.": "The saved transcript state is damaged.",
    "Pre tento súbor, model a jazyk nie je uložený rozpracovaný prepis.": "There is no saved unfinished transcript for this file, model and language.",
    "Tento súbor sa práve prepisuje inde.": "This file is being transcribed elsewhere right now.",
    "Prepis zrušený.": "Transcription cancelled.",
    "Prepis je príliš dlhý.": "The transcript is too long.",
    "Čiastočný prepis je prázdny.": "The partial transcript is empty.",
    "Súbor sa nepodarilo uložiť do „%s“.": "The file could not be saved to “%s”.",
}

AUDIO_EXT = {"mp3", "m4a", "wav", "ogg", "oga", "opus", "flac", "aac", "wma", "aiff", "aif", "mp4", "m4v", "mov", "mkv", "webm", "avi"}
FORMATS = ("txt", "srt", "vtt")
MODEL_ORDER = ("large-v3-turbo", "large-v3", "large", "medium", "small", "base", "tiny")
# Jazyky whisperu (kód → anglický názov; zoznam prekladu bez fil a zu, ktoré whisper nemá); "auto" = rozpoznať. Zhodu so zoznamom v appke na macOS kontroluje --transcribe-selftest.
LANGUAGES = {
    "sk": "Slovak", "cs": "Czech", "en": "English", "de": "German", "fr": "French", "es": "Spanish", "it": "Italian",
    "pt": "Portuguese", "pl": "Polish", "nl": "Dutch", "hu": "Hungarian", "ro": "Romanian", "bg": "Bulgarian",
    "uk": "Ukrainian", "ru": "Russian", "sl": "Slovenian", "hr": "Croatian", "sr": "Serbian", "sv": "Swedish",
    "da": "Danish", "no": "Norwegian", "fi": "Finnish", "el": "Greek", "tr": "Turkish", "ar": "Arabic", "he": "Hebrew",
    "hi": "Hindi", "ja": "Japanese", "ko": "Korean", "zh": "Chinese", "vi": "Vietnamese", "th": "Thai",
    "id": "Indonesian", "lt": "Lithuanian", "lv": "Latvian", "et": "Estonian", "ca": "Catalan", "is": "Icelandic",
    "bn": "Bengali", "fa": "Persian", "gu": "Gujarati", "kn": "Kannada", "ml": "Malayalam", "mr": "Marathi", "pa": "Punjabi", "sw": "Swahili", "ta": "Tamil", "te": "Telugu", "ur": "Urdu",
}
PARTIAL_WORD = "čiastočný"

MAX_LINE = 64 * 1024            # dlhší riadok z whisper-cli sa skráti (zvyšok sa zahodí)
MAX_SEGMENT_CHARS = 2000        # text jedného segmentu
MAX_SEGMENTS = 200_000
MAX_TOTAL_CHARS = 16 << 20      # celý prepis
MAX_MS = 400 * 3600 * 1000      # najneskorší čas segmentu (400 hodín)
MAX_STATE_BYTES = 64 << 20
STDERR_TAIL = 4096
KILL_GRACE = 2.0
MAX_STEM_BYTES = 150            # meno výstupu „<základ> (čiastočný) 99.srt“ sa vždy zmestí do 255 bajtov (aj so zlými súbormi)
QUEUE_BYTES = 2 << 20           # najviac toľko bajtov čaká vo fronte riadkov z whisper-cli
NOISE_LINES = 5000              # riadky, ktoré nie sú segmentom: po týchto limitoch sa prepis zastaví
NOISE_BYTES = 1 << 20
SAVE_EVERY = 1.0                # stav sa pri segmentoch zapisuje najviac raz za sekundu (pri Stop, chybe aj konci hneď)
DURATION_MARGIN = 60_000        # segment s koncom ďaleko za dĺžkou média je výmysel whisperu
UNKNOWN_JUMP = 6 * 3600 * 1000  # bez známej dĺžky: najväčší skok koncov medzi segmentmi
TEMP_PREFIX = "rsc-whisper-"
TEMP_STALE = 600.0

SEGMENT_RE = re.compile(r"^\[(\d{1,3}):(\d{2}):(\d{2})\.(\d{3}) --> (\d{1,3}):(\d{2}):(\d{2})\.(\d{3})\]\s*(.*)$", re.S)


class TranscribeError(RuntimeError):
    pass


class Cancelled(TranscribeError):
    pass


class SourceChanged(TranscribeError):
    pass


# ---------------------------------------------------------------- nedôveryhodný text

_BIDI = set("\u202a\u202b\u202c\u202d\u202e\u2066\u2067\u2068\u2069\ufeff\ufffe\uffff\u200e\u200f\u061c")


def clean_text(text: object, limit: int = MAX_SEGMENT_CHARS) -> str:
    """Obyčajný text jedného segmentu alebo mena: riadiace, smerové a formátovacie znaky preč (tabulátor a nový riadok → medzera),
    medzery zlúčené, najviac `limit` znakov."""
    out: list[str] = []
    for ch in str(text)[: limit * 4]:
        if ch in "\t\n\r\x0b\x0c\x85\u2028\u2029":
            out.append(" ")
        elif ch in _BIDI or unicodedata.category(ch) in ("Cc", "Cf", "Cs", "Co", "Cn"):
            continue
        else:
            out.append(ch)
    return " ".join("".join(out).split())[:limit]


def parse_segment_line(raw: bytes | str) -> tuple[int, int, str] | None:
    """Riadok whisper-cli `[HH:MM:SS.mmm --> HH:MM:SS.mmm]   text` → (začiatok ms, koniec ms, vyčistený text); inak None."""
    line = raw.decode("utf-8", "replace") if isinstance(raw, bytes) else raw
    match = SEGMENT_RE.match(line.strip("\r\n"))
    if not match:
        return None
    a = [int(x) for x in match.groups()[:8]]
    start = ((a[0] * 60 + a[1]) * 60 + a[2]) * 1000 + a[3]
    end = ((a[4] * 60 + a[5]) * 60 + a[6]) * 1000 + a[7]
    if a[1] > 59 or a[2] > 59 or a[5] > 59 or a[6] > 59 or end < start or end > MAX_MS:
        return None
    text = clean_text(match.group(9))
    return (start, end, text) if text else None


# ---------------------------------------------------------------- výstupy (txt, srt, vtt)

def stamp(ms: int, comma: bool) -> str:
    ms = max(0, int(ms))
    return f"{ms // 3600000:02d}:{ms // 60000 % 60:02d}:{ms // 1000 % 60:02d}{',' if comma else '.'}{ms % 1000:03d}"


def render(segments: list, fmt: str) -> str:
    """Celý výstup z hotových segmentov [(začiatok ms, koniec ms, text)]; jediný zdroj pre čiastočný aj konečný súbor."""
    if fmt == "txt":
        return "".join(f"{clean_text(t)}\n" for _s, _e, t in segments)
    if fmt == "srt":
        return "".join(f"{i}\n{stamp(s, True)} --> {stamp(e, True)}\n{clean_text(t).replace('-->', '→')}\n\n"
                       for i, (s, e, t) in enumerate(segments, 1))
    if fmt == "vtt":
        def esc(t: str) -> str:
            return clean_text(t).replace("-->", "→").replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
        return "WEBVTT\n\n" + "".join(f"{stamp(s, False)} --> {stamp(e, False)}\n{esc(t)}\n\n" for s, e, t in segments)
    raise TranscribeError(T("Neznámy formát výstupu: %s") % clean_text(fmt, 20))


def normalize_formats(formats) -> tuple[str, ...]:
    out: list[str] = []
    for fmt in (formats or ("txt",)):
        if not isinstance(fmt, str) or fmt not in FORMATS:
            raise TranscribeError(T("Neznámy formát výstupu: %s") % clean_text(fmt, 20))
        if fmt not in out:
            out.append(fmt)
    return tuple(out)


def output_base(path: str, partial: bool = False) -> tuple[str, str]:
    """(priečinok, základ mena): „reč.mp3“ → „reč“; čiastočný „reč (čiastočný)“."""
    folder, name = os.path.split(os.path.abspath(path))
    stem = fit_stem(os.path.splitext(name)[0]) or "prepis"
    return folder, stem + (f" ({PARTIAL_WORD})" if partial else "")


def fit_stem(stem: str, limit: int = MAX_STEM_BYTES) -> str:
    """Skráti základ mena na `limit` BAJTOV UTF-8 (nikdy v strede znaku), aby aj „<základ> (čiastočný) 2.srt“ vošlo do 255 bajtov."""
    raw = stem.encode("utf-8", "surrogateescape")
    if len(raw) <= limit:
        return stem
    return raw[:limit].decode("utf-8", "ignore").rstrip(" .")


def write_output(folder: str, base: str, ext: str, text: str) -> str:
    """Zapíše súbor do skrytého súkromného priečinka vedľa a hotový dostane voľné meno (nič neprepíše)."""
    work = tempfile.mkdtemp(prefix=".rsc-transcribe-", dir=folder)
    try:
        built = os.path.join(work, "text." + ext)
        with open(built, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(text)
        return rsc_pdf.place_free(built, folder, base, ext)
    finally:
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------- nástroje a modely

def tool_dirs() -> list[str]:
    home = os.path.expanduser("~")
    dirs = [os.path.join(home, ".local", "bin"), os.path.join(home, "bin")]
    if sys.platform == "darwin":
        dirs += ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
    elif not ON_WINDOWS:
        dirs += ["/usr/local/bin", "/usr/bin"]
    local = os.environ.get("LOCALAPPDATA")
    if local:
        dirs += [os.path.join(local, "whisper.cpp"), os.path.join(local, "whisper.cpp", "bin"),
                 os.path.join(local, "whisper.cpp", "rsync-commander"),
                 os.path.join(local, "Microsoft", "WinGet", "Links")]
    return dirs


def find_tool(name: str) -> str | None:
    """Program z PATH (len absolútne položky, nie aktuálny priečinok) alebo zo známych priečinkov; na Windowse len .exe."""
    if custom := rsc_paths.custom_for_name(name):   # vlastná cesta z Pomocných nástrojov (len keď prešla kontrolou)
        return custom
    entries = [e for e in os.environ.get("PATH", "").split(os.pathsep) if e and e != "." and os.path.isabs(e)] + tool_dirs()
    for entry in entries:
        for candidate in ([name + ".exe"] if ON_WINDOWS and not name.lower().endswith(".exe") else [name]):
            path = os.path.join(entry, candidate)
            if os.path.isfile(path) and (ON_WINDOWS or os.access(path, os.X_OK)):
                return os.path.abspath(path)
    return None


def model_dirs() -> list[str]:
    home = os.path.expanduser("~")
    dirs = [os.path.join(home, ".cache", "whisper.cpp"), os.path.join(home, ".cache", "whisper"),
            os.path.join(home, ".local", "share", "whisper.cpp"), os.path.join(home, "models")]
    if sys.platform == "darwin":
        dirs += [os.path.join(home, "Library", "Application Support", "whisper.cpp"), "/opt/homebrew/share/whisper-cpp",
                 "/opt/homebrew/share/whisper-cpp/models", "/usr/local/share/whisper-cpp", "/usr/local/share/whisper-cpp/models"]
    elif not ON_WINDOWS:
        dirs += ["/usr/share/whisper.cpp/models", "/usr/local/share/whisper-cpp", "/usr/local/share/whisper-cpp/models"]
    local = os.environ.get("LOCALAPPDATA")
    if local:
        dirs += [os.path.join(local, "whisper.cpp"), os.path.join(local, "whisper.cpp", "models")]
    return dirs


def is_regular(path: str) -> bool:
    try:
        return stat.S_ISREG(os.stat(path).st_mode)
    except OSError:
        return False


def english_only(path: str) -> bool:
    name = os.path.basename(path).lower()
    return ".en." in name or ".en-" in name or name.endswith(".en.bin")


def is_ggml(path: str) -> bool:
    try:
        with open(path, "rb") as handle:
            return handle.read(4) == b"lmgg"
    except OSError:
        return False


def installed_models(extra: list[str] | None = None) -> list[str]:
    found: list[str] = []
    for folder in (extra or []) + model_dirs():
        try:
            names = sorted(os.listdir(folder))
        except OSError:
            continue
        for name in names:
            path = os.path.join(folder, name)
            if name.startswith("ggml-") and name.endswith(".bin") and path not in found and is_regular(path) and is_ggml(path):
                found.append(path)
    return found


def best_model(found: list[str]) -> str | None:
    def rank(path: str) -> tuple[int, int, str]:
        name = os.path.basename(path)
        size = next((i for i, s in enumerate(MODEL_ORDER) if name.startswith("ggml-" + s)), len(MODEL_ORDER))
        return (1 if english_only(path) else 0), size, path
    return min(found, key=rank) if found else None


def default_model(configured: str | None = None) -> str | None:
    """RSC_WHISPER_MODEL, potom model z Nastavení (`configured`), inak najlepší nainštalovaný (viacjazyčné majú prednosť)."""
    custom = os.environ.get("RSC_WHISPER_MODEL")
    if custom and os.path.isabs(custom) and is_regular(custom):
        return custom
    if configured and os.path.isabs(configured) and is_regular(configured):
        return configured
    return best_model(installed_models())


def resolve_model(value: str | None, configured: str | None = None) -> str:
    """Model z --model / požiadavky: celá cesta, alebo názov či skratka („tiny“, „large-v3-turbo-q5_0“, „ggml-tiny.bin“) z nainštalovaných."""
    if not value:
        chosen = default_model(configured)
        if not chosen:
            raise TranscribeError(T("whisper.cpp je nainštalovaný, ale chýba model. Stiahnite ho v Nastavenia → AI → Prepis reči (alebo nastavte RSC_WHISPER_MODEL)."))
        return chosen
    if not isinstance(value, str) or len(value) > 500 or "\0" in value:
        raise TranscribeError(T("Model „%s“ sa nenašiel.") % clean_text(value, 60))
    if os.path.isabs(value):
        if not is_regular(value):
            raise TranscribeError(T("Model „%s“ sa nenašiel.") % clean_text(os.path.basename(value), 60))
        if not is_ggml(value):
            raise TranscribeError(T("Model nie je model whisper.cpp (ggml): %s") % clean_text(os.path.basename(value), 60))
        return value
    wanted = {value, f"ggml-{value}.bin", f"ggml-{value}"}
    for path in installed_models():
        if os.path.basename(path) in wanted:
            return path
    raise TranscribeError(T("Model „%s“ sa nenašiel.") % clean_text(value, 60))


def normalize_language(value: object) -> str:
    code = "auto" if value in (None, "") else str(value).strip().lower()
    if code != "auto" and code not in LANGUAGES:
        raise TranscribeError(T("Neznámy jazyk: %s") % clean_text(code, 20))
    return code


def is_audio(path: str) -> bool:
    return os.path.splitext(path)[1][1:].lower() in AUDIO_EXT


def probe_duration(ffprobe: str | None, path: str, cancel=None) -> int | None:
    """Dĺžka média v ms cez ffprobe; None, keď ffprobe nie je alebo dĺžku nevie."""
    if not ffprobe:
        return None
    try:
        code, out, _err = run_process([ffprobe, "-v", "error", "-protocol_whitelist", "file", "-format_whitelist", FFPROBE_FORMATS, "-show_entries", "format=duration",
                                       "-of", "csv=p=0", "-i", "file:" + os.path.abspath(path)], None, cancel, capture=True, timeout=30)
        seconds = float(out.strip().splitlines()[0]) if code == 0 and out.strip() else 0.0
    except (TranscribeError, ValueError, IndexError, OSError):
        return None
    return int(seconds * 1000) if 0 < seconds < 1e6 else None


# ---------------------------------------------------------------- bežiaci proces s limitmi

def _signal_group(pid: int, sig: int) -> None:
    with contextlib.suppress(OSError, ProcessLookupError):
        os.killpg(pid, sig)


def kill_group(proc: subprocess.Popen) -> None:
    """Zabije celú skupinu procesov (whisper-cli aj to, čo spustil); POSIX: SIGTERM a po chvíli SIGKILL. Už vyzdvihnutý (reaped)
    proces sa nechá: jeho číslo mohol dostať cudzí proces."""
    if proc.poll() is not None:
        return
    if ON_WINDOWS:
        with contextlib.suppress(OSError, subprocess.SubprocessError):
            subprocess.run(["taskkill", "/F", "/T", "/PID", str(proc.pid)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0), timeout=10)
        with contextlib.suppress(OSError):
            proc.kill()
    else:
        _signal_group(proc.pid, signal.SIGTERM)
        try:
            proc.wait(KILL_GRACE)
        except subprocess.TimeoutExpired:
            pass
        _signal_group(proc.pid, signal.SIGKILL)
    with contextlib.suppress(subprocess.SubprocessError, OSError):
        proc.wait(5)


def _exited_unreaped(proc: subprocess.Popen, wait: bool) -> bool:
    """POSIX: či hlavný proces skončil, BEZ vyzdvihnutia (číslo skupiny sa tak nemôže uvoľniť pre cudzí proces, kým ju zabíjame).
    Bez `waitid` (alebo na Windowse) sa spolieha na poll()."""
    if ON_WINDOWS or not hasattr(os, "waitid"):
        return proc.poll() is not None
    try:
        flags = os.WEXITED | os.WNOWAIT | (0 if wait else os.WNOHANG)
        return os.waitid(os.P_PID, proc.pid, flags) is not None
    except (OSError, ChildProcessError):
        return proc.poll() is not None


SETPRIV = "/usr/bin/setpriv"


def _parent_death_prefix() -> list[str]:
    """Linux: predpona príkazu, po ktorej potomok dostane SIGKILL, keď zanikne rodič (tvrdé zabitie appky či `rscc`). Cez `setpriv`
    (util-linux), nie cez `preexec_fn`: ten beží vo forknutom potomkovi viacvláknovej appky (hrozí uviaznutie na zámkoch) a nemal
    kontrolu návratovej hodnoty. Bez `setpriv` (alebo mimo Linuxu) je prefix prázdny a spoliehame sa na vlastné zabíjanie skupiny
    procesov (Stop, výnimka, časový limit, atexit)."""
    if not sys.platform.startswith("linux"):
        return []
    if os.path.isfile(SETPRIV) and os.access(SETPRIV, os.X_OK):
        return [SETPRIV, "--pdeathsig", "KILL", "--"]
    return []


class _Pending:
    """Počet bajtov vo fronte riadkov: čitateľ čaká, kým sa fronta nevyprázdni (limit je v bajtoch, nielen v počte riadkov)."""

    def __init__(self) -> None:
        self.bytes = 0
        self.lock = threading.Lock()

    def add(self, count: int) -> None:
        with self.lock:
            self.bytes += count


def _read_lines(stream, out: "queue.Queue", max_line: int, pending: "_Pending | None" = None, stop: "threading.Event | None" = None) -> None:
    try:
        while True:
            line = stream.readline(max_line + 1)
            if not line:
                break
            if len(line) > max_line and not line.endswith(b"\n"):
                while True:   # zvyšok príliš dlhého riadku sa zahodí
                    rest = stream.readline(max_line)
                    if not rest or rest.endswith(b"\n"):
                        break
                line = line[:max_line]
            if pending is not None:
                while pending.bytes > QUEUE_BYTES and not (stop and stop.is_set()):
                    time.sleep(0.01)
                pending.add(len(line))
            out.put(line)
    except (OSError, ValueError):
        pass
    finally:
        out.put(None)


def run_process(argv: list[str], cwd: str | None, cancel, on_line: Callable[[bytes], None] | None = None, capture: bool = False,
                timeout: float | None = None) -> tuple[int, str, str]:
    """Spustí program bez shellu v novej skupine procesov; riadky z stdout ide `on_line` (alebo sa zbierajú pri `capture`), chvost
    stderr sa vráti. Stop (`cancel` je udalosť), výnimka (aj KeyboardInterrupt) aj časový limit zabijú celú skupinu.
    Vráti (kód, stdout pri capture, chvost stderr); pri Stop vyvolá Cancelled."""
    kwargs: dict = {}
    name = os.path.basename(argv[0])
    if ON_WINDOWS:
        kwargs["creationflags"] = getattr(subprocess, "CREATE_NO_WINDOW", 0) | getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0)
    else:
        kwargs["start_new_session"] = True
        argv = _parent_death_prefix() + list(argv)
    try:
        proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, cwd=cwd, **kwargs)
    except OSError as error:
        raise TranscribeError(f"{name}: {error.strerror or error}") from None
    lines: queue.Queue = queue.Queue(maxsize=2000)
    errors: queue.Queue = queue.Queue(maxsize=200)
    pending = _Pending()
    halt = threading.Event()
    readers = [threading.Thread(target=_read_lines, args=(proc.stdout, lines, MAX_LINE, pending, halt), daemon=True),
               threading.Thread(target=_read_lines, args=(proc.stderr, errors, 1024), daemon=True)]
    for reader in readers:
        reader.start()
    tail: collections.deque = collections.deque(maxlen=STDERR_TAIL)
    captured: list[str] = []
    deadline = time.monotonic() + timeout if timeout else None
    ended = False
    stderr_ended = False
    exit_seen = 0.0
    try:
        while not ended:
            try:   # chvost stderr sa zbiera priebežne (inak by sa plná rúra zaseklo)
                while not stderr_ended:
                    chunk = errors.get_nowait()
                    if chunk is None:
                        stderr_ended = True
                    else:
                        tail.extend(chunk)
            except queue.Empty:
                pass
            if cancel is not None and cancel.is_set():
                kill_group(proc)
                raise Cancelled(T("Prepis zrušený."))
            if deadline and time.monotonic() > deadline:
                kill_group(proc)
                raise TranscribeError(T("%s skončil s chybou %s") % (os.path.basename(argv[0]), "timeout"))
            try:
                line = lines.get(timeout=0.1)
            except queue.Empty:
                if _exited_unreaped(proc, wait=False):   # proces skončil, ale rúru drží potomok: po chvíli sa nečaká a skupina sa zabije
                    exit_seen = exit_seen or time.monotonic()
                    if time.monotonic() - exit_seen > 1.0:
                        break
                continue
            if line is None:
                ended = True
            else:
                pending.add(-len(line))
                if capture:
                    captured.append(line.decode("utf-8", "replace"))
                elif on_line is not None:
                    on_line(line)
        if not ON_WINDOWS:
            while not _exited_unreaped(proc, wait=False):   # počká na koniec bez vyzdvihnutia (Stop a limit platia aj tu)…
                if cancel is not None and cancel.is_set():
                    kill_group(proc)
                    raise Cancelled(T("Prepis zrušený."))
                if deadline and time.monotonic() > deadline:
                    kill_group(proc)
                    raise TranscribeError(T("%s skončil s chybou %s") % (os.path.basename(argv[0]), "timeout"))
                time.sleep(0.05)
            _signal_group(proc.pid, signal.SIGKILL)     # …zabije potomkov, čo prežili hlavný proces (číslo skupiny je ešte naše)
        code = proc.wait()
        while not stderr_ended:   # po konci procesu doberie zvyšok chvosta stderr
            try:
                chunk = errors.get(timeout=1)
            except queue.Empty:
                break
            if chunk is None:
                break
            tail.extend(chunk)
        return code, "".join(captured), bytes(tail).decode("utf-8", "replace")
    except BaseException:
        kill_group(proc)
        raise
    finally:
        halt.set()
        if proc.poll() is None:
            kill_group(proc)
        for reader in readers:
            reader.join(2)
        for stream in (proc.stdout, proc.stderr):
            with contextlib.suppress(OSError, ValueError):
                stream.close()


# ---------------------------------------------------------------- stav (rozpracovaný prepis)

def prepare_state_folder(folder: str) -> None:
    """Priečinok so stavmi musí byť skutočný priečinok (nie odkaz) tohto používateľa; práva sa sprísnia na 0700."""
    try:
        try:
            info = os.lstat(folder)
        except FileNotFoundError:
            os.makedirs(os.path.dirname(folder), exist_ok=True)
            os.mkdir(folder, 0o700)
            info = os.lstat(folder)
        if not stat.S_ISDIR(info.st_mode):
            raise OSError("not a directory")
        if hasattr(os, "getuid") and info.st_uid != os.getuid():
            raise OSError("foreign owner")
        if hasattr(os, "getuid") and info.st_mode & 0o077:
            os.chmod(folder, 0o700)
    except OSError:
        raise TranscribeError(T("Priečinok pre rozpracované prepisy nie je bezpečný: %s") % clean_text(folder, 200)) from None


def state_path(base: str, source: str, model: str, language: str, translate: bool) -> str:
    """<base>/transcribe/<hash>.json podľa cesty zdroja, modelu (meno + veľkosť), jazyka a režimu prekladu do angličtiny."""
    try:
        size = os.stat(model).st_size
    except OSError:
        size = 0
    raw = "\0".join((os.path.abspath(source), os.path.basename(model), str(size), language, "1" if translate else "0"))
    key = hashlib.sha256(raw.encode("utf-8", "surrogateescape")).hexdigest()[:40]
    return os.path.join(base, "transcribe", f"{key}.json")


def _state_ok(state: object) -> bool:
    if not isinstance(state, dict) or state.get("version") != 1:
        return False
    segments = state.get("segments")
    if not isinstance(segments, list) or len(segments) > MAX_SEGMENTS:
        return False
    previous_end = 0
    for item in segments:
        if (not isinstance(item, list) or len(item) != 3 or not all(isinstance(x, int) and not isinstance(x, bool) for x in item[:2])
                or not isinstance(item[2], str) or not 0 <= item[0] <= item[1] <= MAX_MS or item[1] < previous_end):
            return False
        previous_end = item[1]
    return (isinstance(state.get("size"), int) and isinstance(state.get("mtime_ns"), int) and isinstance(state.get("model"), str)
            and isinstance(state.get("language"), str) and isinstance(state.get("translate"), bool)
            and (state.get("duration_ms") is None or isinstance(state.get("duration_ms"), int)))


def save_state(state: dict, path: str, sync: bool = False) -> None:
    """Atómový zápis stavu (dočasný súbor 0600 v tom istom priečinku, potom premenovanie)."""
    folder = os.path.dirname(os.path.abspath(path))
    handle, temp = tempfile.mkstemp(prefix=".rsc-transcribe-state-", dir=folder)
    try:
        with os.fdopen(handle, "w", encoding="utf-8") as out:
            json.dump(state, out, separators=(",", ":"))   # ASCII: cesta mimo UTF-8 sa dá zapísať
            out.flush()
            if sync:
                os.fsync(out.fileno())
        os.replace(temp, path)
    except BaseException:
        with contextlib.suppress(OSError):
            os.remove(temp)
        raise


def source_identity(path: str) -> tuple[int, int]:
    try:
        info = os.stat(path)
    except OSError:
        raise TranscribeError(T("Súbor sa nedá prečítať: %s") % clean_text(os.path.basename(path), 60)) from None
    if not stat.S_ISREG(info.st_mode):
        raise TranscribeError(T("Cesta musí byť absolútna a ukazovať na bežný súbor."))
    return info.st_size, info.st_mtime_ns


def load_state(path: str, source: str | None = None) -> dict:
    """Načíta uložený stav; so `source` overí, že sa zdroj nezmenil (inak SourceChanged)."""
    try:
        if os.path.getsize(path) > MAX_STATE_BYTES:
            raise ValueError
        with open(path, encoding="utf-8") as handle:
            state = json.load(handle)
    except (OSError, ValueError, RecursionError):
        raise TranscribeError(T("Uložený stav prepisu je poškodený.")) from None
    if not _state_ok(state):
        raise TranscribeError(T("Uložený stav prepisu je poškodený."))
    if source is not None and (state["size"], state["mtime_ns"]) != source_identity(source):
        raise SourceChanged(T("Zdrojový súbor sa zmenil, uložený prepis sa nedá dokončiť."))
    return state


def find_saved(base: str, source: str, model: str, language: str, translate: bool) -> dict | None:
    """Uložený rozpracovaný prepis tohto súboru s týmto modelom a jazykom → {segments, done_ms, duration_ms}; zmenený zdroj sa zmaže."""
    prepare_state_folder(os.path.join(base, "transcribe"))
    path = state_path(base, source, model, language, translate)
    if not os.path.lexists(path):
        return None
    try:
        state = load_state(path, source)
    except SourceChanged:
        with contextlib.suppress(OSError):
            os.remove(path)
        return None
    except TranscribeError:
        return None
    if not state["segments"]:
        return None
    return {"segments": len(state["segments"]), "done_ms": state["segments"][-1][1], "duration_ms": state.get("duration_ms")}


# ---------------------------------------------------------------- zámok zdroja a dočasné priečinky

def lock_path(base: str, source: str) -> str:
    key = hashlib.sha256(("lock\0" + os.path.abspath(source)).encode("utf-8", "surrogateescape")).hexdigest()[:40]
    return os.path.join(base, "transcribe", f"{key}.lock")


class SourceLock:
    """Zámok na jeden zdrojový súbor (cez všetky modely a jazyky): naraz ho prepisuje najviac jedna úloha, či už z appky,
    z `rscc transcribe` alebo z druhej inštancie. POSIX: flock (po páde procesu zámok zaniká sám, žiadny „zostatý“ zámok);
    Windows: msvcrt.locking. Súbor zámku obsahuje pid len pre človeka."""

    def __init__(self, base: str, source: str) -> None:
        self.path = lock_path(base, source)
        self.fd: int | None = None

    def acquire(self) -> "SourceLock":
        prepare_state_folder(os.path.dirname(self.path))
        for _attempt in range(5):
            try:
                fd = os.open(self.path, os.O_RDWR | os.O_CREAT | getattr(os, "O_NOFOLLOW", 0), 0o600)
            except OSError:
                raise TranscribeError(T("Priečinok pre rozpracované prepisy nie je bezpečný: %s") % clean_text(os.path.dirname(self.path), 200)) from None
            try:
                if ON_WINDOWS:
                    import msvcrt
                    msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
                else:
                    import fcntl
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError:
                os.close(fd)
                raise TranscribeError(T("Tento súbor sa práve prepisuje inde.")) from None
            if not ON_WINDOWS:   # súbor medzitým mohol byť zmazaný (iná úloha ho odstránila po skončení): zámok treba na tom, čo v priečinku je
                try:
                    if os.fstat(fd).st_ino != os.stat(self.path).st_ino:
                        os.close(fd)
                        continue
                except OSError:
                    os.close(fd)
                    continue
            self.fd = fd
            with contextlib.suppress(OSError):
                os.ftruncate(fd, 0)
                os.write(fd, f"{os.getpid()}\n".encode())
            return self
        raise TranscribeError(T("Tento súbor sa práve prepisuje inde."))

    def release(self) -> None:
        fd, self.fd = self.fd, None
        if fd is None:
            return
        if not ON_WINDOWS:
            with contextlib.suppress(OSError):
                os.remove(self.path)   # ešte pod zámkom: ďalší záujemca si vytvorí nový súbor
        with contextlib.suppress(OSError):
            os.close(fd)
        if ON_WINDOWS:
            with contextlib.suppress(OSError):
                os.remove(self.path)

    def __enter__(self) -> "SourceLock":
        return self.acquire()

    def __exit__(self, *_exc) -> None:
        self.release()


def make_work_dir() -> str:
    """Súkromný (0700) pracovný priečinok; meno nesie pid, aby sa osirelé dali bezpečne rozpoznať."""
    return tempfile.mkdtemp(prefix=f"{TEMP_PREFIX}{os.getpid()}-")


def _pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    if ON_WINDOWS:
        try:
            import ctypes
            handle = ctypes.windll.kernel32.OpenProcess(0x1000, False, pid)   # PROCESS_QUERY_LIMITED_INFORMATION
            if handle:
                ctypes.windll.kernel32.CloseHandle(handle)
                return True
        except (OSError, AttributeError):
            return True
        return False
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except OSError:
        return True
    return True


def clean_stale_work_dirs(older_than: float = TEMP_STALE, temp: str | None = None) -> int:
    """Zmaže osirelé `rsc-whisper-<pid>-*` v dočasnom priečinku: presné meno, náš používateľ, skutočný priečinok (nie odkaz),
    pid už nebeží a priečinok je starší než 10 minút. Vráti počet zmazaných."""
    folder = temp or tempfile.gettempdir()
    removed = 0
    try:
        names = os.listdir(folder)
    except OSError:
        return 0
    for name in names:
        match = re.fullmatch(re.escape(TEMP_PREFIX) + r"(\d{1,10})-[A-Za-z0-9_]{4,12}", name)
        if not match:
            continue
        path = os.path.join(folder, name)
        try:
            info = os.lstat(path)
            if not stat.S_ISDIR(info.st_mode) or (hasattr(os, "getuid") and info.st_uid != os.getuid()):
                continue
            if time.time() - info.st_mtime < older_than or _pid_alive(int(match.group(1))):
                continue
            shutil.rmtree(path, ignore_errors=True)
            removed += 1
        except OSError:
            continue
    return removed


# ---------------------------------------------------------------- úloha

class Job:
    """Prepis jedného súboru. `segments` je zoznam [(začiatok ms, koniec ms, text)], len sa pridáva (čítať smie aj iné vlákno)."""

    def __init__(self, path: str, model: str, language: str = "auto", translate: bool = False, formats=("txt",), base: str | None = None,
                 resume: bool = False, cli: str | None = None, ffmpeg: str | None = None, ffprobe: str | None = None,
                 on_segment: Callable[[int, int, int, str], None] | None = None,
                 on_progress: Callable[[int | None, int, int | None], None] | None = None) -> None:
        self.path = os.path.abspath(path)
        self.model = model
        self.language = normalize_language(language)
        self.translate = bool(translate)
        self.formats = normalize_formats(formats)
        self.base = base
        self.resume = resume
        self.cli = cli or find_tool("whisper-cli") or find_tool("whisper-cpp")
        self.ffmpeg = ffmpeg if ffmpeg is not None else find_tool("ffmpeg")
        self.ffprobe = ffprobe if ffprobe is not None else find_tool("ffprobe")
        self.on_segment = on_segment
        self.on_progress = on_progress
        self.segments: list[tuple[int, int, str]] = []
        self.duration_ms: int | None = None
        self.size, self.mtime_ns = 0, 0
        self.total_chars = 0
        self.state_file = state_path(base, self.path, model, self.language, self.translate) if base else None
        self.stderr_tail = ""
        self.last_save = 0.0
        self.dirty = False
        self.folder_ok = False
        self.noise_lines = 0
        self.noise_bytes = 0

    # --- kontroly pred behom
    def check_source(self) -> None:
        self.size, self.mtime_ns = source_identity(self.path)

    def check(self) -> None:
        if not self.cli:
            raise TranscribeError(T("Prepis reči potrebuje whisper.cpp (whisper-cli) na tomto počítači. Nič sa neposiela na internet."))
        if not is_regular(self.model):
            raise TranscribeError(T("Model „%s“ sa nenašiel.") % clean_text(os.path.basename(self.model), 60))
        if not is_ggml(self.model):
            raise TranscribeError(T("Model nie je model whisper.cpp (ggml): %s") % clean_text(os.path.basename(self.model), 60))
        if english_only(self.model):
            if self.language not in ("auto", "en"):
                raise TranscribeError(T("Model %s vie len angličtinu – zvoľte viacjazyčný model (bez .en v názve).") % clean_text(os.path.basename(self.model), 60))
            if self.translate:
                raise TranscribeError(T("Preklad do angličtiny vie len viacjazyčný model (bez .en v názve)."))
        self.check_source()

    def load(self) -> None:
        """Pri `resume` načíta uložený stav (chyba, ak žiadny nie je); inak začína odznova."""
        self.segments, self.total_chars = [], 0
        if not self.state_file:
            if self.resume:
                raise TranscribeError(T("Pre tento súbor, model a jazyk nie je uložený rozpracovaný prepis."))
            return
        prepare_state_folder(os.path.dirname(self.state_file))
        self.folder_ok = True
        if not self.resume:
            return
        if not os.path.lexists(self.state_file):
            raise TranscribeError(T("Pre tento súbor, model a jazyk nie je uložený rozpracovaný prepis."))
        try:
            state = load_state(self.state_file, self.path)
        except SourceChanged:
            with contextlib.suppress(OSError):
                os.remove(self.state_file)
            raise
        if (state["model"], state["language"], state["translate"]) != (os.path.basename(self.model), self.language, self.translate):
            raise TranscribeError(T("Uložený stav prepisu je poškodený."))
        self.segments = [(s, e, clean_text(t)) for s, e, t in state["segments"]]
        self.total_chars = sum(len(t) for _s, _e, t in self.segments)
        self.duration_ms = state.get("duration_ms")

    def state(self) -> dict:
        return {"version": 1, "source": os.path.basename(self.path), "size": self.size, "mtime_ns": self.mtime_ns,
                "model": os.path.basename(self.model), "language": self.language, "translate": self.translate,
                "duration_ms": self.duration_ms, "segments": [list(s) for s in self.segments]}

    def save(self, sync: bool = False) -> None:
        if self.state_file and self.segments:
            if not self.folder_ok:   # priečinok sa overuje raz za úlohu, nie pri každom segmente
                prepare_state_folder(os.path.dirname(self.state_file))
                self.folder_ok = True
            save_state(self.state(), self.state_file, sync)
        self.last_save = time.monotonic()
        self.dirty = False

    def save_soon(self) -> None:
        """Zápis stavu po segmente je najviac raz za SAVE_EVERY; Stop, chyba, SIGTERM aj koniec ukladajú hneď (`save(sync=True)`)."""
        if time.monotonic() - self.last_save >= SAVE_EVERY:
            self.save()
        else:
            self.dirty = True

    def limit_ms(self, after_ms: int) -> int:
        """Najneskorší prijateľný koniec segmentu: dĺžka média + rezerva, bez dĺžky len rozumný skok za doterajší koniec."""
        return self.duration_ms + DURATION_MARGIN if self.duration_ms else after_ms + UNKNOWN_JUMP

    def trim_implausible(self) -> bool:
        """Z uloženého stavu odstráni segmenty od prvého, ktorého koniec je nemožný (výmysel whisperu, napr. 399 h pri 10 minútach);
        inak by otrávil pokračovanie."""
        previous = 0
        for index, (_start, end, _text) in enumerate(self.segments):
            if end > self.limit_ms(previous):
                del self.segments[index:]
                self.total_chars = sum(len(t) for _s, _e, t in self.segments)
                self.dirty = True
                return True
            previous = end
        return False

    def discard_state(self) -> None:
        if self.state_file:
            with contextlib.suppress(OSError):
                os.remove(self.state_file)

    @property
    def done_ms(self) -> int:
        return self.segments[-1][1] if self.segments else 0

    def percent(self) -> int | None:
        if not self.duration_ms:
            return None
        return min(99, self.done_ms * 100 // self.duration_ms)

    # --- beh
    def add_segment(self, start: int, end: int, text: str) -> bool:
        """Pridá hotový segment (a uloží stav). Segmenty, ktoré nesedia za koniec doterajšieho prepisu, sa zahodia."""
        if self.segments and (end <= self.done_ms or start < self.done_ms - 200):
            return False
        if end > self.limit_ms(self.done_ms):   # výmysel whisperu (čas ďaleko za koncom média) sa nepripustí
            return False
        if len(self.segments) >= MAX_SEGMENTS or self.total_chars + len(text) > MAX_TOTAL_CHARS:
            raise TranscribeError(T("Prepis je príliš dlhý."))
        start = max(start, self.done_ms)
        self.segments.append((start, end, text))
        self.total_chars += len(text)
        self.save_soon()
        if self.on_segment:
            self.on_segment(len(self.segments) - 1, start, end, text)
        if self.on_progress:
            self.on_progress(self.percent(), end, self.duration_ms)
        return True

    def run(self, cancel: threading.Event | None = None) -> list[str]:
        """Prepíše (alebo dokončí) súbor a zapíše výstupy vedľa originálu; vráti ich cesty. Pri Stop, chybe aj prerušení ostane stav.
        Jeden súbor naraz prepisuje najviac jedna úloha (zámok); druhý pokus dostane chybu."""
        self.check()
        if not self.base:
            return self.run_locked(cancel)
        with SourceLock(self.base, self.path):
            return self.run_locked(cancel)

    def run_locked(self, cancel: threading.Event | None) -> list[str]:
        self.load()
        if self.duration_ms is None:   # dĺžka originálu (aj pre pokračovanie): základ percent a kontroly nezmyselných časov
            self.duration_ms = probe_duration(self.ffprobe, self.path, cancel)
        self.trim_implausible()
        for index, (start, end, text) in enumerate(self.segments):   # už hotové segmenty sa najprv ohlásia (okno ich ukáže)
            if self.on_segment:
                self.on_segment(index, start, end, text)
        clean_stale_work_dirs()
        work = make_work_dir()   # 0700
        try:
            wav = self.prepare_audio(work, cancel)
            if self.on_progress:
                self.on_progress(self.percent(), self.done_ms, self.duration_ms)
            argv = [self.cli, "-m", self.model, "-l", self.language, "-np"]
            if self.translate:
                argv.append("-tr")
            if self.done_ms:
                argv += ["-ot", str(self.done_ms)]
            argv += ["-f", wav]

            def line(raw: bytes) -> None:
                parsed = parse_segment_line(raw)
                if parsed:
                    self.add_segment(*parsed)
                    return
                self.noise_lines += 1   # iný výstup než segment je obmedzený (počet aj bajty), inak by whisper mohol zahltiť prepis
                self.noise_bytes += len(raw)
                if self.noise_lines > NOISE_LINES or self.noise_bytes > NOISE_BYTES:
                    raise TranscribeError(T("%s skončil s chybou %s") % (os.path.basename(self.cli), "output limit"))
            try:
                code, _out, self.stderr_tail = run_process(argv, work, cancel, on_line=line)
            except BaseException:
                with contextlib.suppress(OSError, TranscribeError):
                    self.save(sync=True)   # čo je hotové, ostane uložené aj pri Stop, chybe či SIGTERM
                raise
            if code != 0:
                self.save(sync=True)
                last = (self.stderr_tail.strip().splitlines() or [""])[-1]
                raise TranscribeError(T("%s skončil s chybou %s") % (os.path.basename(self.cli), code) + (": " + clean_text(last, 200) if last else ""))
        finally:
            shutil.rmtree(work, ignore_errors=True)
        if not self.segments:
            self.discard_state()
            raise TranscribeError(T("V súbore „%s“ sa nenašla žiadna reč.") % clean_text(os.path.basename(self.path), 80))
        self.save(sync=True)
        made = self.write_outputs(self.formats)
        self.discard_state()
        if self.on_progress:
            self.on_progress(100, self.done_ms, self.duration_ms)
        return made

    def prepare_audio(self, work: str, cancel) -> str:
        """Súbor pre whisper-cli: WAV sa číta priamo z originálu (nikdy sa nekopíruje), iné formáty prevedie ffmpeg na WAV 16 kHz mono.
        Cesta je vždy absolútna (nezačína „-“), ffmpeg ju dostane ako „file:<cesta>“, takže z mena súboru nevznikne žiadna voľba."""
        ext = os.path.splitext(self.path)[1].lower()
        if ext == ".wav":
            return self.path
        if not self.ffmpeg:
            raise TranscribeError(T("Na prepis formátu „%s“ cez whisper.cpp treba ffmpeg, alebo použite súbor WAV.") % clean_text(ext[1:], 10))
        wav = os.path.join(work, "audio.wav")
        code, _out, err = run_process([self.ffmpeg, "-nostdin", "-hide_banner", "-loglevel", "error", "-protocol_whitelist", "file",
                                       "-format_whitelist", FFPROBE_FORMATS, "-i", "file:" + self.path, "-vn", "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le", wav], work, cancel)
        if code != 0 or not os.path.isfile(wav):
            last = (err.strip().splitlines() or [""])[-1]
            raise TranscribeError(T("%s skončil s chybou %s") % ("ffmpeg", code) + (": " + clean_text(last, 200) if last else ""))
        return wav

    # --- výstupy
    def write_outputs(self, formats, partial: bool = False) -> list[str]:
        if not self.segments:
            raise TranscribeError(T("Čiastočný prepis je prázdny."))
        folder, base = output_base(self.path, partial)
        made: list[str] = []
        for fmt in normalize_formats(formats):
            made.append(write_output(folder, base, fmt, render(self.segments, fmt)))
        return made

    def save_partial(self, formats=("txt",)) -> list[str]:
        """Doterajší prepis ako „meno (čiastočný).txt“ (a srt/vtt); stav ostáva, dá sa pokračovať."""
        self.check_source()
        if self.base:
            with SourceLock(self.base, self.path):
                return self.partial_locked(formats)
        return self.partial_locked(formats)

    def partial_locked(self, formats) -> list[str]:
        self.load_for_partial()
        return self.write_outputs(formats, partial=True)

    def load_for_partial(self) -> None:
        saved_resume, self.resume = self.resume, True
        try:
            self.load()
        finally:
            self.resume = saved_resume
