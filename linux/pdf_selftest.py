#!/usr/bin/env python3
"""Test nástrojov PDF (rsc_pdf.py) bez Qt: rozsahy strán, rozdelenie, výber strán, otočenie, zámok a odomknutie heslom (cez pypdf
aj cez qpdf), heslo nikdy v príkazovom riadku, zmenšenie (skutočný aj náhradný Ghostscript: prepínače, verzie, PostScript,
GS_* v prostredí, odkazy, miesto na disku), práva výsledkov, place_free bez pevných odkazov. Len dočasné súbory.
Čo vyžaduje pypdf alebo qpdf (alebo gs), sa pri ich nedostupnosti preskočí. Spúšťa scripts/test.sh.

    python3 linux/pdf_selftest.py
"""
from __future__ import annotations

import selftest_tmp  # noqa: F401 – prvý: vlastný dočasný priečinok, na konci sa zmaže
import errno
import os
import shutil
import subprocess
import sys
import tempfile
import threading  # noqa: F401
import time
import zlib  # noqa: F401
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_pdf as rc  # noqa: E402
from selftest_util import pid_gone  # noqa: E402

rc.DISK_FIGURE_RELIABLE = True   # testy miesta na disku podhadzujú vlastné údaje; na macOS je predvolene False (APFS: vyčistiteľné miesto)

WIN = rc.ON_WINDOWS
failed = 0
base = Path(tempfile.mkdtemp(prefix="rsc-pdf-"))


def check(ok: bool, what: str) -> None:
    global failed
    failed += 0 if ok else 1
    print(("ok    " if ok else "FAIL  ") + what)


def write_pdf(path, widths: list[int], extra: bytes = b"", objects: list[bytes] | None = None) -> None:
    """Najmenšie platné PDF: jedna strana na každú šírku (výška 50), bez obsahu."""
    parts = [b"<< /Type /Catalog /Pages 2 0 R >>",
             b"<< /Type /Pages /Count %d /Kids [%s] >>" % (len(widths), b" ".join(b"%d 0 R" % (3 + i) for i in range(len(widths))))]
    parts += [b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d 50] >>" % w for w in widths]
    parts += objects or []
    data, offsets = b"%PDF-1.4\n", []
    for number, body in enumerate(parts, 1):
        offsets.append(len(data))
        data += b"%d 0 obj\n" % number + body + b"\nendobj\n"
    xref = len(data)
    data += b"xref\n0 %d\n0000000000 65535 f \n" % (len(parts) + 1) + b"".join(b"%010d 00000 n \n" % o for o in offsets)
    data += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(parts) + 1, xref)
    Path(path).write_bytes(data)


def write_photo_pdf(path) -> None:
    """Jedna strana 400 × 400 bodov s fotkou 1500 × 1500 px (270 dpi) z náhodných bajtov: Ghostscript ju zmenší na 72 dpi."""
    image = os.urandom(1500 * 1500 * 3)
    stream = b"<< /Type /XObject /Subtype /Image /Width 1500 /Height 1500 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Length %d >>\nstream\n" % len(image) + image + b"\nendstream"
    content = b"q 400 0 0 400 0 0 cm /Im0 Do Q"
    objects = [stream, b"<< /Length %d >>\nstream\n" % len(content) + content + b"\nendstream"]
    # strana 3 sa prepíše: obsahuje zdroje; jednoduchšie je zložiť PDF priamo
    parts = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
             b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 400] /Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>"] + objects
    data, offsets = b"%PDF-1.4\n", []
    for number, body in enumerate(parts, 1):
        offsets.append(len(data))
        data += b"%d 0 obj\n" % number + body + b"\nendobj\n"
    xref = len(data)
    data += b"xref\n0 %d\n0000000000 65535 f \n" % (len(parts) + 1) + b"".join(b"%010d 00000 n \n" % o for o in offsets)
    data += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(parts) + 1, xref)
    Path(path).write_bytes(data)


# Nástroje PDF (rozdeliť, vybrať strany, otočiť, zamknúť, odomknúť, zmenšiť) – rovnaké ako PDFTools.swift na macOS.
# Raz cez pypdf v procese, raz cez qpdf (ak je); overuje sa vždy cez pypdf.
try:
    import pypdf as verify_pdf
except ImportError:
    verify_pdf = None


