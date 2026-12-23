"""Zdroje prekladu, ktoré nie sú obyčajný text: TEXTOVÉ titulky z MKV a text z PDF a obrázkov (bez Qt, len štandardná knižnica
+ rsc_mkv + rsc_pdf). Jadro prekladu (rsc_translate.py) z nich dostane obyčajný text (srt, vtt, txt) a ďalej sa správa ako pri
súbore txt/srt/vtt; tento modul nič neprekladá a nič nezapisuje vedľa zdroja.

MKV (MKVToolNix sa len spúšťa, ako v rsc_mkv.py):
- stopy sa čítajú cez rsc_mkv.load_tracks (`mkvmerge -J`), vybraná stopa sa uloží cez `mkvextract` do SÚKROMNÉHO pracovného
  priečinka (0700, v priečinku stavov prekladu, nie vedľa filmu), prečíta sa do pamäte a priečinok sa zmaže. Film sa len číta:
  nikdy sa nezapíše ani nepresunie;
- text: SRT, ASS/SSA a WebVTT. ASS/SSA sa PREVEDIE na SRT (časy a text ostanú, štýly, polohy a efekty sa zahodia; riadky
  s kreslením {\\p1} a komentáre sa vynechajú) – zachovať značky {…} by znamenalo posielať modelu aj kód efektov a výsledok by
  sa nedal spoľahlivo skontrolovať; SRT je to, čo prehrávače načítajú všade. Obrazové titulky (PGS, VobSub, DVB) sa ponúkajú
  vypnuté s dôvodom;
- meno výsledku: „Film.sk.srt“ (jazyk za názvom filmu, bez zátvoriek) – tak ho VLC, mpv, Plex, Jellyfin aj Infuse načítajú
  samy; rovnaký tvar má „uložiť titulky zvlášť“ v rsc_mkv.subtitle_targets.

PDF a obrázky: výsledok je TEXT („zmluva (sk).txt“), nikdy preložené PDF. Strany sa čítajú takto: PDF s textovou vrstvou cez pypdf
(rsc_pdf.pdf_library – to isté ako rozpoznanie textu vo Windowse), inak poppler `pdftotext` (to isté ako rozpoznanie textu na
Linuxe); strany bez textu a obrázky cez tesseract (rovnaké volanie ako rozpoznanie textu v okne; `pdftoppm` vykreslí stranu na
najviac 2400 bodov). Okná si môžu dať text strán dodať vlastným čítačom (macOS: PDFKit a Vision; Windows: systémové
rozpoznávanie) – jadro potom dostane len zoznam textov strán. Nič sa nesťahuje ani neinštaluje a každé volanie má časový limit.
Text strán je nedôveryhodný: riadiace a obojsmerné znaky sa vyhodia, veľkosť aj počet strán sú ohraničené.

Texty pre používateľa idú cez T() (preklad si nastavuje rsc_translate.T).
"""
from __future__ import annotations

import contextlib
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unicodedata
from typing import Callable

if __name__ == "__main__":   # podproces `python -I tento_súbor --extract-pdf …`: -I nepridáva priečinok skriptu
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rsc_mkv  # noqa: E402
import rsc_pdf  # noqa: E402


def T(text: str) -> str:
    import rsc_translate   # až pri volaní: modul rsc_translate tento modul načíta ako prvý
    return rsc_translate.T(text)


class MediaError(RuntimeError):
    """Čitateľná správa pre používateľa (jadro ju zmení na TranslateError)."""


class Cancelled(MediaError):
    """Používateľ zrušil prácu."""


EN_TEXTS = {
    "obrazové titulky sa nedajú preložiť": "picture subtitles cannot be translated",
    "tento formát titulkov sa nedá preložiť": "this subtitle format cannot be translated",
    "Na preklad titulkov z videa treba MKVToolNix (mkvmerge a mkvextract).": "Translating subtitles from a video needs MKVToolNix (mkvmerge and mkvextract).",
    "Vyberte stopu s titulkami.": "Choose a subtitle track.",
    "Stopa %d v súbore nie je.": "Track %d is not in the file.",
    "Stopa %d nie je textová, preto sa nedá preložiť.": "Track %d is not a text track, so it cannot be translated.",
    "Titulky sa z videa nepodarilo vybrať: %s": "The subtitles could not be taken from the video: %s",
    "Titulky z videa sú príliš veľké.": "The subtitles from the video are too large.",
    "Titulky neobsahujú žiadny text.": "The subtitles contain no text.",
    "Z ASS/SSA sa prevzal len text a časy; štýly, polohy a efekty sa zahodili (výsledok je SRT).": "Only the text and timings were taken from ASS/SSA; styles, positions and effects were dropped (the result is SRT).",
    "Rozbaľujem titulky z videa…": "Extracting the subtitles from the video…",
    "Čítam text dokumentu…": "Reading the text of the document…",
    "Rozpoznávam text, strana %d z %d…": "Recognising text, page %d of %d…",
    "PDF je príliš veľké.": "The PDF is too large.",
    "PDF má priveľa strán (najviac %d).": "The PDF has too many pages (at most %d).",
    "Obrázok je príliš veľký.": "The image is too large.",
    "Obrázok má priveľa bodov (najviac %d miliónov).": "The image has too many pixels (at most %d million).",
    "Titulky z videa sa rozbaľovali príliš dlho.": "Extracting the subtitles from the video took too long.",
    "Formát „%s“ tu rozpoznávanie textu nečíta.": "Text recognition cannot read the format “%s” here.",
    "V dokumente sa nenašiel žiadny text.": "No text was found in the document.",
    "Dokument nemá textovú vrstvu a rozpoznanie textu tu nie je k dispozícii (treba tesseract, a pri PDF aj poppler-utils).": "The document has no text layer and text recognition is not available here (it needs tesseract, and for PDFs also poppler-utils).",
    "Rozpoznanie textu trvalo príliš dlho.": "Text recognition took too long.",
    "Rozpoznanie textu zlyhalo: %s": "Text recognition failed: %s",
    "Text dokumentu je príliš dlhý.": "The text of the document is too long.",
    "mkvextract skončil s chybou %d": "mkvextract ended with error %d",
    "Súbor nie je text v UTF-8.": "The file is not UTF-8 text.",
    "Priečinok pre rozbalené titulky nie je bezpečný: %s": "The folder for extracted subtitles is not safe: %s",
}

