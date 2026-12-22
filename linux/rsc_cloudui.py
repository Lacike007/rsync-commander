"""Cloudové úložiská v okne (Linux, Windows): časti bez Qt, aby sa dali testovať samostatne (linux/cloud_selftest.py).

Okno (rsync_commander.py) používa:
- `get()` – jediný objekt `rsc_cloud.Cloud` pre appku (továreň `set_factory` sa v testoch nahradí falošným rclone);
- `display_text()` – názvy z cloudu sú nedôveryhodný text: bez riadiacich znakov, dlhé sa skrátia (vždy sa zobrazujú ako čistý text);
- `listing_entries()` – výpis z cloudu na položky panela;
- `existing_targets()` a `run_copy()` – kopírovanie položiek (nahranie aj stiahnutie) pre riadok v Prenosoch: priebeh, zrušenie,
  výsledok overenia („overené kontrolným súčtom“ / „overená len veľkosť“ / nezhoda ako chyba);
- `AnswerBridge` – otázky rclone pri prihlásení (z vlákna do okna a odpoveď späť);
- `Refusals` – vety, ktorými sa odmietne to, čo cloud zatiaľ nevie.
Tajomstvá (kľúče, heslá) tadiaľto neprechádzajú: idú priamo do `Cloud.add_*`."""
from __future__ import annotations

import datetime
import os
import queue
import contextlib
import threading
import time

import rsc_cloud as rc


def T(text: str) -> str:
    return text


human_size = lambda size: str(size)   # noqa: E731 – okno si nastaví vlastné formátovanie veľkosti

# Anglické znenia textov tohto modulu (okno ich pridá k svojim; preklady fr/es/cs/pl sú v l10n.json).
EN_TEXTS = {
    "overená len veľkosť – kontrolný súčet sa tu nedal spoľahlivo použiť":
        "only the size was verified – a checksum could not be reliably used here",
    "Cloud nie je v tomto okne nastavený.": "Cloud is not set up in this window.",
    "Presun do cloudu ani z cloudu zatiaľ nejde – skopírujte položky (F5) a pôvodné potom zmažte sami.":
        "Moving to or from the cloud does not work yet – copy the items (F5) and delete the originals yourself.",
    "Zrkadlenie a overenie priečinkov cloudu zatiaľ nejde. Skopírovanie sa samo overí kontrolným súčtom.":
        "Mirroring and verifying cloud folders does not work yet. A copy is verified by a checksum by itself.",
    "Medzi dvoma cloudovými úložiskami ani medzi cloudom a serverom sa zatiaľ prenášať nedá. Skopírujte položky najprv do tohto počítača.":
        "Transfers between two cloud storages, or between the cloud and a server, do not work yet. Copy the items to this computer first.",
    "Naplánované a uložené prenosy s cloudom zatiaľ nejdú.": "Scheduled and saved transfers with the cloud do not work yet.",
    "Táto funkcia pre súbory v cloude zatiaľ nejde (archívy, rýchle akcie, náhľad, úpravy, preklad). Skopírujte ich najprv do tohto počítača.":
        "This function does not work for cloud files yet (archives, quick actions, preview, editing, translation). Copy them to this computer first.",
    "Súbory v cloude sa neotvárajú priamo. Skopírujte ich do druhého panela (F5) a otvorte tam.":
        "Cloud files are not opened directly. Copy them to the other pane (F5) and open them there.",
    "Nahrávam": "Uploading", "Sťahujem": "Downloading",
    "Po skopírovaní sa súbory nezhodujú s originálom (kontrolný súčet).": "After copying, the files do not match the original (checksum).",
    "Skopírované, ale overenie sa nepodarilo.": "Copied, but the verification failed.",
    "overené kontrolným súčtom": "verified by checksum",
    "overená len veľkosť – táto služba kontrolné súčty neposkytuje": "only the size was verified – this service provides no checksums",
    "Zrušené – skopírované položky: %d z %d": "Cancelled – items copied: %d of %d",
    "Nepodarilo sa skopírovať: %s": "Could not copy: %s",
    "Skopírované: %d (%s)": "Copied: %d (%s)",
}

_BIDI = set("\u202a\u202b\u202c\u202d\u202e\u2066\u2067\u2068\u2069\u200e\u200f\u061c\u2028\u2029\u200b\ufeff")