def pdf_tools_suite(label: str, work: Path) -> None:
    work.mkdir()
    source = work / "zmluva.pdf"
    write_pdf(source, [101 + i for i in range(5)])
    original = source.read_bytes()

    def widths(path) -> list[int]:
        return [round(float(page.mediabox.width)) for page in verify_pdf.PdfReader(str(path)).pages]

    def names() -> list[str]:
        return sorted(p.name for p in work.iterdir())
    leftovers = lambda: [n for n in names() if n.startswith(".rsc-pack-")]   # noqa: E731

    def fails(what: str, part: str, function, *args) -> None:
        try:
            function(*args)
        except Exception as error:  # noqa: BLE001
            check(part in str(error), f"{label}: {what}: {str(error)[:90]}")
        else:
            check(False, f"{label}: {what} má zlyhať")
    # Rozsahy strán: prísne.
    check(rc.pdf_parse_pages("1-3,7", 9) == [0, 1, 2, 6] and rc.pdf_parse_pages(" 2 , 4-5,2", 5) == [1, 3, 4], f"{label}: rozsah strán")
    for bad in ["", "  ", "0", "6", "3-2", "a", "1-", "-3", "1--3", "1,,2", "1-2-3", "1.5", "+1", "99999999999999999999", "١"]:
        fails(f"zlý rozsah „{bad}“", "", rc.pdf_parse_pages, bad, 5)
    # Rozdeliť
    made = rc.pdf_split([str(source)])
    inside = sorted(p.name for p in Path(made[0]).iterdir())
    check(Path(made[0]).name == "zmluva – strany" and inside == [f"zmluva 0{i}.pdf" for i in range(1, 6)], f"{label}: rozdelenie na strany {inside}")
    check(widths(Path(made[0]) / "zmluva 03.pdf") == [103], f"{label}: tretí súbor je tretia strana")
    again = rc.pdf_split([str(source)])
    check(Path(again[0]).name == "zmluva – strany 2" and (Path(made[0]) / "zmluva 01.pdf").exists(), f"{label}: existujúci priečinok sa nepoužije")
    for n in names():
        if n.startswith("zmluva – "):
            shutil.rmtree(work / n)
    # Vybrať strany
    made = rc.pdf_extract([str(source)], "1-2, 5")
    check(Path(made[0]).name == "zmluva (strany 1-2,5).pdf" and widths(made[0]) == [101, 102, 105], f"{label}: vybrať strany {widths(made[0])}")
    again = rc.pdf_extract([str(source)], "1-2,5")
    check(Path(again[0]).name == "zmluva (strany 1-2,5) 2.pdf", f"{label}: vybrať strany: meno sa neprepíše")
    fails("vybrať strany: strana mimo", "6", rc.pdf_extract, [str(source)], "2,6")
    fails("vybrať strany: opačný rozsah", "opačne", rc.pdf_extract, [str(source)], "4-2")
    check(not any("2,6" in n for n in names()) and not leftovers(), f"{label}: po chybe nič nezostalo")
    # Otočiť
    rotated = rc.pdf_rotate([str(source)], 90)
    rotation = lambda path: [int(page.get("/Rotate", 0) or 0) % 360 for page in verify_pdf.PdfReader(str(path)).pages]   # noqa: E731
    check(Path(rotated[0]).name == "zmluva (otočené).pdf" and rotation(rotated[0]) == [90] * 5 and widths(rotated[0]) == [101, 102, 103, 104, 105],
          f"{label}: otočenie všetkých strán o 90 °")
    part = rc.pdf_rotate([str(source)], 270, "2,4")
    check(rotation(part[0]) == [0, 270, 0, 270, 0] and Path(part[0]).name.endswith(" 2.pdf"), f"{label}: otočenie len strán 2 a 4 o 270 °")
    twice = rc.pdf_rotate(rotated, 180, "1")
    check(rotation(twice[0])[0] == 270, f"{label}: otočenie sa pripočíta k pôvodnému")
    fails("otočenie: zlý uhol", "90", rc.pdf_rotate, [str(source)], 45)
    fails("otočenie: zlé strany", "9", rc.pdf_rotate, [str(source)], 90, "9")
    # Zamknúť a odomknúť (heslo s medzerou, mriežkou a diakritikou)
    secret = "# tajné heslo á "
    fails("zamknutie: prázdne heslo", "prázdne", rc.pdf_lock, [str(source)], "")
    for bad_password in ("a\nb", "a\rb", "a\0b"):
        fails("zamknutie: heslo s riadkom alebo NUL", "nový riadok", rc.pdf_lock, [str(source)], bad_password)
        fails("odomknutie: heslo s riadkom alebo NUL", "nový riadok", rc.pdf_unlock, [str(source)], bad_password)
    # Cesta s novým riadkom nesmie vložiť argumenty qpdf (a ostáva obyčajným súborom).
    if not WIN:
        odd = work / "zl\nvec --password=x.pdf"
        shutil.copyfile(source, odd)
        oddly = rc.pdf_lock([str(odd)], "tajne")
        check(len(oddly) == 1 and verify_pdf.PdfReader(oddly[0]).is_encrypted and rc.pdf_unlock(oddly, "tajne") and len(rc.pdf_extract([str(odd)], "1")) == 1,
              f"{label}: cesta s novým riadkom sa spracuje ako obyčajný súbor")
    locked = rc.pdf_lock([str(source)], secret)
    reader = verify_pdf.PdfReader(locked[0])
    opens = bool(reader.decrypt(secret)) and len(reader.pages) == 5
    if not opens and shutil.which("qpdf"):   # staršie pypdf neotvorí heslo s diakritikou od qpdf (pozri pdf_unlock)
        answer = subprocess.run(["qpdf", "--password=" + secret, "--show-npages", locked[0]], capture_output=True, text=True)
        opens = answer.stdout.strip() == "5"
    check(Path(locked[0]).name == "zmluva (zamknuté).pdf" and verify_pdf.PdfReader(locked[0]).is_encrypted
          and not verify_pdf.PdfReader(locked[0]).decrypt("zle") and opens, f"{label}: zamknutie: súbor chce heslo")
    fails("zamknutie: už zamknuté", "zamknut", rc.pdf_lock, locked, "x")
    fails("rozdelenie zamknutého", "odomknite", rc.pdf_split, locked)
    fails("vybrať strany zo zamknutého", "odomknite", rc.pdf_extract, locked, "1")
    fails("odomknutie: zlé heslo", "heslo nesedí", rc.pdf_unlock, locked, "zle")
    fails("odomknutie: nezamknuté PDF", "nie je zamknuté", rc.pdf_unlock, [str(source)], "x")
    opened = rc.pdf_unlock(locked, secret)
    check(Path(opened[0]).name == "zmluva (zamknuté) (odomknuté).pdf" and not verify_pdf.PdfReader(opened[0]).is_encrypted
          and widths(opened[0]) == [101, 102, 103, 104, 105], f"{label}: odomknutie: PDF bez hesla s rovnakými stranami")
    check(not leftovers() and not [p for p in Path(tempfile.gettempdir()).glob("rsc-pw-*")], f"{label}: po práci s heslom nezostal pracovný ani súbor s heslom")
    check(source.read_bytes() == original, f"{label}: originál ostal nezmenený")
    junk = work / "zly.pdf"
    junk.write_text("toto nie je pdf")
    fails("súbor, čo nie je PDF", "nedá otvoriť", rc.pdf_split, [str(junk)])
    # Heslo začínajúce „-“ a s medzerami na okraji (qpdf od 11.7 cez pomenované voľby, staršie ho odmietnu).
    if rc.pdf_library() is None and rc.which_safe("qpdf") and rc.qpdf_version() < (11, 7):
        fails("zamknutie: heslo začínajúce pomlčkou so starým qpdf", "pomlčkou", rc.pdf_lock, [str(source)], "-tajne")
    else:
        odd_password = " -tajne heslo "
        dashed = rc.pdf_lock([str(source)], odd_password)
        check(bool(verify_pdf.PdfReader(dashed[0]).decrypt(odd_password)) and not leftovers(), f"{label}: heslo začínajúce pomlčkou a s medzerami")
        check(rc.pdf_unlock(dashed, odd_password) and True, f"{label}: odomknutie hesla začínajúceho pomlčkou")
    # Práva: výsledok z privátneho originálu nie je otvorenejší (inak ako originál 0644 a priečinok 0755).
    if not WIN:
        os.chmod(source, 0o600)
        modes = [rc.pdf_extract([str(source)], "3")[0], rc.pdf_rotate([str(source)], 90, "1")[0], rc.pdf_lock([str(source)], "x")[0]]
        split_dir = rc.pdf_split([str(source)])[0]
        modes += [str(p) for p in Path(split_dir).iterdir()]
        check(all(os.stat(m).st_mode & 0o777 == 0o600 for m in modes) and os.stat(split_dir).st_mode & 0o777 == 0o700,
              f"{label}: výsledky z originálu 0600 sú 0600 (priečinok 0700): {[oct(os.stat(m).st_mode & 0o777) for m in modes[:3]]}")
        os.chmod(source, 0o644)
        pub = rc.pdf_extract([str(source)], "4")[0]
        pub_dir = rc.pdf_split([str(source)])[0]
        check(os.stat(pub).st_mode & 0o777 == 0o644 and os.stat(pub_dir).st_mode & 0o777 == 0o755, f"{label}: z originálu 0644 vzniká 0644 (priečinok 0755)")


def fails(what: str, part: str, function, *args) -> None:
    try:
        function(*args)
    except Exception as error:  # noqa: BLE001
        check(part in str(error), f"{what}: {str(error)[:90]}")
    else:
        check(False, f"{what} má zlyhať")


def pdf_password_not_in_command_line() -> None:
    """Heslo sa nesmie objaviť v argumentoch žiadneho spusteného programu (v ps by bolo vidno)."""
    if not rc.which_safe("qpdf"):
        return
    seen: list[list[str]] = []
    real_run = rc.subprocess.run

    def spy(command, *a, **k):
        seen.append(list(command))
        return real_run(command, *a, **k)
    rc.subprocess.run = spy
    dirs: list = []
    real_mkdtemp = rc.tempfile.mkdtemp

    def spy_mkdtemp(*a, **k):
        made = real_mkdtemp(*a, **k)
        if k.get("prefix") == "rsc-pw-":
            dirs.append(made)
        return made
    rc.tempfile.mkdtemp = spy_mkdtemp
    try:
        locked = rc.pdf_lock([str(base / "pdf-qpdf" / "zmluva.pdf")], "tajneHesloXYZ")
        rc.pdf_unlock(locked, "tajneHesloXYZ")
        odd = base / "pdf-qpdf" / "a\nb.pdf"
        shutil.copyfile(base / "pdf-qpdf" / "zmluva.pdf", odd)
        rc.pdf_lock([str(odd)], "tajneHesloXYZ")
    finally:
        rc.subprocess.run = real_run
        rc.tempfile.mkdtemp = real_mkdtemp
    pdf_folder = str(base / "pdf-qpdf")
    check(len(dirs) >= 3 and all(os.path.dirname(d) == tempfile.gettempdir() and not d.startswith(pdf_folder) and not os.path.exists(d) for d in dirs),
          f"PDF: súbor s heslom vzniká v súkromnom priečinku v systémovom /tmp (nie vedľa PDF) a po behu zmizne {dirs[:1]}")
    check(seen and not any("tajneHesloXYZ" in part for command in seen for part in command), "PDF: qpdf dostane heslo len zo súboru, nie z príkazového riadku")