MKV_EXTENSIONS = (".mkv", ".mks", ".webm")      # .mka je len zvuk
PDF_EXTENSIONS = (".pdf",)
IMAGE_EXTENSIONS = (".png", ".jpg", ".jpeg", ".tif", ".tiff", ".heic")
# Čo číta tesseract priamo (HEIC nie; to vie len okno cez vlastný čítač)
TESSERACT_IMAGES = (".png", ".jpg", ".jpeg", ".tif", ".tiff")

# kodek titulkov → prípona súboru, ktorú vytvorí mkvextract; len textové kodeky
TEXT_SUBTITLES = {"S_TEXT/UTF8": "srt", "S_TEXT/ASCII": "srt", "S_TEXT/ASS": "ass", "S_TEXT/SSA": "ssa", "S_TEXT/WEBVTT": "vtt"}
PICTURE_SUBTITLES = ("S_HDMV/PGS", "S_VOBSUB", "S_DVBSUB")

MAX_SUBTITLE_BYTES = 8 << 20     # rozbalené titulky
MAX_PDF_BYTES = 200 << 20
MAX_IMAGE_BYTES = 100 << 20
MAX_IMAGE_TOTAL_PIXELS = 400_000_000   # súčet všetkých strán viacstránkového TIFF
MAX_IMAGE_PIXELS = 100_000_000   # ~100 Mpx: väčší obrázok by tesseract rozbalil do gigabajtov pamäte
MAX_EXTRACT_SECONDS = 1800.0     # mkvextract jednej stopy (čítanie celého filmu z pomalého disku môže trvať)
PDF_CHILD_MEMORY = 3 << 29       # 1,5 GiB (RLIMIT_AS) pre podproces s pypdf
MAX_PAGES = 500
MAX_TEXT_BYTES = 8 << 20         # text všetkých strán
MIN_PAGE_TEXT = 20               # strana s menším textom sa pokladá za sken (rovnako ako v rozpoznaní textu v okne)
OCR_PAGE_TIMEOUT = 300.0
OCR_TOTAL_TIMEOUT = 1800.0       # celé rozpoznávanie jedného súboru
TOOL_TIMEOUT = 300.0             # pdftotext, jedna strana pdftoppm
RENDER_SIZE = "2400"             # dlhšia strana vykreslenej strany v bodoch
PARAGRAPH_MAX = 1500             # dlhší odsek sa pre model rozdelí na vety do viacerých riadkov
OCR_LANGS = {"sk": "slk", "cs": "ces", "en": "eng", "fr": "fra", "es": "spa", "pl": "pol", "de": "deu"}

ON_WINDOWS = sys.platform == "win32"
NO_WINDOW: dict = {"creationflags": 0x08000000} if ON_WINDOWS else {}


# ---------------------------------------------------------------- druh zdroja

def media_kind(path: str) -> str | None:
    """„mkv“, „pdf“ alebo „image“ podľa prípony, inak None."""
    ext = os.path.splitext(path)[1].lower()
    if ext in MKV_EXTENSIONS:
        return "mkv"
    if ext in PDF_EXTENSIONS:
        return "pdf"
    if ext in IMAGE_EXTENSIONS:
        return "image"
    return None


def strip_controls(text: str) -> str:
    """Text z cudzieho súboru: bez riadiacich (okrem nového riadka a tabulátora → medzera), obojsmerných a nulovej šírky znakov;
    všetky konce riadkov sa zjednotia na \\n."""
    text = text.replace("\r\n", "\n").replace("\r", "\n").replace("\u2028", "\n").replace("\u2029", "\n").replace("\x0b", "\n")
    out = []
    for ch in text:
        if ch == "\n":
            out.append(ch)
        elif ch == "\t":
            out.append(" ")
        elif unicodedata.category(ch) in ("Cc", "Cs", "Cf") and ch not in "\u200d\u200c":   # Cf: bidi, BOM, soft hyphen…
            continue
        else:
            out.append(ch)
    return "".join(out)


# ---------------------------------------------------------------- MKV: stopy s titulkami

def subtitle_choices(tracks: list[dict]) -> list[dict]:
    """Titulkové stopy filmu pre výber: [{id, lang, name, codec, forced, default, text, reason}]. Obrazové a neznáme sa vrátia
    tiež, s `text` False a dôvodom (okno ich ukáže vypnuté). Vstup je výstup rsc_mkv.parse_tracks (už vyčistený)."""
    out = []
    for track in tracks:
        if track.get("type") != "subtitles":
            continue
        codec_id = str(track.get("codec_id") or "")
        is_text = codec_id in TEXT_SUBTITLES
        reason = ""
        if not is_text:
            reason = T("obrazové titulky sa nedajú preložiť") if codec_id in PICTURE_SUBTITLES else T("tento formát titulkov sa nedá preložiť")
        out.append({"id": int(track["id"]), "lang": str(track.get("lang") or "und"), "name": str(track.get("name") or ""),
                    "codec": str(track.get("codec") or ""), "codec_id": codec_id, "forced": bool(track.get("forced")),
                    "default": bool(track.get("default")), "text": is_text, "reason": reason})
    return out


def default_track(choices: list[dict], source: str | None = None, target: str | None = None) -> int | None:
    """Predvolená stopa: prvá textová v zdrojovom jazyku (ak je zadaný a značka jazyka sedí), inak prvá textová. Stopa, ktorá je už
    v cieľovom jazyku, sa vynechá, kým je iná možnosť; „forced“ (len cudzie repliky) sa zoberie, až keď nie je iná."""
    base = lambda code: (code or "").lower().partition("-")[0]   # noqa: E731
    texts = [c for c in choices if c.get("text")]
    if not texts:
        return None
    pool = [c for c in texts if base(c["lang"]) != base(target)] or texts
    pool = [c for c in pool if not c["forced"]] or pool
    if source:
        match = [c for c in pool if base(c["lang"]) == base(source)]
        if match:
            return match[0]["id"]
    return pool[0]["id"]


