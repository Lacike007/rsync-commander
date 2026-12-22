"""Presun do Koša v samostatnom procese (okno Qt na Linuxe a Windowse).

PySide6 pri QFile.moveToTrash drží zámok interpretra (GIL), takže ani samostatné vlákno nepomôže: kým sa presúva veľký
priečinok, stojí celé okno. Appka preto spustí samu seba v skrytom režime (FLAG) a cestu po ceste mu ju pošle na vstup.

Protokol (riadky JSON): pomocník najprv pošle {"ready": true}; požiadavka {"path", "check", "expect"} dostane práve jednu
odpoveď {"ok", "changed"?, "error"?, "code"?}. Ďalšia sa posiela až po odpovedi: Zastaviť teda dokončí len rozrobenú položku a keď
appka skončí či spadne, vstup sa zavrie, pomocník dokončí najviac tú jednu a skončí. Pomocník neberie cesty z príkazového
riadka ani z prostredia, nevytvára okná, nesiaha na nastavenia a bez FLAG nerobí nič."""
from __future__ import annotations

import contextlib
import json
import os
import queue
import shutil
import stat
import subprocess
import sys
import threading

FLAG = "--rsc-trash-worker"
ON_WINDOWS = sys.platform == "win32"
NO_WINDOW: dict = {"creationflags": 0x08000000} if ON_WINDOWS else {}


def filesystem_type(folder: str) -> str:
    """Druh súborového systému priečinka ("vfat", "exfat", "msdos", "FAT32", "ext4", "apfs"…); "" = nezistil sa."""
    try:
        if ON_WINDOWS:
            import ctypes
            kernel32 = ctypes.windll.kernel32
            root, name = ctypes.create_unicode_buffer(32768), ctypes.create_unicode_buffer(64)
            if kernel32.GetVolumePathNameW(os.path.abspath(folder), root, len(root)) \
                    and kernel32.GetVolumeInformationW(root.value, None, 0, None, None, None, name, len(name)):
                return name.value
        elif sys.platform == "darwin":
            import ctypes
            libc = ctypes.CDLL(None)
            call = getattr(libc, "statfs$INODE64", None) or libc.statfs
            info = ctypes.create_string_buffer(4096)
            if call(os.fsencode(folder), info) == 0:
                return info.raw[72:88].split(b"\0")[0].decode("ascii", "replace")   # f_fstypename
        else:
            device = os.stat(folder).st_dev
            number = f"{os.major(device)}:{os.minor(device)}"
            with open("/proc/self/mountinfo", "rb") as table:
                for line in table:
                    fields = line.split()
                    if len(fields) > 6 and fields[2].decode() == number and b"-" in fields[6:]:
                        return fields[fields.index(b"-", 6) + 1].decode("ascii", "replace")
    except (OSError, ValueError, AttributeError, IndexError):
        pass
    return ""


def unstable_inodes(folder: str) -> bool:
    """FAT, exFAT a FUSE: prázdny súbor tam nemá stále číslo (inode). Neznámy systém sa za taký nepovažuje."""
    kind = filesystem_type(folder).lower()
    return kind in ("vfat", "msdos", "exfat", "fat", "fat32") or kind.startswith(("fuse", "macfuse", "osxfuse"))


def item_identity(path: str, parents: dict | None = None) -> tuple | None:
    """Zariadenie, číslo položky a druh bez sledovania odkazov (aj spojení Windows) a za nimi zariadenie a číslo
    nadradeného priečinka; None = položka tam nie je. `parents`: pamäť priečinkov pri veľa položkách."""
    try:
        info = os.lstat(path)
        folder = os.path.dirname(os.path.abspath(path))
        parent = parents.get(folder) if parents is not None else None
        if parent is None:
            found = os.stat(folder)
            parent = (found.st_dev, found.st_ino)
            if parents is not None:
                parents[folder] = parent
    except (OSError, ValueError):
        return None
    # Posledný údaj: prázdny súbor na systéme, kde jeho číslo nie je stále (len vtedy smie same_identity číslo prehliadnuť).
    empty = stat.S_ISREG(info.st_mode) and info.st_size == 0 and unstable_inodes(folder)
    return (info.st_dev, info.st_ino, stat.S_IFMT(info.st_mode), getattr(info, "st_reparse_tag", 0), *parent, empty)