if verify_pdf is None or not rc.pdf_tool_available():
    print("      (nástroje PDF: chýba pypdf alebo qpdf, preskočené)")
else:
    pdf_tools_suite("PDF cez " + ("pypdf" if rc.pdf_library() else "qpdf"), base / "pdf-main")
    if rc.pdf_library() and rc.which_safe("qpdf"):
        real_library = rc.pdf_library
        rc.pdf_library = lambda: None
        try:
            pdf_tools_suite("PDF cez qpdf", base / "pdf-qpdf")
            pdf_password_not_in_command_line()
        finally:
            rc.pdf_library = real_library
    else:
        print("      (PDF cez qpdf: qpdf alebo pypdf tu nie je, preskočené)")
    # Zmenšiť: skutočný Ghostscript, ak je; náhradný na kontrolu prepínačov, chýb a väčšieho výsledku.
    shrink = base / "pdf-gs"
    shrink.mkdir()
    # Fotka 1500 × 1500 px na strane 400 × 400 bodov (270 dpi): Ghostscript ju zmenší na 72 dpi.
    big = shrink / "foto.pdf"
    write_photo_pdf(big)
    real_gs = rc.ghostscript_tool()
    if real_gs and rc.ghostscript_version(real_gs) < rc.ghostscript_minimum(real_gs):
        # Napr. Ubuntu 24.04 (10.02.1): starý gs sa odmietne, skutočné zmenšenie sa tu nedá vyskúšať.
        fails(f"PDF: starý Ghostscript {real_gs} sa odmietne", "príliš starý", rc.pdf_compress, [str(big)], "small")
        print("      (Ghostscript tu je starší než povolené minimum: skutočné zmenšenie sa preskočilo)")
    elif real_gs:
        small = rc.pdf_compress([str(big)], "small")
        check(Path(small[0]).name == "foto (zmenšené).pdf" and 0 < Path(small[0]).stat().st_size < big.stat().st_size and len(verify_pdf.PdfReader(small[0]).pages) == 1,
              f"PDF: zmenšenie cez {real_gs}: {big.stat().st_size} → {Path(small[0]).stat().st_size}")
        check(Path(rc.pdf_compress([str(big)], "small")[0]).name == "foto (zmenšené) 2.pdf", "PDF: zmenšenie: meno sa neprepíše")
        if not WIN:
            # „%d“ v mene priečinka sa nesmie vziať za formát výstupu gs; práva výsledku ako originál.
            percent = shrink / "faktúry %d a %s"
            percent.mkdir()
            shutil.copy(big, percent / "foto %d.pdf")
            os.chmod(percent / "foto %d.pdf", 0o600)
            made_percent = rc.pdf_compress([str(percent / "foto %d.pdf")], "small")
            check(Path(made_percent[0]).parent == percent and Path(made_percent[0]).name == "foto %d (zmenšené).pdf"
                  and os.stat(made_percent[0]).st_mode & 0o777 == 0o600 and len(verify_pdf.PdfReader(made_percent[0]).pages) == 1,
                  f"PDF: „%d“ v mene priečinka funguje so skutočným gs, výsledok 0600 {made_percent}")
    else:
        print("      (Ghostscript tu nie je: skutočné zmenšenie sa preskočilo)")
    if not WIN:
        fake = shrink / "gs"
        fake.write_text("#!/bin/sh\ncase \"$1\" in --version) echo 10.04.0; exit 0;; esac\nprintf '%s\n' \"$@\" > '" + str(shrink) + "/gsargs.txt'\npwd > '" + str(shrink) + "/gspwd.txt'\nenv > '" + str(shrink) + "/gsenv.txt'\nfor a; do case \"$a\" in -sOutputFile=*) out=\"${a#-sOutputFile=}\";; esac; done\n"
                        "case \"$RSC_FAKE_FAIL\" in 1) echo 'Error: boom' >&2; exit 1;; esac\ndd if=/dev/zero of=\"$out\" bs=1k count=900 2>/dev/null\n")
        fake.chmod(0o755)
        os.environ["RSC_GS"] = str(fake)
        try:
            tiny = shrink / "mala.pdf"
            write_pdf(tiny, [50])
            for quality, setting in (("medium", "/ebook"), ("print", "/printer"), ("small", "/screen")):
                try:
                    rc.pdf_compress([str(tiny)], quality)
                    check(False, "PDF: väčší výsledok sa nezapíše")
                except RuntimeError as error:
                    arguments = (shrink / "gsargs.txt").read_text()
                    check("nezmenšilo" in str(error) and f"-dPDFSETTINGS={setting}" in arguments and "-dSAFER" in arguments and "-sDEVICE=pdfwrite" in arguments,
                          f"PDF: zmenšenie {quality}: prepínače gs a väčší výsledok sa nezapíše")
            shutil.copy(big, shrink / "fail.pdf")
            os.environ["RSC_FAKE_FAIL"] = "1"
            try:
                rc.pdf_compress([str(shrink / "fail.pdf")], "print")
                check(False, "PDF: chyba gs má zlyhať")
            except RuntimeError as error:
                check("boom" in str(error), "PDF: chyba gs sa ukáže")
            finally:
                os.environ.pop("RSC_FAKE_FAIL", None)
            check(sorted(p.name for p in shrink.iterdir() if p.suffix == ".pdf" and "zmenšené" not in p.name) == ["fail.pdf", "foto.pdf", "mala.pdf"]
                  and not [p for p in shrink.iterdir() if p.name.startswith(".rsc-pack-")], "PDF: po chybe zmenšenia nič nezostalo")
            # gs beží v pracovnom priečinku s krátkymi menami; GS_* z prostredia sa mu nedá.
            os.environ["GS_OPTIONS"] = "-dNOSAFER"
            os.environ["GS_LIB"] = "/tmp/evil"
            os.environ["gs_device"] = "x"
            try:
                rc.pdf_compress([str(tiny)], "small")
            except RuntimeError:
                pass
            finally:
                for name in ("GS_OPTIONS", "GS_LIB", "gs_device"):
                    os.environ.pop(name, None)
            gs_env = (shrink / "gsenv.txt").read_text()
            gs_args = (shrink / "gsargs.txt").read_text().splitlines()
            check("GS_" not in gs_env.upper() and "PATH=" in gs_env, "PDF: gs nedostane žiadne GS_* z prostredia")
            check("-sOutputFile=result.pdf" in gs_args and gs_args[-2:] == ["-f", "source.pdf"] and gs_args.index("-dSAFER") < gs_args.index("-f")
                  and Path((shrink / "gspwd.txt").read_text().strip()).name.startswith(".rsc-pack-"), f"PDF: gs beží v pracovnom priečinku s relatívnymi menami {gs_args[-3:]}")
            # PostScript a polyglot %!PS…%PDF- sa odmietnu skôr, než sa gs vôbec spustí.
            (shrink / "gsargs.txt").unlink()
            poly = shrink / "poly.pdf"
            poly.write_bytes(b"%!PS-Adobe-3.0\n(x) pop\n" + tiny.read_bytes())
            late = shrink / "late.pdf"
            late.write_bytes(b"\n" + tiny.read_bytes())
            for bad in (poly, late):
                fails(f"PDF: {bad.name} sa nezmenšuje", "nie je PDF", rc.pdf_compress, [str(bad)], "small")
            check(not (shrink / "gsargs.txt").exists(), "PDF: pre PostScript a polyglot sa gs nespustil")
            # Verzia: pod 10.03.1 sa nepracuje.
            old_gs = shrink / "gs-old"
            old_gs.write_text("#!/bin/sh\necho 9.56.1\ntouch '" + str(shrink) + "/oldcalled.txt'\n")
            old_gs.chmod(0o755)
            os.environ["RSC_GS"] = str(old_gs)
            fails("PDF: starý Ghostscript 9.56", "9.56", rc.pdf_compress, [str(tiny)], "small")
            check(rc._version_tuple("10.03.1") == (10, 3, 1) and rc._version_tuple("9.56.1") < rc.GS_MINIMUM <= rc._version_tuple("10.03.1")
                  and rc._version_tuple("10.04.0") > rc.GS_MINIMUM and rc._version_tuple("6.0.0rc1") == (6, 0, 0), "PDF: porovnanie verzií")
            # Linux: gs z balíka distribúcie (/usr/bin/gs) stačí od 9.55; inde ostáva 10.03.1.
            check(rc.ghostscript_minimum("/usr/bin/gs", linux=True) == (9, 55) and rc.ghostscript_minimum("/usr/bin/gs", linux=False) == rc.GS_MINIMUM
                  and rc.ghostscript_minimum("/usr/local/bin/gs", linux=True) == rc.GS_MINIMUM and rc.ghostscript_minimum("/opt/homebrew/bin/gs", linux=True) == rc.GS_MINIMUM,
                  "PDF: minimum gs podľa cesty")
            distro_gs = shrink / "gs-distro"
            distro_gs.write_text("#!/bin/sh\ncase \"$1\" in --version) echo 9.56.1; exit 0;; esac\necho 'Error: distro-ran' >&2; exit 1\n")
            distro_gs.chmod(0o755)
            low_gs = shrink / "gs-low"
            low_gs.write_text("#!/bin/sh\ncase \"$1\" in --version) echo 9.50; exit 0;; esac\necho 'Error: distro-ran' >&2; exit 1\n")
            low_gs.chmod(0o755)
            real_distro = rc.GS_DISTRO_PATHS
            rc.GS_DISTRO_PATHS = (str(distro_gs), str(low_gs))
            if rc.sys.platform.startswith("linux"):
                os.environ["RSC_GS"] = str(distro_gs)
                try:
                    rc.pdf_compress([str(tiny)], "small")
                except RuntimeError as error:
                    check("distro-ran" in str(error), "PDF: gs 9.56 z balíka distribúcie (Linux) sa prijme a spustí")
                os.environ["RSC_GS"] = str(low_gs)
                fails("PDF: gs 9.50 z balíka distribúcie sa odmietne", "9.55", rc.pdf_compress, [str(tiny)], "small")
            else:
                os.environ["RSC_GS"] = str(distro_gs)
                fails("PDF: mimo Linuxu sa gs 9.56 odmietne aj na ceste balíka", "10.03.1", rc.pdf_compress, [str(tiny)], "small")
            # Poznámka po zmenšení: len keď gs prešiel iba pravidlom distribúcie (pod 10.03.1).
            new_gs = shrink / "gs-new"
            new_gs.write_text("#!/bin/sh\necho 10.03.1\n")
            new_gs.chmod(0o755)
            rc.GS_DISTRO_PATHS = (str(distro_gs), str(new_gs), str(low_gs))
            if rc.sys.platform.startswith("linux"):
                note = rc.ghostscript_note(str(distro_gs))
                check("9.56.1" in note and "10.03.1" in note, "PDF: gs 9.56 z balíka distribúcie → poznámka o novšom")
            else:
                check(rc.ghostscript_note(str(distro_gs)) == "", "PDF: mimo Linuxu bez poznámky")
            check(rc.ghostscript_note(str(new_gs)) == "" and rc.ghostscript_note(str(low_gs)) == "" and rc.ghostscript_note(str(shrink / "neexistuje")) == "",
                  "PDF: gs 10.03.1+ (aj príliš starý, aj chýbajúci) bez poznámky")
            rc.GS_DISTRO_PATHS = real_distro
            os.environ["RSC_GS"] = str(shrink / "neexistuje")
            try:
                rc.pdf_compress([str(big)], "small")
                check(False, "PDF: bez Ghostscriptu má zlyhať")
            except RuntimeError as error:
                check("Ghostscript" in str(error) and rc.ghostscript_tool() is None, "PDF: bez Ghostscriptu zrozumiteľná chyba")
        finally:
            os.environ.pop("RSC_GS", None)