def list_subtitles(mkvmerge: str, path: str, cancel: threading.Event | None = None) -> list[dict]:
    """Titulkové stopy filmu (mkvmerge -J)."""
    try:
        return subtitle_choices(rsc_mkv.load_tracks(mkvmerge, path, cancel))
    except rsc_mkv.MkvError as error:
        raise MediaError(str(error)) from None


def film_fingerprint(path: str, track: int) -> str:
    """Odtlačok filmu bez čítania celého súboru (môže mať desiatky GB): veľkosť, čas zmeny a číslo stopy. Zmenený alebo nahradený
    film dá iný odtlačok, takže sa rozpracovaný preklad neobnoví."""
    import hashlib
    info = os.stat(path)
    return hashlib.sha256(f"mkv:{info.st_size}:{info.st_mtime_ns}:{track}".encode()).hexdigest()


WORK_PREFIX = ".rsc-translate-work-"   # + pid vlastníka + „-“ + náhodná časť: osirelé sa dajú rozpoznať (pid už nebeží)


def pid_alive(pid: int) -> bool:
    """Beží proces s týmto pid? (pri neistote True – nič sa potom nezmaže)"""
    if pid <= 0:
        return False
    if ON_WINDOWS:
        try:
            import ctypes
            kernel = ctypes.WinDLL("kernel32", use_last_error=True)
            kernel.OpenProcess.restype = ctypes.c_void_p
            handle = kernel.OpenProcess(0x1000, False, pid)   # PROCESS_QUERY_LIMITED_INFORMATION
            if handle:
                kernel.CloseHandle(ctypes.c_void_p(handle))
                return True
            return ctypes.get_last_error() != 87   # ERROR_INVALID_PARAMETER = taký proces nie je; odmietnutý prístup (5) a iné = žije
        except (OSError, AttributeError):
            return True
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except OSError:
        return True
    return True


def private_workdir(state_folder: str | None) -> str:
    """Súkromný pracovný priečinok (0700) v priečinku stavov; bez neho v systémovom dočasnom. Volajúci ho zmaže."""
    base = state_folder if state_folder and os.path.isdir(state_folder) and not os.path.islink(state_folder) else None
    try:
        return tempfile.mkdtemp(prefix=f"{WORK_PREFIX}{os.getpid()}-", dir=base)
    except OSError as error:
        raise MediaError(T("Priečinok pre rozbalené titulky nie je bezpečný: %s") % (base or tempfile.gettempdir())) from error


def remove_workdir(path: str) -> None:
    """Zmaže pracovný priečinok (len ak je to skutočný priečinok, nie odkaz)."""
    with contextlib.suppress(OSError):
        if stat.S_ISDIR(os.lstat(path).st_mode):
            shutil.rmtree(path, ignore_errors=True)


def subtitle_text(data: bytes) -> str:
    """Bajty titulkov SRT/VTT z filmu → text v UTF-8 bez riadiacich a obojsmerných znakov (zostávajú riadky); iné kódovanie je chyba."""
    try:
        return strip_controls(data.decode("utf-8-sig"))
    except UnicodeDecodeError:
        raise MediaError(T("Súbor nie je text v UTF-8.")) from None


def extract_subtitle(mkvextract: str, film: str, track: dict, state_folder: str | None, cancel: threading.Event | None = None,
                     progress: Callable[[int], None] | None = None) -> tuple[bytes, str]:
    """Uloží stopu `track` (z subtitle_choices) do súkromného priečinka, prečíta ju (najviac MAX_SUBTITLE_BYTES) a priečinok zmaže.
    Vráti (bajty, prípona: srt/ass/ssa/vtt). Film sa len číta."""
    ext = TEXT_SUBTITLES.get(str(track.get("codec_id") or ""))
    if ext is None:
        raise MediaError(T("Stopa %d nie je textová, preto sa nedá preložiť.") % track["id"])
    work = private_workdir(state_folder)
    try:
        target = os.path.join(work, f"track.{ext}")
        try:
            code, _warnings, errors, cancelled = rsc_mkv.run_gui(
                rsc_mkv.extract_args(mkvextract, film, [(int(track["id"]), target)]), progress, cancel,
                limits=(target, MAX_SUBTITLE_BYTES, MAX_EXTRACT_SECONDS))
        except rsc_mkv.OutputLimit as error:
            raise MediaError(T("Titulky z videa sú príliš veľké.") if error.reason == "size" else T("Titulky z videa sa rozbaľovali príliš dlho.")) from None
        except OSError as error:
            raise MediaError(T("Titulky sa z videa nepodarilo vybrať: %s") % error) from None
        if cancelled:
            raise Cancelled(T("Zrušené."))
        if code not in (0, 1) or not os.path.isfile(target) or os.path.islink(target):
            raise MediaError(T("Titulky sa z videa nepodarilo vybrať: %s") % (rsc_mkv.clean(" ".join(errors), 300) or T("mkvextract skončil s chybou %d") % code))
        if os.path.getsize(target) > MAX_SUBTITLE_BYTES:
            raise MediaError(T("Titulky z videa sú príliš veľké."))
        with open(target, "rb") as handle:
            data = handle.read(MAX_SUBTITLE_BYTES + 1)
        if len(data) > MAX_SUBTITLE_BYTES:
            raise MediaError(T("Titulky z videa sú príliš veľké."))
        return data, ext
    finally:
        remove_workdir(work)


# ---------------------------------------------------------------- ASS/SSA → SRT

_ASS_TIME = re.compile(r"^\s*(\d{1,3}):(\d{1,2}):(\d{1,2})[.:](\d{1,3})\s*$")
_OVERRIDE = re.compile(r"\{[^{}]*\}")
_DRAWING = re.compile(r"\{[^{}]*\\p[1-9][^{}]*\}")


def _ass_seconds(text: str) -> float | None:
    match = _ASS_TIME.match(text)
    if not match:
        return None
    hours, minutes, seconds, fraction = match.groups()
    return int(hours) * 3600 + int(minutes) * 60 + int(seconds) + int(fraction) / (10 ** len(fraction))