def same_identity(approved: tuple | None, now: tuple) -> bool:
    """Je to stále to, čo sa schválilo? Prázdne súbory nemajú na FAT/exFAT a diskoch cez FUSE stále číslo (inode),
    preto pri nich (a len tam) iné číslo v tom istom priečinku nevadí."""
    if approved is None:
        return False
    return approved == now or (approved[6] and now[6] and approved[0] == now[0] and approved[4:6] == now[4:6])


@contextlib.contextmanager
def com_apartment():
    """Windows: Kôš ide cez COM (IFileOperation), vlákno či proces s mazaním si ho preto pripraví ako STA a po sebe uvoľní."""
    result = -1
    if ON_WINDOWS:
        try:
            import ctypes
            result = ctypes.windll.ole32.CoInitializeEx(None, 0x2 | 0x4)   # APARTMENTTHREADED | DISABLE_OLE1DDE
        except (OSError, AttributeError):
            pass
    try:
        yield
    finally:
        if result >= 0:
            ctypes.windll.ole32.CoUninitialize()


# MARK: - Mená, ktoré Qt neprenesie

def qt_safe(path: str) -> bool:
    """Prejde cesta cez str → QString → str bez zmeny? PySide potichu zahodí osamelé náhradné znaky (mená mimo UTF-8, ktoré
    Python drží ako U+DC80–DCFF), a z „report\\udcff.txt“ by sa stal iný, existujúci „report.txt“. Takú cestu Qt nikdy
    nedostane. Pri inom kódovaní súborového systému ako UTF-8 by Qt zapísalo iné bajty, aj to je nie."""
    if path[:1] in ("\ufeff", "\ufffe"):
        return False   # začiatok mena, ktorý Qt berie ako značku poradia bajtov (zahodí ju alebo prehodí bajty)
    try:
        data = path.encode("utf-8")
    except UnicodeEncodeError:
        return False
    return ON_WINDOWS or os.fsencode(path) == data


class Unsafe(OSError):
    """Takéto meno sa do Koša presunúť nedá. code: "windows" alebo "no-gio" (text prekladá appka)."""

    def __init__(self, code: str) -> None:
        super().__init__(code)
        self.code = code