# Kolo 2 bezpečnostnej kontroly: odkazy, práva priečinka, miesto, neúspešná verzia, upratovanie, kontrola mimo hlavného vlákna.
if not WIN and verify_pdf is not None and rc.pdf_tool_available():
    r2 = base / "pdf-round2"
    r2.mkdir()
    doc = r2 / "doc.pdf"
    write_pdf(doc, [80])
    # L1: priečinok so stranami z originálu 0444 má 0700 bit.
    doc.chmod(0o444)
    split_dir = rc.pdf_split([str(doc)])[0]
    check(os.stat(split_dir).st_mode & 0o700 == 0o700, f"PDF: priečinok z originálu 0444 má 0700 bit ({oct(os.stat(split_dir).st_mode & 0o777)})")
    doc.chmod(0o644)
    # M1 + L3: odkaz (relatívny aj absolútny) sa zmenšuje z kópie obsahu; málo miesta sa odmietne.
    probe = r2 / "gs-probe"
    probe.write_text("#!/bin/sh\ncase \"$1\" in --version) echo 10.04.0; exit 0;; esac\nfor a; do case \"$a\" in -sOutputFile=*) out=\"${a#-sOutputFile=}\";; esac; done\n"
                     "{ [ -L source.pdf ] && echo link || echo regular; head -c 5 source.pdf; echo; } > '" + str(r2) + "/probe.txt'\nprintf x > \"$out\"\n")
    probe.chmod(0o755)
    sub = r2 / "odkazy"
    sub.mkdir()
    os.symlink("../doc.pdf", sub / "rel.pdf")
    os.symlink(str(doc), sub / "abs.pdf")
    os.environ["RSC_GS"] = str(probe)
    try:
        for name in ("rel.pdf", "abs.pdf"):
            made = rc.pdf_compress([str(sub / name)], "small")
            check(len(made) == 1 and (r2 / "probe.txt").read_text().startswith("regular\n%PDF-"), f"PDF: odkaz {name}: gs dostal obyčajný súbor s obsahom PDF")
        real_usage = rc.shutil.disk_usage
        rc.shutil.disk_usage = lambda folder: type("U", (), {"free": 10, "total": 1, "used": 0})()
        names_before = sorted(p.name for p in r2.iterdir())
        try:
            fails("PDF: zmenšenie bez miesta na disku", "voľného miesta", rc.pdf_compress, [str(doc)], "small")
        finally:
            rc.shutil.disk_usage = real_usage
        check(sorted(p.name for p in r2.iterdir()) == names_before, "PDF: po odmietnutí zmenšenia pre miesto nič nezostalo")
    finally:
        os.environ.pop("RSC_GS", None)
    # L5: neúspešné zisťovanie verzie sa nezapamätá (gs aj qpdf).
    flaky = r2 / "gs-flaky"
    flaky.write_text("#!/bin/sh\n[ -f '" + str(r2) + "/flaky-ok' ] && echo 10.04.0 || exit 1\n")
    flaky.chmod(0o755)
    check(rc.ghostscript_version(str(flaky)) == (), "PDF: verzia gs: prvé zisťovanie zlyhá")
    (r2 / "flaky-ok").write_text("")
    check(rc.ghostscript_version(str(flaky)) == (10, 4, 0), "PDF: verzia gs: neúspech sa nezapamätal")
    fake_qpdf_dir = r2 / "qbin"
    fake_qpdf_dir.mkdir()
    fq = fake_qpdf_dir / "qpdf"
    fq.write_text("#!/bin/sh\n[ -f '" + str(r2) + "/q-ok' ] && echo 'qpdf version 11.9.0' || exit 1\n")
    fq.chmod(0o755)
    real_which = rc.which_safe
    rc.which_safe = lambda name, *a, **k: str(fq) if name == "qpdf" else real_which(name, *a, **k)
    try:
        check(rc.qpdf_version() == (), "PDF: verzia qpdf: prvé zisťovanie zlyhá")
        (r2 / "q-ok").write_text("")
        check(rc.qpdf_version() == (11, 9, 0), "PDF: verzia qpdf: neúspech sa nezapamätal")
        old_key = [k for k in rc._QPDF_VERSIONS if k[0] == str(fq)]
        fq.write_text("#!/bin/sh\necho 'qpdf version 12.0.0'   \n")
        check(rc.qpdf_version() == (12, 0, 0) and old_key, "PDF: verzia qpdf: zmena programu (čas, veľkosť) sa prejaví")
    finally:
        rc.which_safe = real_which