def _srt_time(value: float) -> str:
    millis = max(0, int(round(value * 1000)))
    return f"{millis // 3600000:02d}:{millis // 60000 % 60:02d}:{millis // 1000 % 60:02d},{millis % 1000:03d}"


def ass_to_srt(data: bytes) -> str:
    """ASS/SSA → SRT (časy a text; štýly, polohy, efekty, komentáre a kreslenie sa zahodia). Chyba, keď tam nie je žiadny text."""
    try:
        text = data.decode("utf-8-sig")
    except UnicodeDecodeError:
        raise MediaError(T("Súbor nie je text v UTF-8.")) from None
    text = strip_controls(text)
    fields: list[str] | None = None
    in_events = False
    cues: list[tuple[float, float, str]] = []
    for raw in text.split("\n"):
        line = raw.strip()
        if line.startswith("["):
            in_events = line.lower() == "[events]"
            continue
        if not in_events:
            continue
        key, _, value = line.partition(":")
        key = key.strip().lower()
        if key == "format":
            fields = [f.strip().lower() for f in value.split(",")]
        elif key == "dialogue" and fields and "text" in fields and "start" in fields and "end" in fields:
            parts = [p for p in value.lstrip().split(",", len(fields) - 1)]
            if len(parts) != len(fields):
                continue
            row = dict(zip(fields, parts))
            start, end = _ass_seconds(row["start"]), _ass_seconds(row["end"])
            if start is None or end is None or end < start:
                continue
            body = row["text"]
            if _DRAWING.search(body):
                continue
            body = _OVERRIDE.sub("", body)
            body = body.replace("\\N", "\n").replace("\\n", "\n").replace("\\h", " ")
            body = "\n".join(" ".join(piece.split()) for piece in body.split("\n"))
            body = "\n".join(piece for piece in body.split("\n") if piece).replace("-->", "\u2192")
            if body and any(ch.isalpha() for ch in body):
                cues.append((start, end, body))
    if not cues:
        raise MediaError(T("Titulky neobsahujú žiadny text."))
    cues.sort(key=lambda cue: (cue[0], cue[1]))
    return "".join(f"{number}\n{_srt_time(start)} --> {_srt_time(end)}\n{body}\n\n" for number, (start, end, body) in enumerate(cues, 1))


# ---------------------------------------------------------------- text strán: odseky, značky strán

_BULLET = re.compile(r"^\s*(?:[-–—•*·▪●○◦]|\(?\d{1,3}[.)]|\(?[a-z][.)])\s+")
_SENTENCE_END = re.compile(r"[.!?:;…”\"')\]]$")
_SENTENCE = re.compile(r"(?<=[.!?…])\s+(?=[\"“„(\[]?[A-ZÀ-ÖØ-ÞĀ-ſ0-9])")


def _split_long(paragraph: str) -> list[str]:
    """Odsek dlhší ako PARAGRAPH_MAX sa rozdelí na vety do viacerých riadkov (každý najviac PARAGRAPH_MAX znakov, ak sa dá)."""
    if len(paragraph) <= PARAGRAPH_MAX:
        return [paragraph]
    pieces, current = [], ""
    for sentence in _SENTENCE.split(paragraph):
        while len(sentence) > PARAGRAPH_MAX:   # veta bez bodky: rozdelí sa na medzere
            cut = sentence.rfind(" ", 0, PARAGRAPH_MAX)
            cut = cut if cut > PARAGRAPH_MAX // 2 else PARAGRAPH_MAX
            if current:
                pieces.append(current)
                current = ""
            pieces.append(sentence[:cut].strip())
            sentence = sentence[cut:].strip()
        if current and len(current) + 1 + len(sentence) > PARAGRAPH_MAX:
            pieces.append(current)
            current = sentence
        else:
            current = (current + " " + sentence).strip()
    if current:
        pieces.append(current)
    return [p for p in pieces if p]


def paragraphs(page_text: str) -> list[str]:
    """Text jednej strany → odseky. Zalomené riadky sa spoja (rozdelené slovo s pomlčkou na konci riadka sa zlepí); nový odsek
    začína po prázdnom riadku, pred odrážkou či číslovaním a po riadku končiacom vetou, ktorý je kratší než bežný riadok."""
    result: list[str] = []
    for block in re.split(r"\n\s*\n", strip_controls(page_text).strip("\n")):
        lines = [" ".join(line.split()) for line in block.split("\n")]
        lines = [line for line in lines if line]
        if not lines:
            continue
        longest = max(len(line) for line in lines)
        current = lines[0]
        for previous, line in zip(lines, lines[1:]):
            new = bool(_BULLET.match(line)) or (bool(_SENTENCE_END.search(previous)) and len(previous) < 0.75 * longest)
            if new:
                result.append(current)
                current = line
            elif re.search(r"[^\W\d_]-$", current) and line[:1].islower():
                current = current[:-1] + line
            else:
                current += " " + line
        result.append(current)
    out: list[str] = []
    for paragraph in result:
        out.extend(_split_long(paragraph))
    return out


def pages_to_text(pages: list[str]) -> str:
    """Texty strán → jeden text: odseky oddelené prázdnym riadkom; pri viac stranách pred každou značka „--- N ---“ (číslo, bez
    slov, takže sa neprekladá a neprekáža žiadnemu jazyku). Chyba, keď nikde nie je text alebo je text príliš dlhý."""
    chunks: list[str] = []
    total = 0
    found = False
    for number, page in enumerate(pages, 1):
        lines = paragraphs(page)
        found = found or bool(lines)
        block = "\n\n".join(lines)
        if len(pages) > 1:
            block = f"--- {number} ---" + ("\n\n" + block if block else "")
        total += len(block.encode("utf-8")) + 2
        if total > MAX_TEXT_BYTES:
            raise MediaError(T("Text dokumentu je príliš dlhý."))
        chunks.append(block)
    if not found:
        raise MediaError(T("V dokumente sa nenašiel žiadny text."))
    return "\n\n".join(chunks) + "\n"