def to_trash(path: str, qt_trash) -> bool:
    """Jediná cesta k presunu do Koša (pomocník aj appka). `qt_trash(cesta)` dostane len meno, ktoré Qt neskomolí; iné
    presunie na Linuxe „gio trash“ s menom v bajtoch a úspech platí, len keď položka naozaj zmizla."""
    if qt_safe(path):
        return qt_trash(path)
    if ON_WINDOWS:
        raise Unsafe("windows")
    gio = shutil.which("gio")
    if not gio:
        raise Unsafe("no-gio")
    full = os.path.abspath(path)
    done = subprocess.run([os.fsencode(gio), b"trash", os.fsencode(full)], stdin=subprocess.DEVNULL,  # console-ok: not on Windows (gio)
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    return done.returncode == 0 and not os.path.lexists(full)


# MARK: - Pomocník

def serve(incoming, outgoing, trash) -> None:
    """Obslúži požiadavky zo vstupu (binárne prúdy). `trash(cesta) -> bool` je samotný presun."""
    def say(answer: dict) -> bool:
        try:
            outgoing.write(json.dumps(answer).encode("ascii") + b"\n")
            outgoing.flush()
        except (OSError, ValueError):
            with contextlib.suppress(OSError, ValueError):
                outgoing.close()   # appka už nepočúva; nech sa pri skončení nič nedopisuje
            return False
        return True
    if not say({"ready": True}):
        return
    for line in incoming:
        try:
            request = json.loads(line)
            path, check, expect = request["path"], bool(request["check"]), request.get("expect")
            if check:
                now = item_identity(path)
                if now is None or not same_identity(tuple(expect) if expect else None, now):
                    if not say({"ok": False, "changed": True}):
                        return
                    continue
            answer = {"ok": bool(to_trash(path, trash))}
        except Unsafe as error:
            answer = {"ok": False, "code": error.code}
        except Exception as error:  # noqa: BLE001 – chyba jednej položky sa ohlási, pomocník beží ďalej
            answer = {"ok": False, "error": str(error)}
        if not say(answer):
            return


def _standard_streams():
    """Vstup a výstup priamo z popisovačov procesu: zabalená appka bez konzoly má na Windowse sys.stdin aj sys.stdout None."""
    if ON_WINDOWS:
        import ctypes
        import msvcrt
        get = ctypes.windll.kernel32.GetStdHandle
        get.restype = ctypes.c_void_p
        handles = [get(-10), get(-11)]
        if any(h in (None, 0, ctypes.c_void_p(-1).value) for h in handles):
            raise OSError("no standard handles")
        incoming = msvcrt.open_osfhandle(handles[0], os.O_RDONLY)
        outgoing = msvcrt.open_osfhandle(handles[1], 0)
        msvcrt.setmode(incoming, os.O_BINARY)
        msvcrt.setmode(outgoing, os.O_BINARY)
    else:
        incoming, outgoing = 0, os.dup(1)
        silent = os.open(os.devnull, os.O_WRONLY)
        os.dup2(silent, 1)   # nič iné (výpisy knižníc) sa do odpovedí nezamieša
    return open(incoming, "rb", closefd=False), open(outgoing, "wb", closefd=False)


def worker_main() -> int:
    # Nič nesmie vyletieť von: zabalená appka bez konzoly by pri neošetrenej chybe ukázala okno a ostala visieť.
    try:
        incoming, outgoing = _standard_streams()
        from PySide6.QtCore import QCoreApplication, QFile
        application = QCoreApplication.instance() or QCoreApplication(sys.argv[:1])  # noqa: F841 – bez okien
        with com_apartment():
            # Tá istá funkcia Qt ako v appke: čo by sa do Koša nezmestilo, odmietne, nikdy nezmaže natrvalo.
            serve(incoming, outgoing, QFile.moveToTrash)
    except Exception:  # noqa: BLE001 – appka uvidí koniec výstupu
        return 2
    return 0


# MARK: - Appka

class Unavailable(Exception):
    """Pomocník sa nespustil; nič sa mu neposlalo."""


class Died(Exception):
    """Pomocník skončil. sent: dostal práve túto položku, takže jej výsledok nie je istý."""

    def __init__(self, sent: bool) -> None:
        super().__init__()
        self.sent = sent


def command() -> list[str]:
    if getattr(sys, "frozen", False):
        return [sys.executable, FLAG]
    options = (["-I"] if sys.flags.isolated else []) + (["-B"] if sys.dont_write_bytecode else [])
    return [sys.executable, *options, os.path.abspath(__file__), FLAG]


class Helper:
    """Spustený pomocník; používa ho jedno vlákno mazania."""

    def __init__(self, program: list[str], ready_timeout: float = 20.0) -> None:
        try:
            self.process = subprocess.Popen(program, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                            stderr=subprocess.DEVNULL, **NO_WINDOW)
        except (OSError, ValueError) as error:
            raise Unavailable(str(error)) from error
        self.answers: queue.Queue = queue.Queue()
        threading.Thread(target=self._read, daemon=True).start()
        try:
            first = self.answers.get(timeout=ready_timeout)
        except queue.Empty:
            first = None
        if not first or first.get("ready") is not True:
            self.process.kill()   # ešte nič nedostal, ukončiť ho je bezpečné
            self.close()
            raise Unavailable("no answer")

    def _read(self) -> None:
        try:
            for line in self.process.stdout:
                try:
                    answer = json.loads(line)
                except ValueError:
                    continue
                if isinstance(answer, dict):
                    self.answers.put(answer)
        finally:
            self.answers.put(None)

    def trash(self, path: str, check: bool, expect: tuple | None) -> dict:
        try:
            self.process.stdin.write(json.dumps({"path": path, "check": check, "expect": expect}).encode("ascii") + b"\n")
            self.process.stdin.flush()
        except (OSError, ValueError) as error:
            raise Died(sent=False) from error
        answer = self.answers.get()
        if answer is None:
            raise Died(sent=True)
        return answer

    def close(self) -> None:
        """Zavrie vstup: pomocník dokončí, čo má rozrobené, a skončí sám (nikdy sa nezabíja uprostred presunu)."""
        with contextlib.suppress(OSError, ValueError):
            self.process.stdin.close()
        threading.Thread(target=self.process.wait, daemon=True).start()


if __name__ == "__main__":
    sys.exit(worker_main() if sys.argv[1:] == [FLAG] else 2)