# Rozdelenie: potvrdenie nad 200 strán a kontrola voľného miesta; verzia pypdf; place_free bez pevných odkazov.
if verify_pdf is not None and rc.pdf_tool_available():
    guard = base / "pdf-guard"
    guard.mkdir()
    one = guard / "a.pdf"
    write_pdf(one, [60])
    real_count = rc.pdf_page_count
    real_usage = rc.shutil.disk_usage
    size = one.stat().st_size
    huge = lambda folder: type("U", (), {"free": 10**12, "total": 1, "used": 0})()   # noqa: E731
    try:
        rc.shutil.disk_usage = huge
        for pages, expect in ((200, 0), (201, 1), (1, 0)):
            rc.pdf_page_count = lambda path, n=pages: n
            lines = rc.pdf_split_warnings([str(one)])
            check(len(lines) == expect and all(("201" in line) for line in lines), f"PDF: potvrdenie rozdelenia pri {pages} stranách")
        # Miesto: pod dvojnásobkom originálu sa odmietne, medzi tým a počet × veľkosť sa len upozorní.
        check([rc.pdf_split_space_state(100, 300, 199), rc.pdf_split_space_state(100, 300, 200), rc.pdf_split_space_state(100, 300, 29999),
               rc.pdf_split_space_state(100, 300, 30000), rc.pdf_split_space_state(100, 2, 200)] == ["refuse", "warn", "warn", "ok", "ok"],
              "PDF: rozdelenie: stav miesta (odmietnuť / upozorniť / v poriadku)")
        rc.pdf_page_count = lambda path: 3
        rc.shutil.disk_usage = lambda folder: type("U", (), {"free": size * 2 + 1, "total": 1, "used": 0})()
        lines = rc.pdf_split_warnings([str(one)])
        check(len(lines) == 1 and "~" in lines[0] and "Rozdelenie môže zabrať" in lines[0], f"PDF: tesné miesto: upozornenie aj pod 200 stranami {lines}")
        rc.shutil.disk_usage = huge
        check(rc.pdf_split_warnings([str(one)]) == [], "PDF: dosť miesta a málo strán: bez potvrdenia")
    finally:
        rc.pdf_page_count = real_count
        rc.shutil.disk_usage = real_usage
    real_usage = rc.shutil.disk_usage
    rc.shutil.disk_usage = lambda folder: type("U", (), {"free": one.stat().st_size - 1, "total": 1, "used": 0})()
    try:
        rc.pdf_page_count = lambda path: 3
        fails("PDF: rozdelenie bez miesta na disku", "voľného miesta", rc.pdf_split, [str(one)])
    finally:
        rc.shutil.disk_usage = real_usage
        rc.pdf_page_count = real_count
    check(sorted(p.name for p in guard.iterdir()) == ["a.pdf"], "PDF: po odmietnutí rozdelenia nič nezostalo")
    # pypdf starší ako 5.0 sa nepoužije
    if rc.pdf_library():
        real_version = verify_pdf.__version__
        verify_pdf.__version__ = "4.3.1"
        try:
            check(rc.pdf_library() is None and rc.pypdf_too_old(), "PDF: pypdf 4.3.1 sa nepoužije")
        finally:
            verify_pdf.__version__ = real_version
        check(rc.pdf_library() is not None and not rc.pypdf_too_old(), f"PDF: pypdf {real_version} stačí")
    if not WIN:
        # Disk bez pevných odkazov: meno sa zaistí O_EXCL a súbor sa naň presunie; nič sa neprepíše.
        real_link, real_replace = rc.os.link, rc.os.replace

        def no_link(*a, **k):
            raise OSError(errno.EPERM, "no hard links")
        rc.os.link = no_link
        try:
            (guard / "x.bin").write_bytes(b"1")
            (guard / "x.bin").chmod(0o600)
            (guard / "c.pdf").write_bytes(b"old")
            placed = rc.place_free(str(guard / "x.bin"), str(guard), "c", "pdf")
            check(Path(placed).name == "c 2.pdf" and Path(placed).read_bytes() == b"1" and (guard / "c.pdf").read_bytes() == b"old"
                  and not (guard / "x.bin").exists() and os.stat(placed).st_mode & 0o777 == 0o600, "place_free bez pevných odkazov: voľné meno, nič neprepíše")
            (guard / "y.bin").write_bytes(b"2")
            os.symlink(str(guard / "c.pdf"), guard / "d.pdf")
            placed = rc.place_free(str(guard / "y.bin"), str(guard), "d", "pdf")
            check(Path(placed).name == "d 2.pdf" and (guard / "c.pdf").read_bytes() == b"old", "place_free bez pevných odkazov: podstrčený odkaz sa nenasleduje")

            def broken_replace(*a, **k):
                raise OSError(errno.EIO, "disk")
            rc.os.replace = broken_replace
            (guard / "z.bin").write_bytes(b"3")
            before = sorted(p.name for p in guard.iterdir())
            try:
                rc.place_free(str(guard / "z.bin"), str(guard), "e", "pdf")
                check(False, "place_free: chyba presunu má zlyhať")
            except OSError:
                check(sorted(p.name for p in guard.iterdir()) == before, "place_free bez pevných odkazov: po chybe sa rezervácia zmaže")
        finally:
            rc.os.link, rc.os.replace = real_link, real_replace


# Údaje o PDF (rscc pdf info), chýbajúce nástroje a angličtina pre rscc: každý text T("…") v rsc_pdf.py má v EN_TEXTS preklad.
import ast  # noqa: E402

keys = {ast.literal_eval(n.args[0]) for n in ast.walk(ast.parse(Path(rc.__file__).read_text(encoding="utf-8")))
        if isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id == "T" and n.args and isinstance(n.args[0], ast.Constant)}