def split_pages(text: str) -> list[str]:
    """Súbor s textami strán od okna (macOS, Qt): strany oddelené znakom \\f (rovnako ako pdftotext)."""
    pages = text.split("\f")
    if len(pages) > 1 and not pages[-1].strip():
        pages.pop()
    return pages


# ---------------------------------------------------------------- PDF a obrázky: predvolený čítač (pypdf, pdftotext, tesseract)

def tesseract_tool() -> str | None:
    """tesseract z PATH (rovnako ako rozpoznanie textu v okne; RSYNCCOMMANDER_TESSERACT je len pre testy)."""
    forced = os.environ.get("RSYNCCOMMANDER_TESSERACT")
    if forced:
        return forced if os.path.isfile(forced) else None
    return rsc_pdf.which_safe("tesseract")


def ocr_languages(tool: str, source: str | None = None, ui: str | None = None) -> str:
    """Jazyky pre tesseract (najviac 4, len nainštalované): zdrojový jazyk, jazyk rozhrania, slovenčina, čeština, angličtina…"""
    try:
        listed = _run([tool, "--list-langs"], 20, None, 1 << 16).stdout.split()
    except MediaError:
        listed = []
    base = lambda code: OCR_LANGS.get((code or "").lower().partition("-")[0])   # noqa: E731
    wanted = [base(source), base(ui), "slk", "ces", "eng", "fra", "spa", "pol", "deu"]
    wanted = [w for w in wanted if w]
    chosen = [w for i, w in enumerate(wanted) if w in listed and w not in wanted[:i]]
    return "+".join(chosen[:4]) or "eng"


MAX_TIFF_IMAGES = 64
MAX_JPEG_PADDING = 64 << 10   # výplň 0xFF medzi značkami JPEG (spolu na celý súbor sa ráta po značkách; jedna výplň najviac toľko)


def _tiff_sizes(stream, head: bytes) -> list[tuple[int, int]] | None:
    """Všetky IFD klasického TIFF (cez odkaz na ďalší IFD, so strážou proti slučke a počtom); inak None."""
    import struct
    end = "<" if head[:2] == b"II" else ">"
    offset = struct.unpack(end + "I", head[4:8])[0]
    seen: set[int] = set()
    sizes: list[tuple[int, int]] = []
    while offset:
        if len(sizes) >= MAX_TIFF_IMAGES:
            raise MediaError(T("Obrázok je príliš veľký."))
        if offset in seen:
            return None
        seen.add(offset)
        stream.seek(offset)
        count = struct.unpack(end + "H", stream.read(2))[0]
        found: dict[int, int] = {}
        for _ in range(min(count, 512)):
            entry = stream.read(12)
            if len(entry) < 12:
                return None
            tag, kind = struct.unpack(end + "HH", entry[:4])
            if tag in (256, 257):
                # Dvojitý záznam šírky/výšky alebo iný počet hodnôt než 1: čítačky sa nezhodnú, ktorý platí → odmietnuť.
                if tag in found or struct.unpack(end + "I", entry[4:8])[0] != 1:
                    return None
                if kind == 3:
                    found[tag] = struct.unpack(end + "H", entry[8:10])[0]
                elif kind == 4:
                    found[tag] = struct.unpack(end + "I", entry[8:12])[0]
                else:
                    return None
        if 256 not in found or 257 not in found:
            return None
        sizes.append((found[256], found[257]))
        if count > 512:
            return None
        nxt = stream.read(4)
        if len(nxt) < 4:
            return None
        offset = struct.unpack(end + "I", nxt)[0]
    return sizes or None


def image_sizes(path: str) -> list[tuple[int, int]] | None:
    """Rozmery (šírka, výška) každého obrazu PNG, JPEG alebo TIFF (TIFF môže mať viac strán, tesseract číta všetky) z hlavičiek, bez
    dekódovania; None, keď to nie je jeden z týchto formátov, hlavička je poškodená alebo neobvyklá (BigTIFF, slučka, priveľa strán)."""
    import struct
    try:
        with open(path, "rb") as stream:
            head = stream.read(32)
            if head[:8] == b"\x89PNG\r\n\x1a\n" and head[12:16] == b"IHDR":
                return [struct.unpack(">II", head[16:24])]
            if head[:2] == b"\xff\xd8":
                stream.seek(2)
                for _ in range(2000):   # značky ide skúmať po jednej; hlavička bez rozmerov sa vzdá
                    marker = stream.read(1)
                    padding = 0
                    while marker == b"\xff":
                        padding += 1
                        if padding > MAX_JPEG_PADDING:
                            return None
                        marker = stream.read(1)
                    if not marker or marker[0] == 0:
                        return None
                    code = marker[0]
                    if code in (0xD8, 0x01) or 0xD0 <= code <= 0xD7:
                        continue
                    size = stream.read(2)
                    if len(size) < 2:
                        return None
                    length = struct.unpack(">H", size)[0]
                    if code in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                        body = stream.read(5)
                        if len(body) < 5:
                            return None
                        height, width = struct.unpack(">HH", body[1:5])
                        return [(width, height)]
                    if code == 0xDA:
                        return None
                    stream.seek(max(0, length - 2), 1)
                return None
            if head[:4] in (b"II*\x00", b"MM\x00*"):
                return _tiff_sizes(stream, head)
    except (OSError, struct.error):
        pass
    return None