def display_text(text, limit: int = 120) -> str:
    """Text z cloudu na zobrazenie: riadiace znaky a znaky meniace smer písma sa vynechajú, dlhý sa v strede skráti."""
    text = "".join(c for c in str(text) if not (ord(c) < 32 or ord(c) == 127 or 0x80 <= ord(c) <= 0x9F or c in _BIDI))
    if len(text) <= limit:
        return text
    head = (limit - 1) // 2
    return text[:head] + "…" + text[len(text) - (limit - 1 - head):]


# --- jediný objekt Cloud -------------------------------------------------------------------------------------------------

_factory = None
_instance = None
_lock = threading.Lock()


def set_factory(factory) -> None:
    """Továreň na `rsc_cloud.Cloud` (okno ju nastaví pri štarte; testy ju nahradia). Zahodí doterajší objekt."""
    global _factory, _instance
    with _lock:
        _factory, _instance = factory, None


def get() -> rc.Cloud:
    global _instance
    with _lock:
        if _instance is None:
            if _factory is None:
                raise rc.CloudError(T("Cloud nie je v tomto okne nastavený."))
            _instance = _factory()
        return _instance


def reset() -> None:
    global _instance
    with _lock:
        _instance = None
    _checked["time"] = 0.0


_checked = {"time": 0.0}


def ready() -> rc.Cloud:
    """Objekt Cloud, ak je rclone nájdený, dôveryhodný a dosť nový (kontrola sa po minúte zopakuje); inak CloudError s vetou pre
    používateľa. Môže chvíľu trvať (spúšťa `rclone version`): volať z vlákna, nie z okna."""
    cloud = get()
    if time.monotonic() - _checked["time"] > 60:
        cloud.check_version()
        _checked["time"] = time.monotonic()
    return cloud


def rclone_found() -> str | None:
    """Absolútna cesta k dôveryhodnému rclone pre Pomocné nástroje (alebo None)."""
    try:
        return get().resolve_rclone()
    except rc.CloudError:
        return None
    except Exception:  # noqa: BLE001
        return None


_refresh = {"done": False}


def refresh_storages_once(config_dir) -> None:
    """Na pozadí a raz za spustenie doplní zoznam úložísk pre ponuku, keď chýba alebo je starší než konfigurácia rclone. Bez
    konfigurácie sa nespustí nič (ani kľúčenka)."""
    if _refresh["done"] or not rc.storages_outdated(config_dir):
        return
    _refresh["done"] = True

    def work() -> None:
        with contextlib.suppress(Exception):
            get().refresh_storages()
    threading.Thread(target=work, daemon=True).start()


def status() -> dict:
    """Stav pre okno so zoznamom úložísk: {info (rclone), remotes, message}. Môže trvať (kľúčenka, rclone): volať z vlákna."""
    cloud = get()
    info = cloud.info()
    remotes: list = []
    message = ""
    if info["found"] and not info["too_old"]:
        try:
            if cloud.config_state() != "missing":
                remotes = cloud.remotes()
            else:
                cloud.remember_storages([])
        except rc.CloudError as problem:
            message = str(problem)
    return {"info": info, "remotes": remotes, "message": message}


# --- výpis ---------------------------------------------------------------------------------------------------------------

def parse_mtime(text) -> int | None:
    """ISO čas z rclone (2026-01-01T10:20:30.123456789Z alebo s posunom) na sekundy od epochy; None, keď sa nedá."""
    if not isinstance(text, str) or not text:
        return None
    value = text.strip()
    if value.endswith(("Z", "z")):
        value = value[:-1] + "+00:00"
    if "." in value:
        head, _, rest = value.partition(".")
        digits = ""
        while rest and rest[0].isdigit():
            digits, rest = digits + rest[0], rest[1:]
        value = head + "." + digits[:6].ljust(6, "0") + rest
    try:
        moment = datetime.datetime.fromisoformat(value)
    except ValueError:
        return None
    if moment.tzinfo is None:
        moment = moment.replace(tzinfo=datetime.timezone.utc)
    try:
        return int(moment.timestamp())
    except (OverflowError, OSError, ValueError):
        return None