check(not (keys - set(rc.EN_TEXTS)), f"rsc_pdf: každý text má anglický preklad pre rscc {sorted(keys - set(rc.EN_TEXTS))[:3]}")
if rc.pdf_tool_available():
    info_dir = base / "info"
    info_dir.mkdir()
    sample = info_dir / "vzor.pdf"
    write_pdf(sample, [100, 200, 300])
    found = rc.pdf_info(str(sample))
    check(found == {"size": sample.stat().st_size, "encrypted": False, "pages": 3}, f"pdf_info: strany, veľkosť, nezamknuté {found}")
    locked_sample = rc.pdf_lock([str(sample)], "heslo")[0]
    found = rc.pdf_info(locked_sample)
    check(found["encrypted"] is True and found["pages"] is None, f"pdf_info: zamknuté PDF nemá počet strán {found}")
    (info_dir / "zle.pdf").write_text("nie je pdf")
    fails("pdf_info: súbor, čo nie je PDF", "nedá otvoriť", rc.pdf_info, str(info_dir / "zle.pdf"))
    fails("pdf_info: chýbajúci súbor", "nedá otvoriť", rc.pdf_info, str(info_dir / "nie-je.pdf"))
    check(rc.pdf_tools_problem() == "", "pdf_tools_problem: nič nechýba")
    # text cudzej výnimky (môže niesť heslo) sa nikdy neprenesie
    real_reader = rc._pypdf_reader
    rc._pypdf_reader = lambda *a, **k: (_ for _ in ()).throw(ValueError("tajne-heslo-123"))
    try:
        for what, call in (("odomknutie", lambda: rc.pdf_unlock([locked_sample], "tajne-heslo-123")),):
            try:
                call()
                check(False, f"rsc_pdf: {what} s cudzou výnimkou zlyhá")
            except RuntimeError as error:
                check("tajne-heslo-123" not in str(error) and "tajne-heslo-123" not in repr(error.__cause__), f"rsc_pdf: {what} – text chyby nenesie heslo {error}")
    finally:
        rc._pypdf_reader = real_reader
    real_library, real_which = rc.pdf_library, rc.which_safe
    rc.pdf_library, rc.which_safe = (lambda: None), (lambda name, *a, **k: None)
    try:
        check("pypdf" in rc.pdf_tools_problem() and "qpdf" in rc.pdf_tools_problem(), "pdf_tools_problem: bez pypdf aj qpdf povie, čo treba")
    finally:
        rc.pdf_library, rc.which_safe = real_library, real_which


# ---- kolo 3: zvyšky s heslom, prázdny priečinok po chybe, zrušenie, signály, miesto na disku s neznámou veľkosťou
import signal  # noqa: E402
import subprocess  # noqa: E402

