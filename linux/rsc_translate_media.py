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

import rsc_mkv
import rsc_pdf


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
    "Na preklad titulkov z filmu treba MKVToolNix (mkvmerge a mkvextract).": "Translating subtitles from a film needs MKVToolNix (mkvmerge and mkvextract).",
    "Vyberte stopu s titulkami.": "Choose a subtitle track.",
    "Stopa %d v súbore nie je.": "Track %d is not in the file.",
    "Stopa %d nie je textová, preto sa nedá preložiť.": "Track %d is not a text track, so it cannot be translated.",
    "Titulky sa z filmu nepodarilo vybrať: %s": "The subtitles could not be taken from the film: %s",
    "Titulky z filmu sú príliš veľké.": "The subtitles from the film are too large.",
    "Titulky neobsahujú žiadny text.": "The subtitles contain no text.",
    "Z ASS/SSA sa prevzal len text a časy; štýly, polohy a efekty sa zahodili (výsledok je SRT).": "Only the text and timings were taken from ASS/SSA; styles, positions and effects were dropped (the result is SRT).",
    "Rozbaľujem titulky z filmu…": "Extracting the subtitles from the film…",
    "Čítam text dokumentu…": "Reading the text of the document…",
    "Rozpoznávam text, strana %d z %d…": "Recognising text, page %d of %d…",
    "PDF je príliš veľké.": "The PDF is too large.",
    "PDF má priveľa strán (najviac %d).": "The PDF has too many pages (at most %d).",
    "Obrázok je príliš veľký.": "The image is too large.",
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


def private_workdir(state_folder: str | None) -> str:
    """Súkromný pracovný priečinok (0700) v priečinku stavov; bez neho v systémovom dočasnom. Volajúci ho zmaže."""
    base = state_folder if state_folder and os.path.isdir(state_folder) and not os.path.islink(state_folder) else None
    try:
        return tempfile.mkdtemp(prefix=".rsc-translate-work-", dir=base)
    except OSError as error:
        raise MediaError(T("Priečinok pre rozbalené titulky nie je bezpečný: %s") % (base or tempfile.gettempdir())) from error


def remove_workdir(path: str) -> None:
    """Zmaže pracovný priečinok (len ak je to skutočný priečinok, nie odkaz)."""
    with contextlib.suppress(OSError):
        if stat.S_ISDIR(os.lstat(path).st_mode):
            shutil.rmtree(path, ignore_errors=True)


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
                rsc_mkv.extract_args(mkvextract, film, [(int(track["id"]), target)]), progress, cancel)
        except OSError as error:
            raise MediaError(T("Titulky sa z filmu nepodarilo vybrať: %s") % error) from None
        if cancelled:
            raise Cancelled(T("Zrušené."))
        if code not in (0, 1) or not os.path.isfile(target) or os.path.islink(target):
            raise MediaError(T("Titulky sa z filmu nepodarilo vybrať: %s") % (rsc_mkv.clean(" ".join(errors), 300) or T("mkvextract skončil s chybou %d") % code))
        if os.path.getsize(target) > MAX_SUBTITLE_BYTES:
            raise MediaError(T("Titulky z filmu sú príliš veľké."))
        with open(target, "rb") as handle:
            data = handle.read(MAX_SUBTITLE_BYTES + 1)
        if len(data) > MAX_SUBTITLE_BYTES:
            raise MediaError(T("Titulky z filmu sú príliš veľké."))
        return data, ext
    finally:
        remove_workdir(work)


# ---------------------------------------------------------------- ASS/SSA → SRT

_ASS_TIME = re.compile(r"^\s*(\d+):(\d{1,2}):(\d{1,2})[.:](\d{1,3})\s*$")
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


def ocr_available() -> bool:
    return tesseract_tool() is not None


def _check_cancel(cancel: threading.Event | None) -> None:
    if cancel is not None and cancel.is_set():
        raise Cancelled(T("Zrušené."))


MAX_STDERR = 64 << 10


def _run(command: list[str], timeout: float, cancel: threading.Event | None, max_out: int = MAX_TEXT_BYTES * 2):
    """Spustí nástroj s OHRANIČENÝM výstupom: stdout sa číta po kúskoch a keď prekročí `max_out`, celá skupina procesov sa hneď
    zabije (hostilné PDF nemôže vyrobiť gigabajty textu v pamäti); stderr sa drží len do MAX_STDERR, zvyšok sa zahodí.
    Vracia CompletedProcess s textom; čas a zrušenie zabíjajú skupinu rovnako."""
    group = {} if ON_WINDOWS else {"start_new_session": True}
    try:
        process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **group, **NO_WINDOW)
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
    try:
        while any(t.is_alive() for t in threads) or process.poll() is None:
            if box["over"]:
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
        done = _run([self.tool, os.path.abspath(path), "stdout", "-l", self.languages], min(OCR_PAGE_TIMEOUT, remaining), self.cancel, MAX_TEXT_BYTES)
        if done.returncode != 0:
            raise MediaError(T("Rozpoznanie textu zlyhalo: %s") % (done.stderr or "").strip()[-400:])
        return done.stdout.strip()


def _pdf_text_layer(path: str, cancel: threading.Event | None) -> list[str] | None:
    """Text strán z textovej vrstvy: pypdf, inak pdftotext; None, keď nie je ani jedno."""
    library = rsc_pdf.pdf_library()
    if library is not None:
        reader = rsc_pdf._pypdf_reader(path)   # zamknuté alebo poškodené PDF dá RuntimeError s radou
        count = len(reader.pages)
        if count > MAX_PAGES:
            raise MediaError(T("PDF má priveľa strán (najviac %d).") % MAX_PAGES)
        texts = []
        total = 0
        for page in reader.pages:
            _check_cancel(cancel)
            try:
                text = page.extract_text() or ""
            except Exception:  # noqa: BLE001 – poškodená strana: ostane prázdna (prípadne sa rozpozná)
                text = ""
            total += len(text.encode("utf-8", "replace"))
            if total > MAX_TEXT_BYTES * 2:   # priebežný súčet: obrovský text sa nezbiera do konca
                raise MediaError(T("Text dokumentu je príliš dlhý."))
            texts.append(text)
        return texts
    tool = rsc_pdf.which_safe("pdftotext")
    if tool is None:
        return None
    pages = _pdfinfo_pages(path, cancel)
    if pages is not None and pages > MAX_PAGES:
        raise MediaError(T("PDF má priveľa strán (najviac %d).") % MAX_PAGES)
    # -l: nikdy viac než MAX_PAGES + 1 strán (aj keď pdfinfo chýba); výstup je ohraničený v _run
    done = _run([tool, "-layout", "-f", "1", "-l", str(MAX_PAGES + 1), "--", os.path.abspath(path), "-"], TOOL_TIMEOUT, cancel)
    if done.returncode != 0:
        raise MediaError(rsc_pdf._pdf_error_text(path))
    texts = split_pages(done.stdout)
    if len(texts) > MAX_PAGES:
        raise MediaError(T("PDF má priveľa strán (najviac %d).") % MAX_PAGES)
    return texts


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
                TOOL_TIMEOUT, cancel)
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
        say(T("Rozpoznávam text, strana %d z %d…") % (1, 1))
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