def listing_entries(name: str, path: str, listing: dict) -> list[dict]:
    """Výpis `Cloud.list_dir` na [{name, path (adresa cloud://…), dir, size, mtime}]. Adresa sa skladá tu, nie z textu od cloudu."""
    result = []
    for item in listing.get("entries", []):
        try:
            address = rc.format_address(name, rc.join_path(path, item["name"]))
        except rc.CloudError:
            continue
        result.append({"name": item["name"], "path": address, "dir": bool(item["dir"]),
                       "size": None if item["dir"] or item["size"] < 0 else item["size"], "mtime": parse_mtime(item.get("mtime"))})
    return result


def parent_address(address: str) -> str | None:
    """Nadradený priečinok adresy cloud://MENO/a/b -> cloud://MENO/a; koreň úložiska nemá nadradený (None)."""
    name, path = rc.parse_address(address)
    if not path:
        return None
    return rc.format_address(name, path.rpartition("/")[0])


def child_address(address: str, child: str) -> str:
    name, path = rc.parse_address(address)
    return rc.format_address(name, rc.join_path(path, child))


def tab_title(address: str) -> str:
    try:
        name, path = rc.parse_address(address)
    except rc.CloudError:
        return display_text(address, 30)
    return display_text(path.rpartition("/")[2] or name, 40)


# --- odmietnutia -----------------------------------------------------------------------------------------------------------

class Refusals:
    """Vety pre to, čo cloud zatiaľ nevie. Nič sa nerobí potichu."""
    @staticmethod
    def move() -> str:
        return T("Presun do cloudu ani z cloudu zatiaľ nejde – skopírujte položky (F5) a pôvodné potom zmažte sami.")

    @staticmethod
    def mirror() -> str:
        return T("Zrkadlenie a overenie priečinkov cloudu zatiaľ nejde. Skopírovanie sa samo overí kontrolným súčtom.")

    @staticmethod
    def between() -> str:
        return T("Medzi dvoma cloudovými úložiskami ani medzi cloudom a serverom sa zatiaľ prenášať nedá. Skopírujte položky najprv do tohto počítača.")

    @staticmethod
    def scheduled() -> str:
        return T("Naplánované a uložené prenosy s cloudom zatiaľ nejdú.")

    @staticmethod
    def feature() -> str:
        return T("Táto funkcia pre súbory v cloude zatiaľ nejde (archívy, rýchle akcie, náhľad, úpravy, preklad). Skopírujte ich najprv do tohto počítača.")

    @staticmethod
    def open_file() -> str:
        return T("Súbory v cloude sa neotvárajú priamo. Skopírujte ich do druhého panela (F5) a otvorte tam.")


# --- kopírovanie ---------------------------------------------------------------------------------------------------------------

def existing_targets(cloud, direction: str, items: list[str], dest: str, name: str, cancel=None) -> list[str]:
    """Ktoré z položiek už v cieli existujú (podľa mena). `items`: pri „up“ miestne cesty, pri „down“ cesty v cloude;
    `dest`: pri „up“ priečinok v cloude, pri „down“ miestny priečinok. Volať vo vlákne (pýta sa cloudu)."""
    found = []
    for item in items:
        leaf = os.path.basename(item.rstrip("/\\")) if direction == "up" else item.rstrip("/").rpartition("/")[2]
        if not leaf:
            continue
        if direction == "up":
            try:
                target = rc.join_path(dest, leaf)
            except rc.CloudError:
                continue   # nepoužiteľné meno (napr. s „\\“): kopírovanie ho odmietne vlastnou vetou
            if cloud.stat(name, target, cancel) is not None:
                found.append(leaf)
        else:
            try:
                present = os.path.lexists(rc.local_child(dest, leaf))
            except rc.CloudError:
                present = False   # nebezpečné meno sa pri kopírovaní odmietne s vlastnou vetou
            if present:
                found.append(leaf)
    return found


def verify_summary(states: list[str]) -> tuple[str, str]:
    """Stavy overenia jednotlivých položiek na (stav, veta): verified | size_only | nothing | mismatch | error | none."""
    if not states:
        return "none", ""
    if "mismatch" in states:
        return "mismatch", T("Po skopírovaní sa súbory nezhodujú s originálom (kontrolný súčet).")
    if "error" in states:
        return "error", T("Skopírované, ale overenie sa nepodarilo.")
    real = [s for s in states if s != "nothing"]   # prázdny priečinok nemá čo overovať
    if not real:
        return "none", ""
    if all(s == "verified" for s in real):
        return "verified", T("overené kontrolným súčtom")
    return "size_only", T("overená len veľkosť – kontrolný súčet sa tu nedal spoľahlivo použiť")