if not WIN:
    r3 = base / "r3"
    r3.mkdir()
    week = time.time() - 7 * 86400

    def aged(path: Path) -> None:
        for child in path.iterdir():
            if not child.is_symlink():
                os.utime(child, (week, week))
        os.utime(path, (week, week))

    # L1: rsc-pw-* v dočasnom priečinku: starý preč; čerstvý, odkaz, vnorený priečinok, cudzí súbor ostanú; odkaz sa nenasleduje
    sweep_tmp = r3 / "tmp"
    sweep_tmp.mkdir()
    target_dir = r3 / "victim"
    target_dir.mkdir()
    (target_dir / "keep.txt").write_text("x")
    old_pw = sweep_tmp / "rsc-pw-old"
    old_pw.mkdir()
    (old_pw / "password").write_text("tajne\n")
    (old_pw / "args.txt").write_text("x")
    aged(old_pw)
    new_pw = sweep_tmp / "rsc-pw-new"
    new_pw.mkdir()
    (new_pw / "password").write_text("tajne\n")
    live_pw = sweep_tmp / "rsc-pw-live"   # priečinok je starý, ale súbor v ňom sa ešte mení (qpdf beží)
    live_pw.mkdir()
    (live_pw / "password").write_text("x")
    os.utime(live_pw, (week, week))
    nested = sweep_tmp / "rsc-pw-nested"
    nested.mkdir()
    (nested / "sub").mkdir()
    aged(nested)
    os.symlink(str(target_dir), str(sweep_tmp / "rsc-pw-link"))
    (sweep_tmp / "rsc-pw-file").write_text("x")
    os.utime(sweep_tmp / "rsc-pw-file", (week, week))
    other = sweep_tmp / "ine-heslo"
    other.mkdir()
    os.utime(other, (week, week))
    removed = rc.sweep_stale_secrets(folder=str(sweep_tmp))
    check(removed == [str(old_pw)] and not old_pw.exists(), f"rsc-pw: starý priečinok so súborom s heslom sa zmazal ({removed})")
    check(all(p.exists() or p.is_symlink() for p in (new_pw, live_pw, nested, sweep_tmp / "rsc-pw-link", sweep_tmp / "rsc-pw-file", other))
          and (target_dir / "keep.txt").read_text() == "x", "rsc-pw: čerstvý, bežiaci, vnorený, odkaz, súbor a cudzí názov ostali; cieľ odkazu nedotknutý")
    real_uid = os.getuid
    aged(new_pw)
    os.getuid = lambda: real_uid() + 1
    try:
        check(rc.sweep_stale_secrets(folder=str(sweep_tmp)) == [] and new_pw.exists(), "rsc-pw: priečinok iného vlastníka sa nezmaže")
    finally:
        os.getuid = real_uid

    # L4/M1: opakované prerušenie počas mazania neprekáža
    victim_work = r3 / ".rsc-pack-x"
    victim_work.mkdir()
    (victim_work / "page.pdf").write_text("x")
    real_rmtree, calls = shutil.rmtree, []

    def interrupted(path, *a, **k):
        calls.append(path)
        if len(calls) <= 2:
            raise KeyboardInterrupt
        return real_rmtree(path, *a, **k)
    rc.shutil.rmtree = interrupted
    try:
        try:
            rc.remove_tree(str(victim_work))
            check(False, "remove_tree: prerušenie sa zopakuje")
        except KeyboardInterrupt:
            check(not victim_work.exists() and len(calls) == 3, "remove_tree: dva signály počas mazania → mazanie sa aj tak dokončí, prerušenie sa potom zopakuje")
    finally:
        rc.shutil.rmtree = real_rmtree

    # L6 (PDF): pracovný priečinok, do ktorého sa ešte zapisuje, sa nezmaže; ukončený áno
    live_work, dead_work = r3 / ".rsc-pack-live", r3 / ".rsc-pack-dead"
    for d in (live_work, dead_work):
        d.mkdir()
        (d / "result.pdf").write_text("x")
    os.utime(dead_work / "result.pdf", (week, week))
    os.utime(dead_work, (week, week))
    os.utime(live_work, (week, week))
    rc.sweep_stale_work(str(r3))
    check(live_work.exists() and not dead_work.exists(), "sweep: priečinok s čerstvým súborom (úloha beží) ostal, starý preč")

    # miesto na disku: celkom 0 = neznáme (preskočí sa), celkom > 0 a voľné 0 = plný disk (odmietne sa)
    class Usage:
        def __init__(self, free: int, total: int):
            self.free, self.total, self.used = free, total, 0
    small = r3 / "mala.pdf"
    write_pdf(small, [50, 60, 70])
    real_usage, real_count = rc.shutil.disk_usage, rc.pdf_page_count
    rc.pdf_page_count = lambda path: 3
    try:
        rc.shutil.disk_usage = lambda folder: Usage(0, 0)
        try:
            rc.pdf_split_space_check(str(small), 3, str(r3))
            check(rc.free_space(str(r3)) is None and rc.pdf_split_warnings([str(small)]) == [], "PDF miesto: celkom 0 = neznáme → rozdelenie sa nekontroluje a nevaruje")
        except RuntimeError as error:
            check(False, f"PDF miesto: celkom 0 nesmie odmietnuť ({error})")
        rc.shutil.disk_usage = lambda folder: Usage(0, 10**9)
        fails("PDF miesto: celkom > 0 a voľné 0 je plný disk", "voľného miesta", rc.pdf_split_space_check, str(small), 3, str(r3))
        rc.shutil.disk_usage = lambda folder: (_ for _ in ()).throw(OSError(5, "I/O"))
        check(rc.free_space(str(r3)) is None, "PDF miesto: chyba disk_usage = neznáme")
    finally:
        rc.shutil.disk_usage, rc.pdf_page_count = real_usage, real_count

    # L4: zlyhanie pracovného priečinka nenechá prázdny priečinok „… – strany“
    if rc.pdf_tool_available():
        l4 = r3 / "l4"
        l4.mkdir()
        write_pdf(l4 / "a.pdf", [50, 60])
        real_work = rc._pdf_work
        rc._pdf_work = lambda folder: (_ for _ in ()).throw(OSError(28, "No space left on device"))
        try:
            try:
                rc.pdf_split([str(l4 / "a.pdf")])
                check(False, "PDF split: zlyhanie pracovného priečinka má zlyhať")
            except OSError:
                check(sorted(p.name for p in l4.iterdir()) == ["a.pdf"], f"PDF split: po zlyhaní pracovného priečinka nezostal prázdny priečinok ({sorted(p.name for p in l4.iterdir())})")
        finally:
            rc._pdf_work = real_work
        # zrušenie uprostred rozdelenia: priečinok so stranami ani pracovný priečinok nezostanú
        write_pdf(l4 / "b.pdf", [50, 60, 70, 80])
        stop = threading.Event()
        real_into = rc._pdf_pages_into

        def into_then_stop(path, target, indexes, rotate=None, reader=None):
            real_into(path, target, indexes, rotate, reader)
            stop.set()
        rc._pdf_pages_into = into_then_stop
        try:
            try:
                rc.pdf_split([str(l4 / "b.pdf")], stop)
                check(False, "PDF split: zrušenie má prerušiť")
            except rc.PdfCancelled:
                check(sorted(p.name for p in l4.iterdir()) == ["a.pdf", "b.pdf"], f"PDF split: zrušenie → žiadny polovičný priečinok ani pracovný priečinok ({sorted(p.name for p in l4.iterdir())})")
        finally:
            rc._pdf_pages_into = real_into

        # fake gs, ktorý spustí podproces: zrušenie (Event) aj skutočný SIGTERM pre rscc ich zabije
        gs_dir = r3 / "gsdir"
        gs_dir.mkdir()
        fake_gs = gs_dir / "gs"

        def write_fake_gs() -> None:
            fake_gs.write_text('#!/bin/sh\ncase "$1" in --version) echo 10.04.0; exit 0;; esac\necho "$$" > "%s/tool.pid"\nsleep 60 &\necho $! > "%s/child.pid"\ntouch "%s/go"\nwait\n' % (r3, r3, r3))
            fake_gs.chmod(0o755)

        def clear_marks() -> None:
            for n in ("tool.pid", "child.pid", "go"):
                if (r3 / n).exists():
                    (r3 / n).unlink()
        write_fake_gs()
        photo = r3 / "foto.pdf"
        write_pdf(photo, [50, 60])
        os.environ["RSC_GS"] = str(fake_gs)
        try:
            clear_marks()
            cancel = threading.Event()
            threading.Timer(0.8, cancel.set).start()
            t0 = time.time()
            try:
                rc.pdf_compress([str(photo)], "small", cancel)
                check(False, "PDF compress: zrušenie má prerušiť")
            except rc.PdfCancelled:
                check(time.time() - t0 < 5 and pid_gone(int((r3 / "tool.pid").read_text())) and pid_gone(int((r3 / "child.pid").read_text())),
                      "PDF compress: zrušenie zabije gs aj jeho podproces")
            check(not [p for p in r3.iterdir() if p.name.startswith(".rsc-pack-") and p != live_work], "PDF compress: po zrušení nezostal pracovný priečinok")

            def sigterm_child(arguments: list[str], extra_env: dict, stdin_text: str = "") -> tuple[int, bool, float]:
                clear_marks()
                home = r3 / "home"
                home.mkdir(exist_ok=True)
                env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home), XDG_DATA_HOME=str(home), PYTHONDONTWRITEBYTECODE="1", **extra_env)
                code = ("import sys; sys.path.insert(0, %r); import rsc_pdf; rsc_pdf.pdf_library = lambda: None; import rscc; sys.exit(rscc.main(sys.argv[1:]))"
                        % str(Path(__file__).resolve().parent))
                proc = subprocess.Popen([sys.executable, "-B", "-c", code, *arguments], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        stderr=subprocess.PIPE, text=True, start_new_session=True)
                if stdin_text:
                    proc.stdin.write(stdin_text)
                proc.stdin.close()
                proc.stdin = None   # communicate() v Pythone do 3.12 by volal flush na zatvorenom vstupe
                end = time.time() + 20
                while not (r3 / "go").exists() and time.time() < end and proc.poll() is None:
                    time.sleep(0.05)
                started = (r3 / "go").exists()
                proc.send_signal(signal.SIGTERM)
                try:
                    returned = proc.wait(25)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    returned = -999
                proc.communicate()
                return returned, started, 0.0
            # rscc pdf compress + SIGTERM: gs aj jeho podproces preč, pracovný priečinok preč
            returned, started, _ = sigterm_child(["pdf", "compress", "--quality", "small", str(photo)], {"RSC_GS": str(fake_gs)})
            check(started and returned == 130 and pid_gone(int((r3 / "tool.pid").read_text())) and pid_gone(int((r3 / "child.pid").read_text()))
                  and not [p for p in r3.iterdir() if p.name.startswith(".rsc-pack-") and p != live_work],
                  f"SIGTERM: rscc pdf compress skončí kódom 130, gs aj podproces preč, pracovný priečinok zmazaný (kód {returned})")
            # zmenšenie: miesto s celkovou veľkosťou 0 je neznáme (kontrola sa preskočí), celkom > 0 a voľné 0 je plný disk
            quick_gs = gs_dir / "gs-quick"
            quick_gs.write_text('#!/bin/sh\ncase "$1" in --version) echo 10.04.0; exit 0;; esac\necho boom >&2\nexit 1\n')
            quick_gs.chmod(0o755)
            os.environ["RSC_GS"] = str(quick_gs)
            real_usage = rc.shutil.disk_usage
            try:
                for free, total, expect_space_error in ((0, 0, False), (0, 10**9, True)):
                    rc.shutil.disk_usage = lambda folder, f=free, t=total: Usage(f, t)
                    try:
                        rc.pdf_compress([str(photo)], "small")
                        message = ""
                    except RuntimeError as error:
                        message = str(error)
                    check(("voľného miesta" in message) == expect_space_error and (expect_space_error or "boom" in message),
                          f"PDF miesto: zmenšenie pri voľné {free} / celkom {total}: {'odmietnuté' if expect_space_error else 'neznáme, gs sa spustil'} ({message[:50]})")
            finally:
                rc.shutil.disk_usage = real_usage
        finally:
            os.environ.pop("RSC_GS", None)
        # macOS (APFS): údaj o voľnom mieste nie je dôkaz; rozhodne chyba nástroja podľa textu
        rc.DISK_FIGURE_RELIABLE = False
        os.environ["RSC_GS"] = str(gs_dir / "gs-quick")
        real_usage = rc.shutil.disk_usage
        rc.shutil.disk_usage = lambda folder: Usage(0, 10**9)
        try:
            check(rc.free_space(str(r3)) is None, "PDF miesto (macOS): údaj sa nepoužije")
            rc.pdf_split_space_check(str(small), 3, str(r3))
            try:
                rc.pdf_compress([str(photo)], "small")
                message = ""
            except RuntimeError as error:
                message = str(error)
            check("boom" in message and "voľného miesta" not in message, f"PDF miesto (macOS): zdanlivo plný disk zmenšenie neodmietne, gs sa spustí ({message[:40]})")
            full_gs = gs_dir / "gs-full"
            full_gs.write_text('#!/bin/sh\ncase "$1" in --version) echo 10.04.0; exit 0;; esac\necho "Error: /ioerror No space left on device" >&2\nexit 1\n')
            full_gs.chmod(0o755)
            os.environ["RSC_GS"] = str(full_gs)
            try:
                rc.pdf_compress([str(photo)], "small")
                message = ""
            except RuntimeError as error:
                message = str(error)
            check("došlo voľné miesto" in message, f"PDF miesto: chyba gs „No space left on device“ dá jasnú hlášku ({message[:40]})")
        finally:
            rc.shutil.disk_usage = real_usage
            rc.DISK_FIGURE_RELIABLE = True
            os.environ.pop("RSC_GS", None)
        # rscc pdf lock + SIGTERM s falošným qpdf: súbor s heslom a pracovný priečinok sa zmažú
        qdir = r3 / "qdir"
        qdir.mkdir()
        fake_qpdf = qdir / "qpdf"
        fake_qpdf.write_text('#!/bin/sh\nfor a; do case "$a" in\n--version) echo "qpdf version 11.9.0"; exit 0;;\n--is-encrypted) exit 2;;\n--show-npages) echo 2; exit 0;;\n@*) echo "$$" > "%s/tool.pid"; touch "%s/go"; sleep 60; exit 0;;\nesac; done\nexit 0\n' % (r3, r3))
        fake_qpdf.chmod(0o755)
        private_tmp = r3 / "privtmp"
        private_tmp.mkdir()
        locked_src = r3 / "zamok.pdf"
        write_pdf(locked_src, [50, 60])
        returned, started, _ = sigterm_child(["pdf", "lock", "--password-stdin", str(locked_src)],
                                             {"PATH": f"{qdir}{os.pathsep}{os.environ.get('PATH', '')}", "TMPDIR": str(private_tmp)}, "tajneHeslo\n")
        check(started and returned == 130 and pid_gone(int((r3 / "tool.pid").read_text()))
              and not list(private_tmp.iterdir()) and not [p for p in r3.iterdir() if p.name.startswith(".rsc-pack-") and p != live_work],
              f"SIGTERM: rscc pdf lock – súbor s heslom v /tmp aj pracovný priečinok zmazané (kód {returned}, tmp {[p.name for p in private_tmp.iterdir()]})")
        # stará zabudnutá kópia hesla sa pri ďalšom zamykaní zametie (lock cez qpdf)
        stale = private_tmp / "rsc-pw-stale"
        stale.mkdir()
        (stale / "args.txt").write_text("--user-password=tajne\n")
        aged(stale)
        real_tmp, real_pl = tempfile.tempdir, rc.pdf_library
        tempfile.tempdir = str(private_tmp)
        rc.pdf_library = lambda: None
        os.environ["PATH"] = f"{qdir}{os.pathsep}" + os.environ.get("PATH", "")
        real_path = os.environ["PATH"].split(os.pathsep, 1)[1]
        fake_qpdf.write_text('#!/bin/sh\nfor a; do case "$a" in\n--version) echo "qpdf version 11.9.0"; exit 0;;\n--is-encrypted) exit 2;;\n--show-npages) echo 2; exit 0;;\nesac; done\nfor last; do :; done\necho x > "$last"\nexit 0\n')
        try:
            rc.pdf_lock([str(locked_src)], "heslo")
            check(not stale.exists() and not list(private_tmp.iterdir()), "rsc-pw: ďalšie zamykanie zametie starú zabudnutú kópiu hesla a po sebe nezanechá nič")
        finally:
            tempfile.tempdir, rc.pdf_library = real_tmp, real_pl
            os.environ["PATH"] = real_path