def exif_orientation(path: str) -> int:
    """Orientácia EXIF (1 – 8) z hlavičky JPEG alebo prvého IFD TIFF; 1, keď chýba, súbor je iný alebo poškodený. Číta len
    ohraničený začiatok súboru (bez dekódovania obrazu)."""
    import struct

    def from_tiff(blob: bytes) -> int:
        if blob[:4] not in (b"II*\x00", b"MM\x00*"):
            return 1
        end = "<" if blob[:2] == b"II" else ">"
        offset = struct.unpack(end + "I", blob[4:8])[0]
        if offset + 2 > len(blob):
            return 1
        count = struct.unpack(end + "H", blob[offset:offset + 2])[0]
        for index in range(min(count, 512)):
            entry = blob[offset + 2 + index * 12:offset + 14 + index * 12]
            if len(entry) < 12:
                return 1
            tag, kind, number = struct.unpack(end + "HHI", entry[:8])
            if tag == 0x0112:
                value = struct.unpack(end + "H", entry[8:10])[0] if kind == 3 and number == 1 else 0
                return value if 1 <= value <= 8 else 1
        return 1
    try:
        with open(path, "rb") as stream:
            head = stream.read(8)
            if head[:4] in (b"II*\x00", b"MM\x00*"):
                stream.seek(0)
                return from_tiff(stream.read(1 << 16))   # IFD0 leží hneď za hlavičkou; ďalej sa nehľadá
            if head[:2] != b"\xff\xd8":
                return 1
            stream.seek(2)
            for _ in range(64):
                marker = stream.read(1)
                padding = 0
                while marker == b"\xff":
                    padding += 1
                    if padding > MAX_JPEG_PADDING:
                        return 1
                    marker = stream.read(1)
                if not marker or marker[0] in (0, 0xDA, 0xD9):
                    return 1
                if marker[0] in (0xD8, 0x01) or 0xD0 <= marker[0] <= 0xD7:
                    continue
                size = stream.read(2)
                if len(size) < 2:
                    return 1
                length = struct.unpack(">H", size)[0]
                if marker[0] == 0xE1:
                    body = stream.read(min(max(length - 2, 0), 1 << 16))
                    return from_tiff(body[6:]) if body[:6] == b"Exif\x00\x00" else 1
                stream.seek(max(0, length - 2), 1)
    except (OSError, struct.error):
        pass
    return 1


def needs_rotation(path: str) -> bool:
    """JPEG alebo jednostranový TIFF s orientáciou EXIF inou než 1: tesseract ju ignoruje, takže obrázok treba najprv otočiť."""
    ext = os.path.splitext(path)[1].lower()
    if ext not in (".jpg", ".jpeg", ".tif", ".tiff") or exif_orientation(path) == 1:
        return False
    if ext in (".tif", ".tiff"):
        try:
            return len(image_sizes(path) or []) == 1   # viacstranový TIFF: Qt číta len prvú stranu, tak ostane pri tesseracte
        except MediaError:
            return False
    return True


def rotated_copy(path: str, folder: str) -> str | None:
    """Otočenú podľa EXIF kópiu ako PNG v `folder` cez Pillow, ak je; inak None (volajúci pokračuje s pôvodným súborom)."""
    try:
        from PIL import Image, ImageOps   # type: ignore
        Image.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS
        with Image.open(path) as image:
            fixed = ImageOps.exif_transpose(image)
            target = os.path.join(folder, "rotated.png")
            fixed.convert("RGB").save(target, "PNG")
            return target
    except Exception:   # chýbajúci Pillow, poškodený súbor, priveľký obrázok: bez otočenia
        return None