def run_copy(cloud, direction: str, items: list[str], dest: str, name: str, overwrite: bool, report, cancel: threading.Event,
             verify: bool = True) -> dict:
    """Skopíruje položky jednu po druhej; `report(percent, note)` pre riadok v Prenosoch. Výsledok pre `start_media_task`:
    {ok, cancelled, paths, warnings, error, text, verify}. Zlyhanie jednej položky ostatné nezastaví, ale výsledok je chyba."""
    total = len(items)
    done_items, failed, states, moved_bytes = 0, [], [], 0
    verb = T("Nahrávam") if direction == "up" else T("Sťahujem")
    for index, item in enumerate(items):
        if cancel.is_set():
            break
        leaf = os.path.basename(item.rstrip("/\\")) if direction == "up" else item.rstrip("/").rpartition("/")[2]
        shown = display_text(leaf, 60)

        def progress(stats: dict, index=index, shown=shown) -> None:
            fraction = min(1.0, stats["bytes"] / stats["total"]) if stats.get("total") else 0.0
            percent = min(99, int((index + fraction) * 100 / total))
            speed = stats.get("speed") or 0
            note = f"{verb}: {shown} – {human_size(stats['bytes'])}" + (f" / {human_size(stats['total'])}" if stats.get("total") else "")
            if stats.get("total"):
                note += f" ({int(fraction * 100)} %)"
            if speed:
                note += f" · {human_size(int(speed))}/s"
            report(percent, note)
        report(int(index * 100 / total), f"{verb}: {shown}")
        try:
            if direction == "up":
                result = cloud.copy("up", item, name, dest, overwrite=overwrite, verify=verify, on_progress=progress, cancel=cancel)
            else:
                result = cloud.copy("down", dest, name, item, overwrite=overwrite, verify=verify, on_progress=progress, cancel=cancel)
        except rc.Cancelled:
            break
        except rc.CloudError as problem:
            failed.append(f"{shown}: {display_text(problem, 300)}")
            continue
        done_items += 1
        moved_bytes += result.get("bytes", 0)
        if result.get("verify"):
            states.append(result["verify"]["state"])
    cancelled = cancel.is_set() and done_items + len(failed) < total
    state, sentence = verify_summary(states)
    base = {"paths": [], "warnings": [], "verify": state}
    if cancelled:
        return {**base, "ok": False, "cancelled": True, "error": "", "text": T("Zrušené – skopírované položky: %d z %d") % (done_items, total)}
    if failed:
        return {**base, "ok": False, "cancelled": False, "error": "\n".join(failed[:5]),
                "text": T("Nepodarilo sa skopírovať: %s") % "; ".join(failed[:3])}
    if state in ("mismatch", "error"):
        return {**base, "ok": False, "cancelled": False, "error": sentence, "text": sentence}
    text = T("Skopírované: %d (%s)") % (done_items, human_size(moved_bytes)) + ((" · " + sentence) if sentence else "")
    return {**base, "ok": True, "cancelled": False, "error": "", "text": text}


# --- otázky pri prihlásení ----------------------------------------------------------------------------------------------------

class AnswerBridge:
    """Pri prihlásení do OneDrivu atď. sa rclone pýta (napr. ktorý disk). Vlákno s prihlásením zavolá `ask(question)`: otázka
    sa ohlási oknu cez `emit` a vlákno čaká, kým okno nezavolá `answer(hodnota)` (alebo `cancel`). Vráti None pri zrušení."""

    def __init__(self, emit, cancel: threading.Event) -> None:
        self.emit = emit
        self.cancel = cancel
        self._box: queue.Queue = queue.Queue()

    def ask(self, question: dict):
        self.emit(question)
        while not self.cancel.is_set():
            try:
                return self._box.get(timeout=0.1)
            except queue.Empty:
                continue
        return None

    def answer(self, value) -> None:
        self._box.put(value)