# Každý text T("…") v rsc_mkv.py a rsc_pdf.py má anglický preklad v okne Qt, v rscc aj v rscc ui (inak by anglické rozhranie ukázalo slovenčinu).
import ast as _ast  # noqa: E402


def _literals(path: Path) -> set:
    return {n.args[0].value for n in _ast.walk(_ast.parse(path.read_text(encoding="utf-8")))
            if isinstance(n, _ast.Call) and isinstance(n.func, _ast.Name) and n.func.id == "T" and n.args
            and isinstance(n.args[0], _ast.Constant) and isinstance(n.args[0].value, str)}


_here = Path(__file__).resolve().parent
_all = _literals(_here / "rsc_mkv.py") | _literals(_here / "rsc_pdf.py")
_source = (_here / "rsync_commander.py").read_text(encoding="utf-8")
_names: dict = {}
exec(_source[_source.index("EN = {"):_source.index("def T(text")], _names)  # noqa: S102 – vlastný zdroják, len slovník textov
check(bool(_all) and not (_all - set(_names["EN"])), f"angličtina: každý text rsc_mkv/rsc_pdf je v slovníku okna Qt {sorted(_all - set(_names['EN']))[:2]}")
import rscc as _rscc  # noqa: E402
_rscc.pdf_engine()
_rscc.mkv_engine()   # rscc aj rscc ui (rscc_tui volá tieto dve funkcie a preberá T z rscc) si EN doplnia tu
check(not (_all - set(_rscc.EN)), f"angličtina: každý text rsc_mkv/rsc_pdf je v rscc aj v rscc ui {sorted(_all - set(_rscc.EN))[:2]}")
_tui = (_here / "rscc_tui.py").read_text(encoding="utf-8")
check("core.pdf_engine()" in _tui and "core.mkv_engine()" in _tui and "rsc_pdf.T = T" in (_here / "rscc.py").read_text(encoding="utf-8"),
      "angličtina: rscc ui berie texty PDF a MKV cez rscc (pdf_engine a mkv_engine)")
check("rsc_pdf.quoted = quoted" in _source and "rsc_pdf.quoted = quoted" in (_here / "rscc.py").read_text(encoding="utf-8"),
      "úvodzovky: okno Qt aj rscc ich nastavujú pre rsc_pdf")
import ast as _ast  # noqa: E402
_marks = {_ast.unparse(_n.value) for _f in ("rsync_commander.py", "rscc.py") for _n in _ast.parse((_here / _f).read_text(encoding="utf-8")).body
          if isinstance(_n, _ast.Assign) and getattr(_n.targets[0], "id", "") == "QUOTE_MARKS"}
check(len(_marks) == 1, "úvodzovky: okno Qt a rscc majú rovnakú tabuľku")
check("rsc_mkv.human_size" in _source and "rsc_pdf.human_size" in _source, "okno Qt nastavuje human_size pre rsc_mkv aj rsc_pdf")


shutil.rmtree(base, ignore_errors=True)
print("Všetko prešlo." if failed == 0 else f"Zlyhalo: {failed}")
sys.exit(1 if failed else 0)