def check_image_size(path: str) -> None:
    """Obrázok s neznámou hlavičkou, ktorýkoľvek jeho obraz nad MAX_IMAGE_PIXELS alebo súčet všetkých nad MAX_IMAGE_TOTAL_PIXELS sa
    odmietne ešte pred spustením tesseractu (kompresná bomba)."""
    sizes = image_sizes(path)
    if not sizes:
        raise MediaError(T("Formát „%s“ tu rozpoznávanie textu nečíta.") % os.path.splitext(path)[1].lower())
    if any(w * h > MAX_IMAGE_PIXELS for w, h in sizes) or sum(w * h for w, h in sizes) > MAX_IMAGE_TOTAL_PIXELS:
        raise MediaError(T("Obrázok má priveľa bodov (najviac %d miliónov).") % (MAX_IMAGE_PIXELS // 1_000_000))


def ocr_available() -> bool:
    return tesseract_tool() is not None


def _check_cancel(cancel: threading.Event | None) -> None:
    if cancel is not None and cancel.is_set():
        raise Cancelled(T("Zrušené."))


MAX_STDERR = 64 << 10
PIPE_GRACE = 1.0   # po skončení vedúceho procesu toľko sekúnd sa ešte čaká na koniec výstupu, potom sa zabije skupina


TOOL_MEMORY = 4 << 30   # RLIMIT_AS pre tesseract, pdftoppm a pdftotext (POSIX; macOS ho nevynucuje, Windows nemá)


def _limit_memory() -> None:
    try:
        import resource
        resource.setrlimit(resource.RLIMIT_AS, (TOOL_MEMORY, TOOL_MEMORY))
    except (ImportError, ValueError, OSError):
        pass


def _run(command: list[str], timeout: float, cancel: threading.Event | None, max_out: int = MAX_TEXT_BYTES * 2, memory: bool = False):
    """Spustí nástroj s OHRANIČENÝM výstupom: stdout sa číta po kúskoch a keď prekročí `max_out`, celá skupina procesov sa hneď
    zabije (hostilné PDF nemôže vyrobiť gigabajty textu v pamäti); stderr sa drží len do MAX_STDERR, zvyšok sa zahodí.
    Vracia CompletedProcess s textom; čas a zrušenie zabíjajú skupinu rovnako."""
    group = {} if ON_WINDOWS else {"start_new_session": True}
    try:
        process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **group, **NO_WINDOW,
                                   **({"preexec_fn": _limit_memory} if memory and not ON_WINDOWS else {}))
    except OSError as error:
        raise MediaError(T("Rozpoznanie textu zlyhalo: %s") % error) from None
    box: dict = {"out": bytearray(), "err": bytearray(), "over": False}

    def pump(stream, key: str, limit: int, fatal: bool) -> None:
        total = 0
        while True:
            chunk = stream.read(65536)
            if not chunk:
                return
            total += len(chunk)
            if total <= limit:
                box[key] += chunk
            elif fatal:
                box["over"] = True
                rsc_pdf._kill_group(process)
                return
    threads = [threading.Thread(target=pump, args=(process.stdout, "out", max_out, True), daemon=True),
               threading.Thread(target=pump, args=(process.stderr, "err", MAX_STDERR, False), daemon=True)]
    for thread in threads:
        thread.start()
    end = time.monotonic() + timeout
    left_at: float | None = None
    try:
        while True:
            alive = any(t.is_alive() for t in threads)
            gone = rsc_mkv._wait_exit(process, 0)   # skončil vedúci proces? (bez zberu: pid ostane obsadený, killpg je bezpečný)
            if gone and not alive:
                break
            if box["over"]:
                break
            if gone:   # vedúci skončil, no podproces drží rúru otvorenú: po krátkej výdrži sa zabije celá skupina, nečaká sa na časový limit
                left_at = left_at if left_at is not None else time.monotonic()
                if time.monotonic() - left_at > PIPE_GRACE:
                    rsc_pdf._kill_group(process)
                    break
            if cancel is not None and cancel.is_set():
                raise Cancelled(T("Zrušené."))
            if time.monotonic() > end:
                raise MediaError(T("Rozpoznanie textu trvalo príliš dlho."))
            time.sleep(0.05)
    finally:
        rsc_pdf._kill_group(process)
        process.wait()
        for thread in threads:
            thread.join(2)
        process.stdout.close()
        process.stderr.close()
    if box["over"]:
        raise MediaError(T("Text dokumentu je príliš dlhý."))
    return subprocess.CompletedProcess(command, process.returncode, bytes(box["out"]).decode("utf-8", "replace"),
                                       bytes(box["err"]).decode("utf-8", "replace"))


class Ocr:
    """Rozpoznanie textu tesseractom s celkovým časovým limitom na súbor."""

    def __init__(self, source: str | None, ui: str | None, cancel: threading.Event | None) -> None:
        self.tool = tesseract_tool()
        self.languages = ocr_languages(self.tool, source, ui) if self.tool else ""
        self.cancel = cancel
        self.deadline = time.monotonic() + OCR_TOTAL_TIMEOUT

    def image(self, path: str) -> str:
        remaining = self.deadline - time.monotonic()
        if remaining <= 0:
            raise MediaError(T("Rozpoznanie textu trvalo príliš dlho."))
        done = _run([self.tool, os.path.abspath(path), "stdout", "-l", self.languages], min(OCR_PAGE_TIMEOUT, remaining), self.cancel, MAX_TEXT_BYTES, memory=True)
        if done.returncode != 0:
            raise MediaError(T("Rozpoznanie textu zlyhalo: %s") % (done.stderr or "").strip()[-400:])
        return done.stdout.strip()


def _pdf_text_layer(path: str, cancel: threading.Event | None) -> list[str] | None:
    """Text strán z textovej vrstvy: poppler `pdftotext` (zabiteľný podproces s ohraničeným výstupom), inak pypdf – ten ale v
    SAMOSTATNOM podprocese s časovým limitom a (POSIX) stropom pamäte, nikdy v tomto procese. None, keď nie je ani jedno."""
    tool = rsc_pdf.which_safe("pdftotext")
    if tool is None:
        return _pypdf_text_layer(path, cancel)
    pages = _pdfinfo_pages(path, cancel)
    if pages is not None and pages > MAX_PAGES:
        raise MediaError(T("PDF má priveľa strán (najviac %d).") % MAX_PAGES)
    # -l: nikdy viac než MAX_PAGES + 1 strán (aj keď pdfinfo chýba); výstup je ohraničený v _run
    done = _run([tool, "-layout", "-f", "1", "-l", str(MAX_PAGES + 1), "--", os.path.abspath(path), "-"], TOOL_TIMEOUT, cancel, memory=True)
    if done.returncode != 0:
        raise MediaError(rsc_pdf._pdf_error_text(path))
    texts = split_pages(done.stdout)
    if len(texts) > MAX_PAGES:
        raise MediaError(T("PDF má priveľa strán (najviac %d).") % MAX_PAGES)
    return texts


def pypdf_child_command(path: str) -> list[str]:
    """Príkaz podprocesu, ktorý prečíta text PDF cez pypdf (`extract_pdf_main`). Zabalená appka (PyInstaller) sa spúšťa sama s
    `--rsc-extract-pdf` (rscc aj okno to vybavia na začiatku main); inak `python -I tento_súbor`, s cestou k pypdf od rodiča."""
    library = rsc_pdf.pdf_library()
    if getattr(sys, "frozen", False):
        return [sys.executable, "--rsc-extract-pdf", os.path.abspath(path)]
    libdir = os.path.dirname(os.path.dirname(os.path.abspath(library.__file__))) if library is not None and getattr(library, "__file__", None) else ""
    return [sys.executable, "-I", os.path.abspath(__file__), "--extract-pdf", os.path.abspath(path), libdir]


def _pypdf_text_layer(path: str, cancel: threading.Event | None) -> list[str] | None:
    if rsc_pdf.pdf_library() is None:
        return None
    done = _run(pypdf_child_command(path), TOOL_TIMEOUT, cancel, MAX_TEXT_BYTES * 2 + (MAX_PAGES + 2))
    if done.returncode == CHILD_TOO_MANY:
        raise MediaError(T("PDF má priveľa strán (najviac %d).") % MAX_PAGES)
    if done.returncode == CHILD_TOO_LONG:
        raise MediaError(T("Text dokumentu je príliš dlhý."))
    if done.returncode != 0:
        raise MediaError((done.stderr or "").strip()[-400:] or rsc_pdf._pdf_error_text(path))
    texts = split_pages(done.stdout)
    if len(texts) > MAX_PAGES:
        raise MediaError(T("PDF má priveľa strán (najviac %d).") % MAX_PAGES)
    return texts


CHILD_TOO_MANY, CHILD_TOO_LONG = 3, 4


def extract_pdf_main(path: str, libdir: str = "") -> int:
    """Podproces: text strán PDF cez pypdf na stdout, strany oddelené \\f. Strany sa idú jednou slučkou s vlastným počítadlom
    (nikdy sa neverí /Count): po MAX_PAGES + 1 stranách sa končí s kódom CHILD_TOO_MANY. Pamäť je ohraničená (RLIMIT_AS)."""
    if libdir and libdir not in sys.path:
        sys.path.append(libdir)
    try:
        import resource
        resource.setrlimit(resource.RLIMIT_AS, (PDF_CHILD_MEMORY, PDF_CHILD_MEMORY))
    except (ImportError, ValueError, OSError):
        pass   # Windows (bez limitu pamäte, drží ho len časový limit rodiča) a systémy, ktoré RLIMIT_AS nepoznajú
    try:
        reader = rsc_pdf._pypdf_reader(path)
        out = sys.stdout.buffer
        total = 0
        count = 0
        for page in reader.pages:
            count += 1
            if count > MAX_PAGES:
                return CHILD_TOO_MANY
            try:
                text = page.extract_text() or ""
            except Exception:  # noqa: BLE001 – poškodená strana: ostane prázdna (prípadne sa rozpozná)
                text = ""
            text = text.replace("\f", " ")
            chunk = text.encode("utf-8", "replace")
            total += len(chunk)
            if total > MAX_TEXT_BYTES * 2:
                return CHILD_TOO_LONG
            out.write(chunk + b"\f")
        out.flush()
        return 0
    except Exception as error:  # noqa: BLE001 – zamknuté či poškodené PDF: správa na stderr
        sys.stderr.write(str(error)[:400] + "\n")
        return 1


if __name__ == "__main__" and len(sys.argv) >= 3 and sys.argv[1] == "--extract-pdf":
    sys.exit(extract_pdf_main(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else ""))


def _pdfinfo_pages(path: str, cancel: threading.Event | None) -> int | None:
    """Počet strán cez poppler `pdfinfo` ešte pred čítaním textu; None, keď pdfinfo nie je alebo číslo nevypíše."""
    tool = rsc_pdf.which_safe("pdfinfo")
    if tool is None:
        return None
    try:
        done = _run([tool, "--", os.path.abspath(path)], 60, cancel, 1 << 16)
    except MediaError as error:
        if isinstance(error, Cancelled):
            raise
        return None
    match = re.search(r"(?m)^Pages:\s+(\d{1,9})\s*$", done.stdout)
    return int(match.group(1)) if done.returncode == 0 and match else None


def _render_page(path: str, number: int, folder: str, cancel: threading.Event | None) -> str | None:
    """Vykreslí stranu (od 1) pdftoppm do PNG v priečinku; None, keď sa nepodarilo."""
    tool = rsc_pdf.which_safe("pdftoppm")
    if tool is None:
        return None
    prefix = os.path.join(folder, f"p{number}")
    done = _run([tool, "-scale-to", RENDER_SIZE, "-f", str(number), "-l", str(number), "-png", "--", os.path.abspath(path), prefix],
                TOOL_TIMEOUT, cancel, memory=True)
    if done.returncode != 0:
        return None
    found = [n for n in os.listdir(folder) if n.startswith(f"p{number}-") and n.endswith(".png")]
    return os.path.join(folder, found[0]) if found else None


def document_pages(path: str, kind: str, cancel: threading.Event | None = None, source: str | None = None, ui: str | None = None,
                   progress: Callable[[str], None] | None = None) -> list[str]:
    """Text strán PDF (kind „pdf“) alebo text obrázka (kind „image“; jedna „strana“) predvoleným čítačom. Strany bez textu sa
    rozpoznajú tesseractom, ak je. MediaError s dôvodom, keď to nejde."""
    say = progress or (lambda _text: None)
    say(T("Čítam text dokumentu…"))
    if kind == "image":
        ext = os.path.splitext(path)[1].lower()
        if ext not in TESSERACT_IMAGES:
            raise MediaError(T("Formát „%s“ tu rozpoznávanie textu nečíta.") % ext)
        if os.path.getsize(path) > MAX_IMAGE_BYTES:
            raise MediaError(T("Obrázok je príliš veľký."))
        ocr = Ocr(source, ui, cancel)
        if not ocr.tool:
            raise MediaError(T("Dokument nemá textovú vrstvu a rozpoznanie textu tu nie je k dispozícii (treba tesseract, a pri PDF aj poppler-utils)."))
        check_image_size(path)
        say(T("Rozpoznávam text, strana %d z %d…") % (1, 1))
        if needs_rotation(path):   # tesseract ignoruje orientáciu EXIF; v okne to rieši čítač Qt, tu Pillow, ak je
            work = private_workdir(None)
            try:
                return [ocr.image(rotated_copy(path, work) or path)]
            finally:
                remove_workdir(work)
        return [ocr.image(path)]
    if os.path.getsize(path) > MAX_PDF_BYTES:
        raise MediaError(T("PDF je príliš veľké."))
    try:
        rsc_pdf.pdf_check_header(path)
        texts = _pdf_text_layer(path, cancel)
    except RuntimeError as error:
        if isinstance(error, MediaError):
            raise
        raise MediaError(str(error)) from None
    if texts is not None and len(texts) > MAX_PAGES:   # poistka pre každý čítač: nikdy viac než MAX_PAGES strán do rozpoznávania
        raise MediaError(T("PDF má priveľa strán (najviac %d).") % MAX_PAGES)
    missing = [i for i, text in enumerate(texts or []) if len(text.strip()) <= MIN_PAGE_TEXT] if texts is not None else None
    if texts is not None and not missing:
        return texts
    ocr = Ocr(source, ui, cancel)
    renderer = rsc_pdf.which_safe("pdftoppm")
    if not ocr.tool or not renderer or texts is None:
        if texts is not None and any(t.strip() for t in texts):
            return texts    # časť strán nemá text, no rozpoznať sa nedá: ostane, čo tam je
        raise MediaError(T("Dokument nemá textovú vrstvu a rozpoznanie textu tu nie je k dispozícii (treba tesseract, a pri PDF aj poppler-utils)."))
    work = private_workdir(None)
    try:
        for done_count, index in enumerate(missing, 1):
            _check_cancel(cancel)
            say(T("Rozpoznávam text, strana %d z %d…") % (done_count, len(missing)))
            png = _render_page(path, index + 1, work, cancel)
            if png is None:
                continue
            texts[index] = ocr.image(png)
            with contextlib.suppress(OSError):
                os.remove(png)
    finally:
        remove_workdir(work)
    return texts
