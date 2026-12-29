#!/usr/bin/env python3
"""Skúška dvojpanelového rozhrania rscc (linux/rscc_tui.py) bez terminálu – Textual Pilot (run_test).

Spúšťa scripts/test.sh s RSYNCCOMMANDER_ENGINE na práve zostavené jadro a Textualom z build/tui-vendor
(./scripts/tui-vendor.sh). Overuje: výpis oboch panelov, Tab, Enter/Backspace, výber, F7 nový priečinok,
Shift+F6 premenovanie, F5 kopírovanie cez jadro (s overením), F6 presun, F8 zmazanie, Esc+číslica namiesto F-klávesu,
názov s markupom „[bold]…“ sa zobrazí doslova, prepnutie témy, askpass cez 127.0.0.1 s tokenom.
"""
import selftest_tmp  # noqa: F401 – prvý: vlastný dočasný priečinok, na konci sa zmaže
import asyncio
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import types
from pathlib import Path

HERE = Path(__file__).resolve().parent
for folder in (HERE / "vendor", HERE.parent / "build" / "tui-vendor"):
    if (folder / "textual").is_dir():
        sys.path.insert(0, str(folder))
        break
sys.path.insert(0, str(HERE))

import rscc  # noqa: E402
import rscc_tui  # noqa: E402

FAILED = []


def check(condition: bool, name: str) -> None:
    print(("ok    " if condition else "FAIL  ") + name)
    if not condition:
        FAILED.append(name)


async def wait_for(pilot, condition, timeout: float = 30.0) -> bool:
    for _ in range(int(timeout / 0.1)):
        if condition():
            return True
        await pilot.pause(0.1)
    return condition()


def names(pane) -> list[str]:
    return [row.key.value for row in pane.table.ordered_rows]


def cell_text(pane, key: str) -> str:
    return str(pane.table.get_row(key)[0])


def rsc_pdf_ready() -> bool:
    return not rscc.pdf_engine().pdf_tools_problem()


def make_pdf(path: Path, widths: list[int]) -> None:
    parts = [b"<< /Type /Catalog /Pages 2 0 R >>",
             b"<< /Type /Pages /Count %d /Kids [%s] >>" % (len(widths), b" ".join(b"%d 0 R" % (3 + i) for i in range(len(widths))))]
    parts += [b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d 50] >>" % w for w in widths]
    data, offsets = b"%PDF-1.4\n", []
    for number, body in enumerate(parts, 1):
        offsets.append(len(data))
        data += b"%d 0 obj\n" % number + body + b"\nendobj\n"
    xref = len(data)
    data += b"xref\n0 %d\n0000000000 65535 f \n" % (len(parts) + 1) + b"".join(b"%010d 00000 n \n" % o for o in offsets)
    data += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(parts) + 1, xref)
    path.write_bytes(data)


async def pdf_mkv_checks(work: Path) -> None:
    """F9 → PDF… (rozdeliť, vybrať strany, zamknúť/odomknúť s maskovaným heslom) a F9 → Zvukové stopy a titulky… (falošný mkvmerge)."""
    import rsc_pdf
    folder, other = work / "tui-pdf", work / "tui-pdf-druhy"
    folder.mkdir()
    other.mkdir()
    make_pdf(folder / "a.pdf", [101, 102, 103])
    (folder / "poznámky.txt").write_text("x", encoding="utf-8")
    (folder / "film.mkv").write_bytes(b"fake mkv")
    if os.name == "posix":
        tools = work / "tui-mkv-bin"
        tools.mkdir()
        (tools / "tracks.json").write_text(json.dumps({"container": {"recognized": True, "type": "Matroska"}, "errors": [], "tracks": [
            {"id": 0, "type": "video", "codec": "AVC", "properties": {"codec_id": "V_MPEG4/ISO/AVC", "language": "und"}},
            {"id": 1, "type": "audio", "codec": "AAC", "properties": {"codec_id": "A_AAC", "language": "slo", "default_track": True}},
            {"id": 2, "type": "audio", "codec": "AC-3", "properties": {"codec_id": "A_AC3", "language": "eng"}},
            {"id": 3, "type": "subtitles", "codec": "SubRip", "properties": {"codec_id": "S_TEXT/UTF8", "language": "cze"}},
            {"id": 4, "type": "subtitles", "codec": "SubRip", "properties": {"codec_id": "S_TEXT/UTF8", "language": "eng"}}]}))
        (tools / "mkvmerge").write_text("#!/bin/sh\n[ \"$1\" = -J ] && { cat '" + str(tools) + "/tracks.json'; exit 0; }\nprintf '%s\\n' \"$@\" > '" + str(tools)
                                        + "/merge-args.txt'\nwhile [ $# -gt 1 ]; do [ \"$1\" = -o ] && out=\"$2\"; shift; done\nprintf 'remuxed' > \"$out\"\necho '#GUI#progress 100%'\nexit 0\n")
        (tools / "mkvextract").write_text("#!/bin/sh\nshift 3\nfor t; do printf 'sub' > \"${t#*:}\"; done\necho '#GUI#progress 100%'\nexit 0\n")
        for name in ("mkvmerge", "mkvextract"):
            (tools / name).chmod(0o755)
        os.environ["RSC_MKVTOOLNIX"] = str(tools)
    app = rscc_tui.Commander(str(folder), str(other))
    async with app.run_test(size=(120, 36)) as pilot:
        lp = app.query_one("#left", rscc_tui.Pane)
        await wait_for(pilot, lambda: not lp.loading)

        async def open_screen(kind) -> bool:
            found = await wait_for(pilot, lambda: isinstance(app.screen, kind), 10)
            await pilot.pause(0.2)   # nech sa okno stihne poskladať, kým ho test zavrie
            return found

        async def pick(name: str) -> None:
            await wait_for(pilot, lambda: name in names(lp), 10)
            lp.table.move_cursor(row=names(lp).index(name))
            lp.selected.clear()

        await app.run_action("menu")
        await open_screen(rscc_tui.Choose)
        keys = [o.id for o in app.screen.query_one(rscc_tui.OptionList).options]
        check("pdf" in keys and "mkv" in keys, "F9: ponuka obsahuje PDF… aj Zvukové stopy a titulky…")
        await pilot.press("escape")
        await pilot.pause()
        # nič vhodné pod kurzorom: ponuka sa neotvorí
        await pick("poznámky.txt")
        await app.run_action("pdf")
        await pilot.pause()
        check(not isinstance(app.screen, rscc_tui.Choose), "PDF…: súbor, čo nie je PDF, ponuku neotvorí")
        # vybrať strany
        await pick("a.pdf")
        await app.run_action("pdf")
        check(await open_screen(rscc_tui.Choose) and [o.id for o in app.screen.query_one(rscc_tui.OptionList).options]
              == ["split", "extract", "rotate", "compress", "lock", "unlock"], "PDF…: ponuka akcií")
        app.screen.dismiss("extract")
        check(await open_screen(rscc_tui.Ask), "PDF… → Vybrať strany: otázka na strany")
        app.screen.query_one(rscc_tui.Input).value = "1-2"
        await pilot.press("enter")
        appeared = await wait_for(pilot, lambda: (folder / "a (strany 1-2).pdf").is_file(), 20)
        check(appeared and rsc_pdf.pdf_page_count(str(folder / "a (strany 1-2).pdf")) == 2, "PDF… → Vybrať strany: nový súbor vedľa originálu")
        # zlý rozsah: chyba, nič nevznikne
        before = sorted(p.name for p in folder.iterdir())
        await pick("a.pdf")
        await app.run_action("pdf")
        await open_screen(rscc_tui.Choose)
        app.screen.dismiss("extract")
        await open_screen(rscc_tui.Ask)
        app.screen.query_one(rscc_tui.Input).value = "9"
        await pilot.press("enter")
        await pilot.pause(0.5)
        check(sorted(p.name for p in folder.iterdir()) == before, "PDF… → Vybrať strany: strana mimo dokumentu nič nevytvorí")
        # rozdeliť
        await pick("a.pdf")
        await app.run_action("pdf")
        await open_screen(rscc_tui.Choose)
        app.screen.dismiss("split")
        check(await wait_for(pilot, lambda: (folder / "a – strany" / "a 03.pdf").is_file(), 20), "PDF… → Rozdeliť na strany")
        # zamknúť: heslo sa píše maskované, dvakrát
        await pick("a.pdf")
        await app.run_action("pdf")
        await open_screen(rscc_tui.Choose)
        app.screen.dismiss("lock")
        await open_screen(rscc_tui.Ask)
        check(app.screen.query_one(rscc_tui.Input).password is True, "PDF… → Zamknúť: heslo sa píše maskované")
        app.screen.query_one(rscc_tui.Input).value = "tajné heslo"
        await pilot.press("enter")
        await pilot.pause()
        check(isinstance(app.screen, rscc_tui.Ask) and app.screen.query_one(rscc_tui.Input).password is True, "PDF… → Zamknúť: druhé heslo tiež maskované")
        app.screen.query_one(rscc_tui.Input).value = "iné heslo"
        await pilot.press("enter")
        await pilot.pause(0.5)
        check(not (folder / "a (zamknuté).pdf").exists(), "PDF… → Zamknúť: rôzne heslá nič nevytvoria")
        await pick("a.pdf")
        await app.run_action("pdf")
        await open_screen(rscc_tui.Choose)
        app.screen.dismiss("lock")
        await open_screen(rscc_tui.Ask)
        app.screen.query_one(rscc_tui.Input).value = "tajné heslo"
        await pilot.press("enter")
        await pilot.pause()
        app.screen.query_one(rscc_tui.Input).value = "tajné heslo"
        await pilot.press("enter")
        check(await wait_for(pilot, lambda: (folder / "a (zamknuté).pdf").is_file(), 20), "PDF… → Zamknúť: vznikne zamknuté PDF")
        check(rsc_pdf._pdf_is_encrypted(str(folder / "a (zamknuté).pdf")), "PDF… → Zamknúť: súbor chce heslo")
        # odomknúť
        await pick("a (zamknuté).pdf")
        await app.run_action("pdf")
        await open_screen(rscc_tui.Choose)
        app.screen.dismiss("unlock")
        await open_screen(rscc_tui.Ask)
        check(app.screen.query_one(rscc_tui.Input).password is True, "PDF… → Odomknúť: heslo sa píše maskované")
        app.screen.query_one(rscc_tui.Input).value = "tajné heslo"
        await pilot.press("enter")
        check(await wait_for(pilot, lambda: (folder / "a (zamknuté) (odomknuté).pdf").is_file(), 20)
              and not rsc_pdf._pdf_is_encrypted(str(folder / "a (zamknuté) (odomknuté).pdf")), "PDF… → Odomknúť: PDF bez hesla")
        check(not [p for p in folder.iterdir() if p.name.startswith(".rsc-pack-")], "PDF…: žiadny pracovný priečinok nezostal")
        # heslo sa nikdy neukáže: ani v repr, ani v chybe cudzej výnimky
        check("tajné" not in repr(rscc_tui.Secret("tajné heslo")) and "tajné" not in str(rscc_tui.Secret("tajné heslo")), "PDF…: Secret v repr neukáže heslo")
        shown: list[str] = []
        real_notify, real_unlock = app.notify, rsc_pdf.pdf_unlock
        app.notify = lambda message, **kwargs: shown.append(str(message))
        rsc_pdf.pdf_unlock = lambda paths, password: (_ for _ in ()).throw(ValueError("zlyhalo s heslom " + password))
        try:
            await pick("a (zamknuté).pdf")
            await app.run_action("pdf")
            await open_screen(rscc_tui.Choose)
            app.screen.dismiss("unlock")
            await open_screen(rscc_tui.Ask)
            app.screen.query_one(rscc_tui.Input).value = "tajné heslo"
            await pilot.press("enter")
            check(await wait_for(pilot, lambda: bool(shown), 20) and not any("tajné" in text for text in shown),
                  f"PDF… → Odomknúť: neočakávaná výnimka ukáže všeobecnú chybu bez hesla {shown}")
        finally:
            app.notify, rsc_pdf.pdf_unlock = real_notify, real_unlock
        # MKV
        if os.name == "posix":
            await pick("film.mkv")
            await app.run_action("mkv")
            check(await open_screen(rscc_tui.MkvScreen) and len(app.screen.query(rscc_tui.Checkbox)) == 5, "MKV…: zoznam piatich stôp so zaškrtávaním")
            app.screen.query_one("#track2", rscc_tui.Checkbox).value = False
            app.screen.query_one("#track4", rscc_tui.Checkbox).value = False
            app.screen.query_one("#keep", rscc_tui.Button).press()
            check(await wait_for(pilot, lambda: (folder / "film (upravené).mkv").is_file(), 20)
                  and (folder / "film (upravené).mkv").read_bytes() == b"remuxed" and (folder / "film.mkv").read_bytes() == b"fake mkv", "MKV…: nový súbor vedľa originálu")
            margs = (work / "tui-mkv-bin" / "merge-args.txt").read_text().split("\n")
            check(margs[margs.index("--audio-tracks") + 1] == "1" and margs[margs.index("--subtitle-tracks") + 1] == "3", f"MKV…: ponechané len zaškrtnuté stopy {margs}")
            await pick("film.mkv")
            await app.run_action("mkv")
            await open_screen(rscc_tui.MkvScreen)
            app.screen.query_one("#subs", rscc_tui.Button).press()
            check(await wait_for(pilot, lambda: len(list(folder.glob("film*.srt"))) == 2, 20), "MKV…: titulky zvlášť")
            await pick("film.mkv")
            await app.run_action("mkv")
            await open_screen(rscc_tui.MkvScreen)
            for t in (0, 1, 2, 3, 4):
                app.screen.query_one(f"#track{t}", rscc_tui.Checkbox).value = False
            app.screen.query_one("#keep", rscc_tui.Button).press()
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.MkvScreen), "MKV…: bez zaškrtnutej stopy sa nič neuloží")
            app.screen.query_one("#no", rscc_tui.Button).press()
            await pilot.pause()
            os.environ["RSC_MKVTOOLNIX"] = str(work / "prazdny")
            await pick("film.mkv")
            await app.run_action("mkv")
            await pilot.pause()
            check(not isinstance(app.screen, rscc_tui.MkvScreen), "MKV…: bez MKVToolNix sa okno neotvorí")
            os.environ.pop("RSC_MKVTOOLNIX", None)
        await pilot.press("f10")


async def busy_checks(work: Path) -> None:
    """Kolo 3: úprava MKV je obsadená hneď (druhé F9 → MKV ju nespustí znova), uvoľní sa na každej ceste von; ukončenie počas úpravy
    PDF pýta potvrdenie a úpravu zruší; SIGTERM/SIGHUP zrušia úpravy a appku ukončia (obsluha v rscc_tui.run)."""
    if os.name != "posix":
        return
    import signal
    import rsc_mkv
    import rsc_pdf
    folder, other = work / "tui-busy", work / "tui-busy-druhy"
    folder.mkdir()
    other.mkdir()
    (folder / "film.mkv").write_bytes(b"fake mkv")
    make_pdf(folder / "a.pdf", [101, 102])
    tools = work / "tui-busy-bin"
    tools.mkdir()
    good = json.dumps({"container": {"recognized": True, "type": "Matroska"}, "errors": [], "tracks": [
        {"id": 0, "type": "video", "codec": "AVC", "properties": {"codec_id": "V_MPEG4/ISO/AVC", "language": "und"}},
        {"id": 1, "type": "audio", "codec": "AAC", "properties": {"codec_id": "A_AAC", "language": "slo"}}]})
    (tools / "tracks.json").write_text(good)
    (tools / "mkvmerge").write_text("#!/bin/sh\n[ \"$1\" = -J ] && { sleep 1; cat '" + str(tools) + "/tracks.json'; exit 0; }\nexit 2\n")
    (tools / "mkvextract").write_text("#!/bin/sh\nexit 0\n")
    for name in ("mkvmerge", "mkvextract"):
        (tools / name).chmod(0o755)
    os.environ["RSC_MKVTOOLNIX"] = str(tools)
    app = rscc_tui.Commander(str(folder), str(other))
    shown: list[str] = []
    async with app.run_test(size=(120, 36)) as pilot:
        lp = app.query_one("#left", rscc_tui.Pane)
        await wait_for(pilot, lambda: not lp.loading)
        real_notify = app.notify
        app.notify = lambda message, *a, **k: shown.append(str(message))

        async def pick(name: str) -> None:
            await wait_for(pilot, lambda: name in names(lp), 10)
            lp.table.move_cursor(row=names(lp).index(name))
            lp.selected.clear()

        def mkv_screens() -> int:
            return len([sc for sc in app.screen_stack if isinstance(sc, rscc_tui.MkvScreen)])
        # M2: obsadené hneď; druhé F9 → MKV počas nahrávania stôp ukáže oznam a nespustí nič
        await pick("film.mkv")
        await app.run_action("mkv")
        claimed = app.mkv_cancel is not None
        await app.run_action("mkv")
        check(claimed and "Pracujem…" in shown, f"MKV…: úprava je obsadená hneď a druhé F9 → MKV ukáže, že beží ({shown})")
        check(await wait_for(pilot, lambda: mkv_screens() == 1, 20), "MKV…: stopy sa nahrali")
        await pilot.pause(0.5)
        check(mkv_screens() == 1 and app.mkv_cancel is not None, "MKV…: otvorené je jediné okno a úprava ostáva obsadená")
        app.screen.query_one("#no", rscc_tui.Button).press()
        check(await wait_for(pilot, lambda: app.mkv_cancel is None and mkv_screens() == 0, 10), "MKV…: zrušenie okna uvoľní úpravu")
        (tools / "tracks.json").write_text("toto nie je json")
        await pick("film.mkv")
        await app.run_action("mkv")
        check(await wait_for(pilot, lambda: app.mkv_cancel is None, 20) and mkv_screens() == 0 and any("mkvmerge" in m for m in shown),
              f"MKV…: chyba pri nahrávaní stôp uvoľní úpravu ({shown[-1:]})")
        (tools / "tracks.json").write_text(good)
        os.environ.pop("RSC_MKVTOOLNIX", None)

        # L5: ukončenie počas úpravy PDF pýta potvrdenie, „Počkať“ nič nezruší, „Zrušiť a ukončiť“ úpravu zruší a upratanie počká
        started: list[int] = []
        real_split = rsc_pdf.pdf_split

        def slow_split(paths, cancel=None):
            started.append(1)
            cancel.wait(30)
            raise rsc_pdf.PdfCancelled("Zrušené.")
        rsc_pdf.pdf_split = slow_split
        exited: list[int] = []
        real_exit, app.exit = app.exit, lambda *a, **k: exited.append(1)
        try:
            app._pdf_work("split", [str(folder / "a.pdf")])
            check(app.pdf_cancel is not None and await wait_for(pilot, lambda: started == [1], 10), "PDF: úprava je obsadená hneď a beží")
            app._pdf_work("split", [str(folder / "a.pdf")])
            await pilot.pause(0.3)
            check(started == [1] and shown.count("Pracujem…") >= 2, "PDF: druhá úprava počas behu sa nespustí")
            await app.run_action("quit")
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Confirm), 10)
            await pilot.pause(0.3)
            check(isinstance(app.screen, rscc_tui.Confirm) and "PDF" in app.screen.title_text, "PDF: ukončenie počas úpravy pýta potvrdenie")
            app.screen.query_one("#no", rscc_tui.Button).press()
            await pilot.pause(0.3)
            check(app.pdf_cancel is not None and not app.pdf_cancel.is_set() and not exited and not app.terminating, "PDF: „Počkať“ nič nezruší")
            await app.run_action("quit")
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Confirm), 10)
            await pilot.pause(0.3)
            app.screen.query_one("#yes", rscc_tui.Button).press()
            check(await wait_for(pilot, lambda: app.pdf_cancel is None and bool(exited), 20), "PDF: „Zrušiť a ukončiť“ zruší úpravu, počká na upratanie a ukončí appku")
            check(not [pp for pp in folder.iterdir() if pp.name.startswith(".rsc-pack-")], "PDF: po zrušení nezostal pracovný priečinok")
            # SIGTERM/SIGHUP: úlohy sa zrušia (druhý signál tvrdo) a appka sa ukončí po upratovaní
            app.terminating = False
            exited.clear()
            app.mkv_cancel, app.pdf_cancel = rsc_mkv.Cancel(), threading.Event()
            first, second = app.mkv_cancel, app.pdf_cancel
            app.stop_media_jobs()
            check(first.is_set() and second.is_set() and not first.hard.is_set() and app.terminating and not exited, "signál: úpravy MKV aj PDF sa zrušia, nástroj sa ešte nezabíja tvrdo")
            app.stop_media_jobs(True)
            check(first.hard.is_set(), "signál: druhý signál zabije nástroj hneď")
            app.mkv_cancel = app.pdf_cancel = None
            check(await wait_for(pilot, lambda: bool(exited), 5), "signál: appka sa ukončí, keď sa úlohy upracú")
            # Ukončenie: najprv všetky otázky (PDF, MKV, prepisovanie, prenosy), nič sa nezruší, kým každá nie je „ukončiť“; nové práce sa dopýtajú
            class FakeShred:
                active, cancelled = True, False
                stopped = threading.Event()

            class FakeJob:
                active = True
            shred, job, cancelled_jobs = FakeShred(), FakeJob(), []
            app.shred_tasks, app.jobs = [shred], [job]
            real_cancel_job, app.cancel_job = app.cancel_job, lambda j: cancelled_jobs.append(j)
            app.terminating, app.pdf_cancel, app.mkv_cancel = False, threading.Event(), None
            exited.clear()

            async def answer(word: str, yes: bool) -> bool:
                found = await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Confirm) and word in app.screen.title_text, 10)
                await pilot.pause(0.3)
                if found:
                    app.screen.query_one("#yes" if yes else "#no", rscc_tui.Button).press()
                    await pilot.pause(0.3)
                return found
            await app.run_action("quit")
            ok1 = await answer("PDF", True)
            ok2 = await answer("Prepisovanie", False)
            check(ok1 and ok2 and not app.pdf_cancel.is_set() and not shred.cancelled and not cancelled_jobs and not app.terminating and not exited,
                  "ukončenie: „Počkať“ pri ďalšej otázke nezruší nič, ani to, na čo sa už odpovedalo „ukončiť“")
            await app.run_action("quit")
            results = [await answer("PDF", True)]
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Confirm) and "Prepisovanie" in app.screen.title_text, 10)
            app.mkv_cancel = rsc_mkv.Cancel()   # kým je otázka na obrazovke, rozbehla sa úprava MKV: musí sa na ňu spýtať tiež
            results += [await answer("Prepisovanie", True), await answer("MKV", True)]
            check(all(results) and not app.pdf_cancel.is_set() and not shred.cancelled and not cancelled_jobs, f"ukončenie: pred poslednou odpoveďou sa nič nezrušilo, nová úprava MKV sa dopýtala {results}")
            results = [await answer("Koniec", True)]
            check(results == [True] and app.pdf_cancel.is_set() and app.mkv_cancel.is_set() and shred.cancelled and cancelled_jobs == [job] and app.terminating,
                  "ukončenie: po poslednom „ukončiť“ sa zruší všetko naraz")
            shred.stopped.set()
            app.pdf_cancel = app.mkv_cancel = None
            check(await wait_for(pilot, lambda: bool(exited), 5), "ukončenie: appka skončí až po upratovaní")
            app.cancel_job, app.shred_tasks, app.jobs = real_cancel_job, [], []
            # SIGTERM, kým je otvorené len okno s výberom stôp (nič nebeží): ukončenie nečaká 15 s a o MKV sa nepýta
            app.terminating, app.mkv_cancel, app.mkv_dialog_open = False, rsc_mkv.Cancel(), True
            exited.clear()
            check(not [q for q in app.quit_questions() if q[0] == "mkv"], "ukončenie: otvorené okno s výberom stôp nie je „beží úprava MKV“")
            t_stop = time.monotonic()
            app.stop_media_jobs()
            check(await wait_for(pilot, lambda: bool(exited), 3) and time.monotonic() - t_stop < 2 and app.mkv_cancel is None,
                  "SIGTERM: otvorené okno s výberom stôp ukončenie nezdrží (nečaká 15 s)")
            app.terminating = False
            # heslo sa zmaže aj vtedy, keď práca zlyhá ešte pred začiatkom (modul PDF sa nedá načítať)
            secret = rscc_tui.Secret("tajneHeslo")
            app.pdf_cancel = threading.Event()
            real_engine, rscc.pdf_engine = rscc.pdf_engine, lambda: (_ for _ in ()).throw(ImportError("bez modulu"))
            try:
                try:
                    app._pdf_thread(app.pdf_cancel, "unlock", [str(folder / "a.pdf")], "", 0, "medium", secret)
                    check(False, "PDF: chyba pri načítaní modulu má vyletieť")
                except ImportError:
                    check(secret.value == "" and app.pdf_cancel is None, "PDF: heslo sa zmaže a úprava uvoľní aj keď práca zlyhá pred začiatkom")
            finally:
                rscc.pdf_engine = real_engine
        finally:
            app.exit, rsc_pdf.pdf_split = real_exit, real_split
            app.notify = real_notify
            app.terminating = False
        await pilot.press("f10")
    # obsluha SIGTERM a SIGHUP v rscc_tui.run: nainštaluje sa, zavolá stop_media_jobs (druhýkrát tvrdo) a po behu sa vráti pôvodná
    calls: list[tuple] = []
    real_run = rscc_tui.Commander.run

    def fake_run(self, *a, **k):
        class Loop:
            def call_soon_threadsafe(self, function, *args):
                calls.append((function.__name__, args))
        self._loop = Loop()
        os.kill(os.getpid(), signal.SIGTERM)
        time.sleep(0.05)
        self.terminating = True   # stop_media_jobs by to nastavil
        os.kill(os.getpid(), signal.SIGHUP)
        time.sleep(0.05)
    before = (signal.getsignal(signal.SIGTERM), signal.getsignal(signal.SIGHUP))
    rscc_tui.Commander.run = fake_run
    try:
        rscc_tui.run([str(folder), str(other)], rscc)
    finally:
        rscc_tui.Commander.run = real_run
    check(calls == [("stop_media_jobs", (False,)), ("stop_media_jobs", (True,))] and (signal.getsignal(signal.SIGTERM), signal.getsignal(signal.SIGHUP)) == before,
          f"signál: SIGTERM a SIGHUP volajú stop_media_jobs (druhý tvrdo) a po behu sa obsluha vráti ({calls})")


async def main() -> int:
    rscc.LANG_CODE = "sk"
    rscc_tui.core = rscc
    work = Path(tempfile.mkdtemp(prefix="rscc-tui-"))
    os.environ["XDG_DATA_HOME"] = str(work / "data")  # nastavenia rozhrania nie do domovského priečinka
    # Obľúbené len v testovacom mieste (nie nastavenia okna appky používateľa).
    os.environ["XDG_CONFIG_HOME"] = str(work / "config")
    rscc.MAC_DOMAIN = "local.rsynccommander.selftest-tui"
    rscc.WIN_SETTINGS_KEY = r"Software\rsync-commander\rsync-commander-selftest-tui"
    rscc.Settings._cache = None
    left, right = work / "left", work / "right"
    (left / "Photos").mkdir(parents=True)
    right.mkdir()
    (left / "Photos" / "a.jpg").write_bytes(os.urandom(200_000))
    (left / "notes.txt").write_text("hello\n", encoding="utf-8")
    (left / "[bold red]x[link=x]y").write_text("markup\n", encoding="utf-8")
    try:
        # Nastavenia rozhrania len v testovacom súbore – už pri vytvorení appky (nie skutočné používateľa).
        rscc_tui.Commander.settings_file = staticmethod(lambda: work / "rscc-tui.json")
        app = rscc_tui.Commander(str(left), str(right))
        rscc.panes_preference = lambda: None   # nie skutočná predvoľba používateľa (na macOS mimo XDG)
        async with app.run_test(size=(120, 36)) as pilot:
            lp, rp = app.query_one("#left", rscc_tui.Pane), app.query_one("#right", rscc_tui.Pane)
            await wait_for(pilot, lambda: not lp.loading and not rp.loading)
            check(names(lp)[:1] == [".."] and "Photos" in names(lp) and "notes.txt" in names(lp), "ľavý panel vypísaný")
            check(cell_text(lp, "[bold red]x[link=x]y") == "[bold red]x[link=x]y", "názov s markupom sa zobrazí doslova")
            check(app.active is lp, "aktívny je ľavý panel")
            # Priebeh prenosu: percent null = neznáme (neurčitý pruh), nová fáza zruší zobrazené percento.
            probe = rscc_tui.Job("copy", [], "", [], "probe")
            probe.state = "running"
            app.jobs.append(probe)
            bar = app.query_one("#bar", rscc_tui.ProgressBar)
            app._transfer_progress(probe, {"state": "running", "text": "x", "phase": "transfer", "percent": 42.0})
            known = probe.percent == 42.0 and bar.total == 100 and bar.progress == 42
            app._transfer_progress(probe, {"state": "running", "text": "x", "phase": "transfer", "percent": None})
            unknown = probe.percent is None and bar.total is None
            app._transfer_progress(probe, {"state": "running", "text": "x", "phase": "transfer", "percent": 30})
            app._transfer_progress(probe, {"state": "running", "text": "v", "phase": "verify"})
            reset = probe.percent is None and bar.total is None
            app.jobs.remove(probe)
            app.show_progress()
            check(known and unknown and reset, "priebeh: percent null je neznáme, nová fáza zruší percento")
            # Nezmyselné percentá z jadra: orezanie na 0–100, NaN, inf, bool a texty sú neznáme (nikdy výnimka).
            probe.state = "running"
            app.jobs.append(probe)
            seen = []
            for value in (150, -4, 3.9, float("nan"), float("inf"), float("-inf"), True, "70", [5], 100, 0):
                app._transfer_progress(probe, {"state": "running", "text": "x", "phase": "transfer", "percent": value})
                seen.append(probe.percent)
            app.jobs.remove(probe)
            app.show_progress()
            check(seen == [100.0, 0.0, 3.9, None, None, None, None, None, None, 100.0, 0.0], f"priebeh: percento sa orezáva a nezmysly sú neznáme {seen}")
            await pilot.press("tab")
            check(app.active is rp, "Tab prepne panel")
            await pilot.press("tab")

            # Enter do priečinka, Backspace späť s kurzorom na ňom
            lp.table.move_cursor(row=names(lp).index("Photos"))
            await pilot.press("enter")
            await wait_for(pilot, lambda: lp.path.endswith("Photos") and not lp.loading)
            check("a.jpg" in names(lp), "Enter otvorí priečinok")
            await pilot.press("backspace")
            await wait_for(pilot, lambda: lp.path == str(left) and not lp.loading)
            check(lp.current_name() == "Photos", "Backspace o úroveň vyššie, kurzor na priečinku")

            # F7 nový priečinok
            await pilot.press("f7")
            await pilot.pause()
            for ch in "Docs":
                await pilot.press(ch)
            await pilot.press("enter")
            await wait_for(pilot, lambda: "Docs" in names(lp))
            check((left / "Docs").is_dir(), "F7 vytvorí priečinok")

            # Shift+F6 premenovanie
            lp.table.move_cursor(row=names(lp).index("Docs"))
            await pilot.press("shift+f6")
            await pilot.pause()
            inp = app.screen.query_one(rscc_tui.Input)
            inp.value = "Documents"
            await pilot.press("enter")
            await wait_for(pilot, lambda: "Documents" in names(lp))
            check((left / "Documents").is_dir() and not (left / "Docs").exists(), "Shift+F6 premenuje")

            # výber Insert a F5 kopírovanie do druhého panela (jadro, overenie)
            lp.table.move_cursor(row=names(lp).index("Photos"))
            await pilot.press("insert")
            check(lp.selected == {"Photos"}, "Insert vyberie položku")
            await pilot.press("f5")
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.TransferDialog)
                  and app.screen.query_one("#destination", rscc_tui.Input).value == str(right),
                  "F5 ponúkne cieľ z druhého panela")
            await pilot.press("enter")
            await wait_for(pilot, lambda: (right / "Photos" / "a.jpg").exists() and app.transfer is None, 60)
            await pilot.pause(0.5)
            check((right / "Photos" / "a.jpg").read_bytes() == (left / "Photos" / "a.jpg").read_bytes(),
                  "F5 skopíruje cez jadro")
            await wait_for(pilot, lambda: "Photos" in names(rp))
            check("Photos" in names(rp), "druhý panel sa po prenose obnoví")
            check(not lp.selected, "výber sa po prenose zruší")

            # Esc 6 = F6 presun
            lp.table.move_cursor(row=names(lp).index("notes.txt"))
            await pilot.press("escape", "6")
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.TransferDialog), "Esc a 6 otvorí presun (F6)")
            await pilot.press("enter")
            await wait_for(pilot, lambda: (right / "notes.txt").exists() and not (left / "notes.txt").exists()
                           and app.transfer is None, 60)
            check((right / "notes.txt").exists() and not (left / "notes.txt").exists(), "F6 presunie")

            # F8 zmazanie s potvrdením
            await wait_for(pilot, lambda: "Documents" in names(lp) and not lp.loading)
            lp.table.move_cursor(row=names(lp).index("Documents"))
            await pilot.press("f8")
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.Confirm), "F8 sa opýta")
            await pilot.press("f5")  # F-klávesy v dialógu nespúšťajú panelové funkcie
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.Confirm), "F5 v dialógu nič nespustí")
            import rsc_shred
            delete_tree, deleted = rsc_shred.delete_tree, []
            rsc_shred.delete_tree = lambda path: (deleted.append(os.path.basename(path)), delete_tree(path))
            app.screen.query_one("#yes", rscc_tui.Button).press()
            await wait_for(pilot, lambda: not (left / "Documents").exists())
            rsc_shred.delete_tree = delete_tree
            check(not (left / "Documents").exists(), "F8 zmaže")
            check(deleted == ["Documents"], f"F8 maže cez mazanie odolné voči odkazom {deleted}")

            # Shift+šípky: označiť dve položky, Shift+↑ jednu vráti, F8 zmaže označené
            (left / "x1.txt").write_text("1", encoding="utf-8")
            (left / "x2.txt").write_text("2", encoding="utf-8")
            (left / "x3.txt").write_text("3", encoding="utf-8")
            await app.run_action("refresh")
            await wait_for(pilot, lambda: "x3.txt" in names(lp) and not lp.loading)
            lp.table.move_cursor(row=names(lp).index("x1.txt"))
            await pilot.press("shift+down", "shift+down", "shift+down")
            check(lp.selected == {"x1.txt", "x2.txt", "x3.txt"}, "Shift+↓ označuje ďalšie položky")
            await pilot.press("shift+up")
            check(lp.selected == {"x1.txt", "x2.txt"}, "Shift+↑ označenie vráti")
            await pilot.press("f8")
            await pilot.pause()
            app.screen.query_one("#yes", rscc_tui.Button).press()
            await wait_for(pilot, lambda: not (left / "x1.txt").exists() and not (left / "x2.txt").exists())
            check(not (left / "x1.txt").exists() and not (left / "x2.txt").exists() and (left / "x3.txt").exists(),
                  "F8 zmaže označené položky, ostatné nechá")

            # F8 → Prepísať a zmazať: súčet na potvrdenie, zlý výsledok nič nespustí, správny prepíše a zmaže
            check(rscc.shred_offered(), "Prepísať a zmazať: predvolene sa ponúka")
            (left / "tajne.txt").write_text("tajné " * 100, encoding="utf-8")
            await app.run_action("refresh")
            await wait_for(pilot, lambda: "tajne.txt" in names(lp) and not lp.loading)
            lp.table.move_cursor(row=names(lp).index("tajne.txt"))
            await pilot.press("f8")
            await pilot.pause()
            check(bool(app.screen.query("#extra")), "F8 ponúka aj Prepísať a zmazať")
            app.screen.query_one("#extra", rscc_tui.Button).press()
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.ShredScreen))
            check(isinstance(app.screen, rscc_tui.ShredScreen), "Prepísať a zmazať: potvrdenie so súčtom")
            shred_screen = app.screen
            await wait_for(pilot, lambda: bool(shred_screen.query("#go")))
            go = shred_screen.query_one("#go", rscc_tui.Button)
            shred_screen.query_one("#answer", rscc_tui.Input).value = str(shred_screen.answer + 1)
            await pilot.pause()
            check(go.disabled, "zlý výsledok tlačidlo nepovolí")
            shred_screen.query_one("#answer", rscc_tui.Input).value = str(shred_screen.answer)
            await pilot.pause()
            check(not go.disabled, "správny výsledok tlačidlo povolí")
            go.press()
            await wait_for(pilot, lambda: not (left / "tajne.txt").exists() and bool(app.shred_tasks)
                           and app.shred_tasks[-1].state == "succeeded", 30)
            check(not (left / "tajne.txt").exists() and (left / "x3.txt").exists(), "Prepísať a zmazať zmaže len vybraný súbor")
            check(app.shred_tasks[-1].state == "succeeded" and not isinstance(app.screen, rscc_tui.TransfersScreen),
                  "Prepísať a zmazať: úloha skončila a okno Prenosy sa samo neotvorilo")
            await pilot.press("ctrl+t")
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.TransfersScreen))
            check(isinstance(app.screen, rscc_tui.TransfersScreen)
                  and any(str(task.id) in [k.value for k in app.screen.query_one(rscc_tui.DataTable).rows]
                          for task in app.shred_tasks),
                  "Prepísať a zmazať: riadok je v Prenosoch")
            await pilot.press("x")
            await pilot.pause()
            check(not app.shred_tasks, "X v Prenosoch vymaže dokončené prepisovanie")
            await pilot.press("escape")
            await pilot.pause()
            # pridaný obsah Koša nezahodí zoznam „._meno“ (idú pred svojím súborom a smú zmiznúť s ním)
            class _Shred:
                Plan = rscc_tui.shredder().Plan

                @staticmethod
                def plan(paths, include=()):
                    return _Shred.Plan(sidecars={"/x/._trashed"})

            merged: list = []
            real_shredder, rscc_tui.shredder = rscc_tui.shredder, lambda: _Shred
            try:
                fake_app = type("FakeApp", (), {"call_from_thread": lambda _s, _f, _p, full, _x: merged.append(full), "_shred_run": None})()
                rscc_tui.Commander._shred_start.__wrapped__(fake_app, None, _Shred.Plan(sidecars={"/x/._chosen"}), [], ["/x/trashed"], None)
            finally:
                rscc_tui.shredder = real_shredder
            check(bool(merged) and merged[0].sidecars == {"/x/._chosen", "/x/._trashed"}, "Prepísať a zmazať s Košom: „._meno“ z oboch plánov ostanú")
            # ukončenie počas prepisovania sa pýta
            fake = rscc_tui.ShredTask("skúška", 10)
            app.shred_tasks.append(fake)
            await app.run_action("quit")
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.Confirm), "ukončenie počas prepisovania sa pýta")
            app.screen.query_one("#no", rscc_tui.Button).press()
            await pilot.pause()
            check(not isinstance(app.screen, rscc_tui.Confirm) and fake.active and not fake.cancelled,
                  "Počkať nechá prepisovanie bežať")
            app.shred_tasks.remove(fake)
            rscc.set_shred_offered(False)
            (left / "x4.txt").write_text("4", encoding="utf-8")
            await app.run_action("refresh")
            await wait_for(pilot, lambda: "x4.txt" in names(lp) and not lp.loading)
            lp.table.move_cursor(row=names(lp).index("x4.txt"))
            await pilot.press("f8")
            await pilot.pause()
            check(not app.screen.query("#extra"), "vypnutá ponuka: F8 ponúkne len zmazanie")
            await pilot.press("escape")
            rscc.set_shred_offered(True)
            (left / "x4.txt").unlink()
            await app.run_action("refresh")
            await wait_for(pilot, lambda: "x4.txt" not in names(lp) and not lp.loading)

            # rýchle hľadanie písaním, Backspace uberie znak, Esc zruší
            lp.table.move_cursor(row=0)
            await pilot.press("x", "3")
            check(lp.current_name() == "x3.txt" and lp.search == "x3", "rýchle hľadanie skočí na meno")
            await pilot.press("backspace")
            check(lp.search == "x" and lp.path == str(left), "Backspace pri hľadaní uberie znak (nejde o úroveň vyššie)")
            await pilot.press("escape")
            check(lp.search == "", "Esc zruší hľadanie")
            await pilot.pause(1.6)  # Esc a číslica (F-kláves) už neplatí

            # triedenie a filter
            (left / "big.bin").write_bytes(b"x" * 50_000)
            await app.run_action("refresh")
            await wait_for(pilot, lambda: "big.bin" in names(lp) and not lp.loading)
            await app.run_action("sort('size')")
            files = [n for n in names(lp) if n not in ("..", "Photos")]
            check(files[0] == "big.bin" and lp.sort_key == "size", "triedenie podľa veľkosti (najväčšie navrchu)")
            check("↓" in str(lp.table.columns[next(c for c in lp.table.columns if c.value == "size")].label),
                  "šípka v hlavičke stĺpca")
            await app.run_action("sort('name')")
            lp.filter = "*.bin"
            lp.populate()
            check([n for n in names(lp) if n not in ("..", "Photos")] == ["big.bin"] and "Photos" in names(lp),
                  "filter ukáže len zhodné súbory, priečinky ostanú")
            lp.selected = {"x3.txt"}
            lp.populate()
            check(not lp.selected, "výber skrytých filtrom sa zruší")
            lp.filter = ""
            lp.populate()

            # F5 nanečisto: nič sa neprenesie
            lp.table.move_cursor(row=names(lp).index("big.bin"))
            await pilot.press("f5")
            await pilot.pause()
            app.screen.query_one("#dry", rscc_tui.Checkbox).value = True
            app.screen.query_one("#yes", rscc_tui.Button).press()
            await pilot.pause(0.3)
            await wait_for(pilot, lambda: app.transfer is None and not any(j.active for j in app.jobs), 60)
            check(not (right / "big.bin").exists() and app.jobs[-1].state == "done", "F5 nanečisto nič neprenesie")

            # fronta: dva prenosy, druhý čaká; čakajúci sa dá zrušiť
            (left / "q1.bin").write_bytes(os.urandom(300_000))
            (left / "q2.bin").write_bytes(os.urandom(300_000))
            app.run_transfer("copy", [str(left / "q1.bin")], str(right), title="q1", extra=["--bw", "0.05"])
            check(not isinstance(app.screen, rscc_tui.Choose), "prvý prenos sa spustí bez otázky")
            for title, path in (("q2", "q2.bin"), ("q3", "x3.txt")):
                app.run_transfer("copy", [str(left / path)], str(right), title=title)
                await pilot.pause()
                check(isinstance(app.screen, rscc_tui.Choose), f"{title}: otázka hneď alebo do fronty")
                app.screen.dismiss("queue")
                await pilot.pause()
            states = [j.state for j in app.jobs[-3:]]
            check(states[0] == "running" and states[1:] == ["queued", "queued"], "druhý a tretí prenos čakajú vo fronte")
            check(app.move_in_queue(app.jobs[-1], -1) and [j.title for j in app.jobs[-2:]] == ["q3", "q2"]
                  and app.jobs[-2].state == "queued", "posunutie vo fronte dopredu, stále čaká")
            app.move_in_queue(app.jobs[-2], 1)
            (left / "q4.txt").write_text("hneď")
            app.run_transfer("copy", [str(left / "q4.txt")], str(right), title="q4")
            await pilot.pause()
            app.screen.dismiss("now")
            await pilot.pause()
            await wait_for(pilot, lambda: (right / "q4.txt").exists() and app.jobs[-1].state == "done", 30)
            check(app.jobs[-1].state == "done" and app.jobs[-4].state == "running",
                  "„Spustiť hneď“ beží popri prenose, fronta čaká")
            app.cancel_job(app.jobs[-2])
            await wait_for(pilot, lambda: not any(j.active for j in app.jobs), 90)
            check((right / "q1.bin").exists() and (right / "q2.bin").exists() and not (right / "x3.txt").exists()
                  and app.jobs[-2].state == "cancelled", "fronta prebehne po jednom, zrušený sa nespustí")
            # to isté miesto v cieli: druhý prenos sa popri prvom spustiť nedá, počká
            (left / "iny").mkdir()
            (left / "iny" / "q1.bin").write_text("druhý")
            (right / "q1.bin").unlink()
            app.run_transfer("copy", [str(left / "q1.bin")], str(right), title="s1", extra=["--bw", "0.05"])
            app.run_transfer("copy", [str(left / "iny" / "q1.bin")], str(right), title="s2")
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.Choose) and app.screen.query_one(rscc_tui.OptionList).option_count == 1,
                  "to isté miesto: ponúkne sa len fronta")
            app.screen.dismiss("now")
            await pilot.pause()
            app.start_now(app.jobs[-1])
            await pilot.pause()
            check(app.jobs[-1].state == "queued" and app.jobs[-1].process is None, "to isté miesto: ani „hneď“ ho nespustí popri prvom")
            await wait_for(pilot, lambda: not any(j.active for j in app.jobs), 90)
            check(app.jobs[-1].state == "done" and (right / "q1.bin").read_text() == "druhý", "to isté miesto: potom prebehne")
            # zrušený prenos ešte chvíľu dobieha: nový na to isté miesto počká, kým jeho jadro skončí
            app.run_transfer("copy", [str(left / "q1.bin")], str(right), title="s3", extra=["--bw", "0.05"])
            await pilot.pause(0.3)
            app.cancel_job(app.jobs[-1])
            app.run_transfer("copy", [str(left / "iny" / "q1.bin")], str(right), title="s4")
            check(app.jobs[-2].working and app.jobs[-1].state == "queued", "to isté miesto: zrušený prenos, ktorý dobieha, ešte blokuje")
            shown, ending = list(app.jobs), app.jobs[-2]
            rscc_tui.TransfersScreen.action_clear(types.SimpleNamespace(app=app, refresh_rows=lambda: None))
            check(not ending.working or ending in app.jobs, "to isté miesto: vyčistenie zoznamu nezahodí prenos, ktorý dobieha")
            app.jobs[:] = shown
            await wait_for(pilot, lambda: not any(j.active for j in app.jobs), 90)
            check(app.jobs[-1].state == "done", "to isté miesto: po dobehnutí zrušeného prebehne")
            await app.run_action("transfers")
            await pilot.pause(0.6)
            check(isinstance(app.screen, rscc_tui.TransfersScreen) and app.screen.query_one(rscc_tui.DataTable).row_count >= 3,
                  "Ctrl+T ukáže prenosy")
            await pilot.press("x")
            await pilot.pause()
            check(not app.jobs, "X vymaže dokončené")
            await pilot.press("escape")

            # TFTP proti skúšobnému serveru: odoslanie označeného súboru a stiahnutie do priečinka panela
            server_dir = work / "tftp-server"
            server_dir.mkdir()
            server = subprocess.Popen([sys.executable, str(HERE.parent / "scripts" / "testing" / "tftp_server.py"), str(server_dir)],
                                      stdout=subprocess.PIPE, text=True)
            try:
                tftp_port = server.stdout.readline().strip()
                lp.table.move_cursor(row=names(lp).index("x3.txt"))
                await app.run_action("tftp")
                await pilot.pause()
                screen = app.screen
                check(isinstance(screen, rscc_tui.TFTPScreen) and screen.file == str(left / "x3.txt")
                      and not screen.query_one("#download", rscc_tui.Checkbox).value, "TFTP: okno s označeným súborom na odoslanie")
                screen.query_one("#host", rscc_tui.Input).value = "127.0.0.1"
                screen.query_one("#port", rscc_tui.Input).value = tftp_port
                screen.query_one("#name", rscc_tui.Input).value = "cfg.txt"
                screen.query_one("#yes", rscc_tui.Button).press()
                await wait_for(pilot, lambda: (server_dir / "cfg.txt").exists() and not screen.running, 20)
                sent = (server_dir / "cfg.txt").read_bytes() if (server_dir / "cfg.txt").exists() else None
                check(sent == (left / "x3.txt").read_bytes(),
                      f"TFTP: odoslanie do zariadenia ({screen.query_one('#status', rscc_tui.Static).render()})")
                screen.query_one("#download", rscc_tui.Checkbox).value = True
                screen.query_one("#name", rscc_tui.Input).value = "../cfg.txt"
                await pilot.pause()
                screen.query_one("#yes", rscc_tui.Button).press()
                await wait_for(pilot, lambda: (left / "cfg.txt").exists() and not screen.running, 20)
                check((left / "cfg.txt").read_bytes() == (left / "x3.txt").read_bytes(),
                      "TFTP: stiahnutie do priečinka panela, len pod menom súboru")
                await pilot.press("escape")
                await pilot.pause()
            finally:
                server.terminate()
            await app.run_action("serial")
            await pilot.pause()
            check(not isinstance(app.screen, rscc_tui.SerialScreen) or app.screen.ports,
                  "sériová konzola: bez kábla len hlásenie, s káblom výber")
            if isinstance(app.screen, rscc_tui.SerialScreen):
                await pilot.press("escape")
            # s (predstieraným) káblom: výber rýchlosti a záznamu → príkaz pre konzolu
            module = rscc_tui.devices()
            saved_ports, saved_tool = module.SerialConsole.ports, module.SerialConsole.tool
            module.SerialConsole.ports = staticmethod(lambda: [("/dev/null", "Skúšobný kábel")])
            module.SerialConsole.tool = staticmethod(lambda: "/usr/bin/tio")
            opened = []
            saved_open = app._serial_open
            app._serial_open = lambda choice: opened.append(choice)
            try:
                await app.run_action("serial")
                await pilot.pause()
                screen = app.screen
                screen.query_one("#speed", rscc_tui.OptionList).highlighted = module.SerialConsole.SPEEDS.index(115200) + 1
                screen.query_one("#log", rscc_tui.Checkbox).value = True
                screen.query_one("#yes", rscc_tui.Button).press()
                await pilot.pause()
                tool, port, speed, log = opened[0] if opened else (None, None, None, None)
                check(tool == "/usr/bin/tio" and port == "/dev/null" and speed == 115200 and log
                      and os.path.dirname(log) == lp.path and not isinstance(app.screen, rscc_tui.SerialScreen),
                      "sériová konzola: kábel, rýchlosť a záznam do priečinka panela")
                check(module.SerialConsole.command(tool, port, speed, log)[:4] == ["/usr/bin/tio", "-b", "115200", "/dev/null"],
                      "sériová konzola: príkaz pre tio")
            finally:
                module.SerialConsole.ports, module.SerialConsole.tool = saved_ports, saved_tool
                app._serial_open = saved_open

            # veľkosť priečinka a kontrolné súčty
            lp.table.move_cursor(row=names(lp).index("Photos"))
            await app.run_action("dir_size")
            await wait_for(pilot, lambda: "Photos" in lp.dir_sizes)
            check(lp.dir_sizes.get("Photos") == 200_000, "veľkosť priečinka (Ctrl+Medzera)")
            lp.table.move_cursor(row=names(lp).index("x3.txt"))
            await app.run_action("checksums")
            await pilot.pause()
            app.screen.query_one(rscc_tui.OptionList).highlighted = 0
            await pilot.press("enter")
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Viewer))
            import hashlib
            expected = hashlib.sha256(b"3").hexdigest()
            check(isinstance(app.screen, rscc_tui.Viewer) and expected in app.screen.data.decode(), "kontrolné súčty SHA-256")
            await pilot.press("escape")

            # informácie (Alt+Enter): súbor, priečinok s počítaním, viac položiek, zavretie zruší prácu
            lp.table.move_cursor(row=names(lp).index("Photos"))
            await pilot.press("alt+enter")
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.InfoScreen))
            info_screen = app.screen
            check(isinstance(info_screen, rscc_tui.InfoScreen), "Alt+Enter otvorí informácie")
            await wait_for(pilot, lambda: "súborov" in dict(info_screen.rows_shown).get("Veľkosť", ""))
            shown = dict(info_screen.rows_shown)
            check("200\u00a0000 bajtov" in shown.get("Veľkosť", "") and "1 súborov, 0 priečinkov" in shown.get("Veľkosť", ""),
                  f"informácie: priečinok má presnú veľkosť a počty ({shown.get('Veľkosť')!r})")
            check(shown.get("Cesta") == str(left / "Photos"), "informácie: cesta")
            await pilot.press("alt+enter")
            await pilot.pause()
            check(not isinstance(app.screen, rscc_tui.InfoScreen) and info_screen.cancel.is_set(), "informácie: Alt+Enter zavrie a zruší prácu")
            lp.table.move_cursor(row=names(lp).index("x3.txt"))
            await app.run_action("info")
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.InfoScreen))
            # Na Windowse bežný súbor bez atribútov riadok Atribúty nemá (prázdne údaje sa vynechávajú); posledný je Disk.
            await wait_for(pilot, lambda: "Disk" in dict(app.screen.rows_shown))
            shown = dict(app.screen.rows_shown)
            check("1 bajtov" in shown.get("Veľkosť", "") and shown.get("Typ") == "TXT" and (os.name == "nt" or "Práva" in shown),
                  f"informácie: súbor (F9 → Informácie) ({shown})")
            await pilot.press("escape")
            await pilot.pause()
            lp.selected = {"Photos", "x3.txt"}
            await app.run_action("info")
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.InfoScreen))
            await wait_for(pilot, lambda: "bajtov" in dict(app.screen.rows_shown).get("Veľkosť", ""))
            shown = dict(app.screen.rows_shown)
            check(shown.get("Počet položiek") == "2" and "200\u00a0001 bajtov" in shown.get("Veľkosť", ""), f"informácie: viac položiek ({shown})")
            await pilot.press("escape")
            await pilot.pause()
            lp.selected.clear()
            await app.run_action("menu")
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.Choose) and "info" in [o.id for o in app.screen.query_one(rscc_tui.OptionList).options],
                  "informácie: položka v ponuke F9")
            await pilot.press("escape")

            # Poslať do TV (F9): engine je nahradený záznamníkom, nič sa nehľadá ani neposiela po sieti
            import threading as _threading
            cast_log: list = []
            cast_sessions: list = []

            class FakeSession:
                def __init__(self, device, items, **kwargs):
                    self.device, self.items, self.kwargs = device, list(items), kwargs
                    cast_sessions.append(self)

                def start(self):
                    cast_log.append(("start",))

                def stop(self, wait=False, timeout=10.0):
                    cast_log.append(("stop", wait))

            for _name in ("toggle", "seek_to", "seek_by", "next", "previous", "jump", "set_volume", "volume_by", "mute"):
                setattr(FakeSession, _name, (lambda name: lambda self, *args: cast_log.append((name, *args)))(_name))

            class FakeEngine:
                CastSession = FakeSession

                @staticmethod
                def classify(path):
                    return "image" if path.endswith(".jpg") else None

                @staticmethod
                def find_tool(name):
                    return None

                @staticmethod
                def discover(timeout=3.0, on_device=None):
                    for device in ({"id": "uuid:a", "kind": "dlna", "name": "[bold red]Obývačka[/]", "model": "Model A", "host": "192.168.1.5"},
                                   {"id": "cc:b", "kind": "chromecast", "name": "Zasadačka", "model": "Chromecast", "host": "192.168.1.6"}):
                        on_device(dict(device))
                    return []

            real_engine, real_awake = rscc.cast_engine, rscc.keep_awake
            rscc.cast_engine = lambda: FakeEngine
            rscc.keep_awake = lambda: cast_log.append(("awake",))
            try:
                lp.selected = {"Photos", "x3.txt"}
                await app.run_action("cast")
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.CastDevicesScreen) and len(app.screen.devices) == 2)
                check(isinstance(app.screen, rscc_tui.CastDevicesScreen) and len(app.screen.devices) == 2, "TV: zoznam zariadení sa naplní naživo")
                devices_list = app.screen.query_one(rscc_tui.OptionList)
                labels = [str(devices_list.get_option_at_index(i).prompt) for i in range(2)]
                check("[bold red]Obývačka[/]" in labels[0] and "DLNA" in labels[0] and "Chromecast" in labels[1],
                      f"TV: názov zo siete sa zobrazí doslova ({labels})")
                app.screen.query_one("#transcode", rscc_tui.Checkbox).value = True
                devices_list.highlighted = 1
                await pilot.press("enter")
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.CastControlScreen) and cast_sessions)
                control = app.screen
                check(isinstance(control, rscc_tui.CastControlScreen) and cast_sessions[-1].device["id"] == "cc:b"
                      and cast_sessions[-1].kwargs.get("transcode") is True, "TV: Poslať otvorí ovládanie s vybraným zariadením a voľbou Previesť")
                check(cast_sessions[-1].items == [str(left / "Photos" / "a.jpg")] and ("start",) in cast_log and ("awake",) in cast_log,
                      f"TV: položky = označené súbory (priečinok rozbalený, ostatné preskočené), relácia sa spustila ({cast_sessions[-1].items})")
                check(app.settings.get("castDevice", {}).get("id") == "cc:b", "TV: posledné zariadenie sa zapamätá")
                _threading.Thread(target=lambda: cast_sessions[-1].kwargs["on_status"]({
                    "state": "playing", "index": 0, "count": 1, "title": "[b]Fotky[/b]", "position": 65, "duration": 130,
                    "volume": 30, "muted": False, "error": "", "hint": "Povoľte firewall"}), daemon=True).start()
                await wait_for(pilot, lambda: "65" not in str(control.query_one("#now").render()) and "1:05" in str(control.query_one("#bar").render()))
                now_text, bar_text = str(control.query_one("#now").render()), str(control.query_one("#bar").render())
                check("[b]Fotky[/b]" in now_text and "1:05" in bar_text and "2:10" in bar_text and "█" in bar_text
                      and "Povoľte firewall" in str(control.query_one("#msg").render()), f"TV: stav sa zobrazí ({now_text!r} {bar_text!r})")
                cast_log.clear()
                for key in ("space", "left", "right", "down", "up", "plus", "minus", "m", "n", "p"):
                    await pilot.press(key)
                check(cast_log == [("toggle",), ("seek_by", -10), ("seek_by", 10), ("seek_by", -60), ("seek_by", 60), ("volume_by", 5),
                                   ("volume_by", -5), ("mute", True), ("next",), ("previous",)], f"TV: klávesy volajú správne metódy ({cast_log})")
                cast_log.clear()
                await pilot.press("g")
                await pilot.press("1", "colon", "3", "0", "enter")
                await pilot.pause()
                check(cast_log == [("seek_to", 90.0)], f"TV: g a čas skočí na 1:30 ({cast_log})")
                cast_log.clear()
                await pilot.press("g")
                await pilot.press("escape")
                await pilot.pause()
                check(isinstance(app.screen, rscc_tui.CastControlScreen) and not cast_log, "TV: Esc pri zadávaní času len zruší zadávanie")
                await pilot.press("q")
                await pilot.pause()
                check(not isinstance(app.screen, rscc_tui.CastControlScreen) and ("stop", False) in cast_log and not app.cast_screens,
                      f"TV: q zastaví TV a zavrie ovládanie ({cast_log})")
                # znova: zariadenie je predvolené; koniec rscc zastaví TV (s čakaním)
                cast_log.clear()
                await app.run_action("cast")
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.CastDevicesScreen) and len(app.screen.devices) == 2)
                check(app.screen.query_one(rscc_tui.OptionList).highlighted == 1, "TV: posledné zariadenie je predvybrané")
                await pilot.press("enter")
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.CastControlScreen) and app.cast_screens)
                real_exit, app.exit = app.exit, lambda *a, **k: None
                real_close, app.askpass.close = app.askpass.close, lambda: None   # finish() by zavrelo askpass, ktorý ešte treba
                try:
                    app.finish()
                finally:
                    app.exit, app.askpass.close = real_exit, real_close
                check(("stop", True) in cast_log, f"TV: koniec rscc zastaví TV a počká ({cast_log})")
                await pilot.press("escape")
                await pilot.pause()
                # nič na poslanie a vzdialený panel
                notices = []
                real_notify = app.notify
                app.notify = lambda message, **kwargs: notices.append(str(message))
                lp.selected = {"x3.txt"}
                await app.run_action("cast")
                check(any("Nie je čo poslať" in n for n in notices), f"TV: súbor, ktorý sa nedá poslať, dá hlásenie ({notices})")
                notices.clear()
                real_path, lp.path = lp.path, "srv:/x"
                await app.run_action("cast")
                lp.path = real_path
                check(any("len súbory z tohto počítača" in n for n in notices), f"TV: vzdialený panel dá hlásenie ({notices})")
                app.notify = real_notify
            finally:
                rscc.cast_engine, rscc.keep_awake = real_engine, real_awake
                lp.selected.clear()

            # archív ako priečinok: Enter, náhľad, F5 von (dočasné sa zmaže), len na čítanie, rozbaliť, zbaliť
            import zipfile
            with zipfile.ZipFile(left / "balik.zip", "w") as bundle:
                bundle.writestr("docs/readme.txt", "vnútri archívu\n")
                bundle.writestr("top.txt", "hore\n")
            await app.run_action("refresh")
            await wait_for(pilot, lambda: "balik.zip" in names(lp) and not lp.loading)
            lp.table.move_cursor(row=names(lp).index("balik.zip"))
            await pilot.press("enter")
            await wait_for(pilot, lambda: lp.archive is not None and not lp.loading and "docs" in names(lp))
            check(lp.archive and set(names(lp)) >= {"..", "docs", "top.txt"}, "Enter otvorí archív ako priečinok")
            lp.table.move_cursor(row=names(lp).index("docs"))
            await pilot.press("enter")
            await wait_for(pilot, lambda: lp.inner == "docs" and not lp.loading)
            lp.table.move_cursor(row=names(lp).index("readme.txt"))
            await pilot.press("f3")
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Viewer))
            check(isinstance(app.screen, rscc_tui.Viewer) and b"vn" in app.screen.data, "F3 ukáže súbor z archívu")
            await pilot.press("escape")
            await pilot.press("f8")
            await pilot.pause()
            check(not isinstance(app.screen, rscc_tui.Confirm), "archív je len na čítanie (F8 nič nezmaže)")
            temp_before = set(Path(tempfile.gettempdir()).glob("rsc-archive-*"))
            await pilot.press("f5")
            await pilot.pause()
            await pilot.press("enter")
            await wait_for(pilot, lambda: (right / "readme.txt").exists() and not any(j.active for j in app.jobs), 60)
            check((right / "readme.txt").read_text(encoding="utf-8") == "vnútri archívu\n", "F5 skopíruje súbor z archívu von")
            await pilot.pause(0.3)
            check(not set(Path(tempfile.gettempdir()).glob("rsc-archive-*")) - temp_before, "dočasné rozbalené súbory sa zmazali")
            await pilot.press("backspace")
            await wait_for(pilot, lambda: lp.inner == "" and not lp.loading)
            await pilot.press("backspace")
            await wait_for(pilot, lambda: lp.archive is None and not lp.loading)
            check(lp.current_name() == "balik.zip", "Backspace z archívu späť, kurzor na archíve")
            await app.run_action("unpack")
            await wait_for(pilot, lambda: (right / "balik" / "docs" / "readme.txt").exists() and not any(j.active for j in app.jobs), 60)
            check((right / "balik" / "top.txt").exists(), "rozbaliť celý archív do druhého panela")
            lp.table.move_cursor(row=names(lp).index("x3.txt"))
            await app.run_action("pack")
            await pilot.pause()
            app.screen.query_one(rscc_tui.Input).value = "zbalene.zip"
            await pilot.press("enter")
            await wait_for(pilot, lambda: (right / "zbalene.zip").exists(), 30)
            await pilot.pause(0.3)
            with zipfile.ZipFile(right / "zbalene.zip") as bundle:
                check(bundle.namelist() == ["x3.txt"] and bundle.read("x3.txt") == b"3", "zbaliť do ZIP v druhom paneli")

            # porovnanie v paneloch a Ctrl+D
            await app.run_action("refresh")
            await wait_for(pilot, lambda: not lp.loading and not rp.loading)
            await app.run_action("compare")
            await wait_for(pilot, lambda: bool(lp.marks) or bool(rp.marks), 30)
            check(lp.marks.get("x3.txt") == "only" and rp.marks.get("zbalene.zip") == "only"
                  and "Photos" not in lp.marks, f"porovnanie vyfarbí rozdiely {lp.marks}")
            await pilot.press("ctrl+d")
            check("x3.txt" in lp.selected and "Photos" not in lp.selected, "Ctrl+D označí rozdiely")
            lp.selected.clear()
            lp.populate()

            # uložené úlohy z appky (formát okna Qt aj macOS)
            (left / "job-src").mkdir()
            (left / "job-src" / "j.txt").write_text("úloha", encoding="utf-8")
            qt_job = {"name": "Úloha Qt", "mode": "copy", "sources": [str(left / "job-src")], "destination": str(right),
                      "contents": False, "flags": ["--no-verify", "--evil-flag", "--bw", "5"]}
            mac_job = {"id": "x", "name": "Úloha Mac", "options": {"mode": "mirror", "sources": [str(left)], "destination": "/x",
                       "contentsOnly": True, "verifyAfter": False, "bwlimitMB": 2.5, "excludes": "*.tmp"}}
            original_value = rscc.Settings.value
            rscc.Settings.value = staticmethod(lambda key: json.dumps([qt_job, mac_job]) if key == "savedJobs" else None)
            jobs = app.saved_jobs()
            check([j["name"] for j in jobs] == ["Úloha Qt", "Úloha Mac"] and "--evil-flag" not in jobs[0]["flags"]
                  and jobs[0]["flags"] == ["--no-verify", "--bw", "5"], f"uložené úlohy z okna Qt {jobs[0]['flags']}")
            check(jobs[1]["mode"] == "mirror" and jobs[1]["flags"][:2] == ["--contents", "--no-verify"]
                  and "--excludes" in jobs[1]["flags"], f"uložené úlohy z macOS {jobs[1]['flags']}")
            await app.run_action("saved_jobs")
            await pilot.pause()
            app.screen.query_one(rscc_tui.OptionList).highlighted = 0
            await pilot.press("enter")
            await pilot.pause()
            app.screen.query_one("#yes", rscc_tui.Button).press()
            await wait_for(pilot, lambda: (right / "job-src" / "j.txt").exists() and not any(j.active for j in app.jobs), 60)
            check((right / "job-src" / "j.txt").exists(), "uložená úloha sa spustí z panelov")
            rscc.Settings.value = original_value

            # hromadné premenovanie: výmena názvov cez dočasné, kolízia sa nepustí, príklad z ponuky
            rn = left / "ren"
            rn.mkdir()
            (rn / "a.txt").write_text("A", encoding="utf-8")
            (rn / "b.txt").write_text("B", encoding="utf-8")
            (rn / "c.txt").write_text("C", encoding="utf-8")
            lp.load(str(rn))
            await wait_for(pilot, lambda: not lp.loading and "c.txt" in names(lp))
            lp.selected = {"a.txt", "b.txt"}
            await app.run_action("multi_rename")
            await pilot.pause()
            screen = app.screen
            check(isinstance(screen, rscc_tui.RenameScreen), "Ctrl+N otvorí hromadné premenovanie")
            screen.query_one("#mask", rscc_tui.Input).value = "c"
            await pilot.pause()
            check(screen.query_one("#yes", rscc_tui.Button).disabled, "premenovanie: dve položky na rovnaký názov sa nepustí")
            # Zmena len veľkosti písmen nesmie prepísať inú položku (disk, ktorý veľkosť rozlišuje: Foto.jpg vedľa foto.jpg).
            check(screen.problem(["Foto.jpg"]) == "" and rscc_tui.RenameScreen(["foto.jpg"], {"Foto.jpg", "foto.jpg"})
                  .problem(["Foto.jpg"]) != "", "premenovanie: zmena veľkosti písmen neprepíše inú položku")
            # Výmena a ↔ b sa maskou zadať nedá – výsledok dialógu podstrčíme priamo, overuje sa poradie krokov.
            screen.dismiss(["b.txt", "a.txt"])
            await wait_for(pilot, lambda: not lp.loading and (rn / "a.txt").read_text(encoding="utf-8") == "B", 15)
            check((rn / "a.txt").read_text(encoding="utf-8") == "B" and (rn / "b.txt").read_text(encoding="utf-8") == "A"
                  and not list(rn.glob(".rsc-rename-*")), "premenovanie: výmena názvov cez dočasné")
            lp.selected = {"c.txt"}
            await app.run_action("multi_rename")
            await pilot.pause()
            app.screen.query_one("#presets", rscc_tui.OptionList).highlighted = 0
            app.screen.query_one("#presets", rscc_tui.OptionList).action_select()
            await pilot.pause()
            check(app.screen.query_one("#mask", rscc_tui.Input).value == "Názov [C]", "premenovanie: príklad vyplní masku")
            app.screen.query_one("#yes", rscc_tui.Button).press()
            await wait_for(pilot, lambda: (rn / "Názov 01.txt").exists(), 15)
            check((rn / "Názov 01.txt").read_text(encoding="utf-8") == "C", "premenovanie: očíslovať podľa poradia")

            # duplikáty: nájde rovnaký obsah, A označí všetky okrem prvého, Delete zmaže, jedna kópia ostane
            dup = left / "dup"
            (dup / "x").mkdir(parents=True)
            payload = os.urandom(5000)
            for path in (dup / "1.bin", dup / "x" / "2.bin", dup / "3.bin"):
                path.write_bytes(payload)
            (dup / "iny.bin").write_bytes(os.urandom(5000))
            groups = rscc_tui.find_duplicates(str(dup), False)
            check(len(groups) == 1 and len(groups[0]) == 3, f"duplikáty: jedna skupina s tromi kópiami {groups}")
            lp.load(str(dup))
            await wait_for(pilot, lambda: not lp.loading)
            await app.run_action("duplicates")
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.DuplicatesScreen), 15)
            await pilot.press("a")
            # Súbor, ktorý sa po hľadaní zmenil, sa nesmie zmazať (už to nie je kópia).
            changed = next(p for p, _ in app.screen.groups[0][1:])
            Path(changed).write_bytes(os.urandom(5000))
            await pilot.press("delete")
            await pilot.pause()
            check(bool(app.screen.query("#extra")) == rscc.shred_offered(), "duplikáty: Delete ponúka aj Prepísať a zmazať")
            app.screen.query_one("#yes", rscc_tui.Button).press()
            await pilot.pause(0.3)
            left_over = [p for p in (dup / "1.bin", dup / "x" / "2.bin", dup / "3.bin") if p.exists()]
            check(len(left_over) == 2 and Path(changed).exists() and (dup / "iny.bin").exists(),
                  f"duplikáty: zmazaná len nezmenená kópia, zmenený súbor ostal {left_over}")
            await pilot.press("escape")

            # Zoznam výsledkov v paneli: hľadanie (Alt+F7) → položky z rôznych priečinkov ako v priečinku
            res = left / "res"
            for folder in ("a", "b", "c"):
                (res / folder).mkdir(parents=True)
            (res / "a" / "same.txt").write_text("Hľadaný Text", encoding="utf-8")
            (res / "b" / "same.txt").write_text("b", encoding="utf-8")
            (res / "c" / "other.txt").write_text("c", encoding="utf-8")
            (res / "c" / "pic.jpg").write_bytes(b"jpg")
            # Mená zo servera: len cesty vnútri hľadaného priečinka (nový riadok v mene nesmie podstrčiť „../“).
            check([rscc_tui.safe_relative(x) for x in ("a/b.txt", "../x", "/etc/passwd", "a/../b", "a//b", "x\nf ../y", ".")]
                  == [True, False, False, False, False, False, False], "hľadanie na serveri: len cesty vnútri priečinka")
            check("\\0" in rscc_tui.search_remote_command("/data", ["*"], "", True, False)
                  and "\\0" in rscc_tui.search_remote_command("/data", ["*"], "text", True, False),
                  "hľadanie na serveri: položky oddelené znakom NUL")
            hits, cut = rscc_tui.search_local(str(res), ["hľadaný"], "", True, False)
            check(not hits and not cut, "hľadanie: maska bez * hľadá časť mena (nič)")
            hits, _cut = rscc_tui.search_local(str(res), ["*"], "hľadaný text", True, False)
            check([h["name"] for h in hits] == [os.path.join("a", "same.txt")], f"hľadanie: obsahuje text {hits}")
            hits, _cut = rscc_tui.search_local(str(res), ["*.txt"], "", False, False)
            check(not hits, "hľadanie: bez podpriečinkov len priamo v priečinku")
            lp.load(str(res))
            await wait_for(pilot, lambda: not lp.loading)
            app.activate(lp)
            await app.run_action("search")
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.SearchScreen), "Alt+F7: okno hľadania")
            app.screen.query_one("#mask", rscc_tui.Input).value = "*.txt"
            app.screen.query_one("#yes", rscc_tui.Button).press()
            await wait_for(pilot, lambda: lp.virtual is not None, 15)
            expected = [os.path.join("a", "same.txt"), os.path.join("b", "same.txt"), os.path.join("c", "other.txt")]
            check(sorted(e["name"] for e in lp.entries) == expected and lp.path == str(res) and names(lp)[0] == "..",
                  f"hľadanie: výsledky v paneli ako zoznam {names(lp)}")
            # rovnaké mená z rôznych priečinkov sa do jedného priečinka naraz nekopírujú
            lp.selected = set(expected[:2])
            await app.run_action("copy")
            await pilot.pause()
            check(not isinstance(app.screen, rscc_tui.TransferDialog), "zoznam výsledkov: rovnaké mená sa neprenesú naraz")
            lp.selected.clear()
            app.activate(rp)
            await app.run_action("copy")
            await pilot.pause()
            check(not isinstance(app.screen, rscc_tui.TransferDialog), "zoznam výsledkov: doň sa kopírovať nedá")
            app.activate(lp)
            await app.run_action("mkdir")
            await pilot.pause()
            check(not isinstance(app.screen, rscc_tui.Ask), "zoznam výsledkov: nový priečinok sa v ňom nevytvorí")
            # premenovanie: len meno, v jeho priečinku
            lp.table.move_cursor(row=names(lp).index(expected[2]))
            await app.run_action("rename")
            await pilot.pause()
            check(app.screen.query_one(rscc_tui.Input).value == "other.txt", "zoznam výsledkov: premenovať ponúkne meno bez priečinka")
            app.screen.query_one(rscc_tui.Input).value = "renamed.txt"
            app.screen.query_one("#yes", rscc_tui.Button).press()
            await wait_for(pilot, lambda: (res / "c" / "renamed.txt").exists() and os.path.join("c", "renamed.txt") in names(lp), 15)
            check(not (res / "c" / "other.txt").exists() and os.path.join("c", "renamed.txt") in names(lp),
                  "zoznam výsledkov: premenovanie v priečinku položky")
            # F5 z výsledkov do druhého panela, potom zmazanie (F8)
            rp.load(str(right))
            await wait_for(pilot, lambda: not rp.loading)
            lp.table.move_cursor(row=names(lp).index(expected[1]))
            await app.run_action("copy")
            await pilot.pause()
            app.screen.query_one("#yes", rscc_tui.Button).press()
            await wait_for(pilot, lambda: (right / "same.txt").exists() and not any(j.active for j in app.jobs), 60)
            check((right / "same.txt").read_text(encoding="utf-8") == "b", "zoznam výsledkov: F5 skopíruje položku do druhého panela")
            lp.table.move_cursor(row=names(lp).index(expected[1]))
            await app.run_action("delete")
            await pilot.pause()
            app.screen.query_one("#yes", rscc_tui.Button).press()
            await wait_for(pilot, lambda: not (res / "b" / "same.txt").exists() and expected[1] not in names(lp), 15)
            check(not (res / "b" / "same.txt").exists() and expected[1] not in names(lp) and lp.virtual is not None,
                  "zoznam výsledkov: F8 zmaže a položka zmizne zo zoznamu")
            # ⌫ späť do priečinka
            lp.go_up()
            await wait_for(pilot, lambda: not lp.loading)
            check(lp.virtual is None and lp.path == str(res) and sorted(n for n in names(lp) if n != "..") == ["a", "b", "c"],
                  f"zoznam výsledkov: ⌫ späť do priečinka {names(lp)}")
            # duplikáty → P všetky do panela
            (res / "c" / "copy.txt").write_text("Hľadaný Text", encoding="utf-8")
            await app.run_action("duplicates")
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.DuplicatesScreen), 15)
            await pilot.press("p")
            await wait_for(pilot, lambda: lp.virtual is not None, 10)
            check(sorted(e["name"] for e in lp.entries) == [os.path.join("a", "same.txt"), os.path.join("c", "copy.txt")],
                  f"duplikáty: P dá všetky do panela {names(lp)}")
            lp.go_up()
            await wait_for(pilot, lambda: not lp.loading)
            lp.load(str(left))
            await wait_for(pilot, lambda: not lp.loading)

            # obľúbené: F9 → Pridať do obľúbených, F2 → Delete odoberie
            await app.run_action("add_favorite")
            await pilot.pause()
            app.screen.query_one(rscc_tui.Input).value = "ľavý test"
            await pilot.press("enter")
            await pilot.pause()
            rscc.Settings._cache = None
            check(any(i["name"] == "ľavý test" and i["path"] == lp.path for i in rscc.Favorites.load()),
                  "F9 pridá priečinok do obľúbených")
            await pilot.press("f2")
            await pilot.pause()
            screen = app.screen
            index = next(i for i, item in enumerate(screen.items) if item["name"] == "ľavý test")
            screen.query_one(rscc_tui.OptionList).highlighted = index
            await pilot.press("delete")
            await pilot.pause()
            app.screen.query_one("#yes", rscc_tui.Button).press()
            await pilot.pause()
            rscc.Settings._cache = None
            check(not any(i["name"] == "ľavý test" for i in rscc.Favorites.load()), "Delete v obľúbených (F2) odoberie")
            await pilot.press("escape")

            # Vymazať USB kľúč, kartu alebo externý disk: položka v ponuke F9, výber zariadenia, súčet, priebeh (nič sa nezapisuje)
            await app.run_action("menu")
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.Choose) and any(key == "wipe_device" for key, _label in app.screen.options),
                  "F9 ponúka „Vymazať USB kľúč, kartu alebo externý disk…“")
            await pilot.press("escape")
            module = rscc_tui.wiper()
            fake_device = {"id": "sdz", "path": "/dev/sdz", "vendor": "Test", "model": "Kluc", "serial": "S1", "size": 16 * 10**9,
                           "bus": "USB", "partitions": [{"name": "sdz1", "label": "STARE", "fstype": "vfat", "mountpoint": "",
                                                          "mountpoints": [], "size": 10**9}], "warnings": [], "big": False,
                           "platform": "linux"}
            saved_list, saved_wipe = module.list_devices, module.wipe
            wiped = []

            def fake_wipe(device, fs, label, progress_cb=None, cancel_event=None, method="overwrite", stop_wait_event=None, wait_cb=None, hint_mode=None):
                wiped.append((device["id"], fs, label, method))
                progress_cb(0.5, "polovica")
                return module.done_text(fs, label, method)
            module.list_devices = lambda refused=None: [fake_device]
            module.wipe = fake_wipe
            chosen = []
            try:
                app.push_screen(rscc_tui.WipeScreen(), chosen.append)
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.WipeScreen) and bool(app.screen.devices))
                wipe_screen = app.screen
                check(wipe_screen.selected() and wipe_screen.selected()["id"] == "sdz" and wipe_screen.query_one("#go", rscc_tui.Button).disabled,
                      "vymazanie celého zariadenia: zariadenie vybrané, tlačidlo vypnuté bez súčtu")
                check(not str(wipe_screen.query_one("#noserial", rscc_tui.Static).render()).strip()
                      and "/dev/sdz" in str(wipe_screen.query_one("#details", rscc_tui.Static).render()),
                      "vymazanie celého zariadenia: so sériovým číslom bez výrazného riadku, v detaile cesta")
                module.list_devices = lambda refused=None: [dict(fake_device, serial="")]
                app.push_screen(rscc_tui.WipeScreen(), lambda _choice: None)
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.WipeScreen) and app.screen is not wipe_screen and bool(app.screen.devices))
                check("sériové číslo" in str(app.screen.query_one("#noserial", rscc_tui.Static).render()),
                      "vymazanie celého zariadenia: bez sériového čísla je pri potvrdení výrazný riadok")
                await pilot.press("escape")
                await wait_for(pilot, lambda: app.screen is wipe_screen)
                module.list_devices = lambda refused=None: [fake_device]
                wipe_screen.query_one("#answer", rscc_tui.Input).value = str(wipe_screen.answer + 1)
                await pilot.pause()
                check(wipe_screen.query_one("#go", rscc_tui.Button).disabled, "vymazanie celého zariadenia: zlý súčet tlačidlo nezapne")
                wipe_screen.query_one("#label", rscc_tui.Input).value = 'zle"meno'
                wipe_screen.query_one("#answer", rscc_tui.Input).value = str(wipe_screen.answer)
                await pilot.pause()
                wipe_screen.query_one("#go", rscc_tui.Button).press()
                await pilot.pause()
                check(isinstance(app.screen, rscc_tui.WipeScreen) and not chosen, "vymazanie celého zariadenia: zlý názov oddielu sa odmietne")
                wipe_screen.query_one("#label", rscc_tui.Input).value = "FOTO"
                await pilot.pause()
                wipe_screen.query_one("#go", rscc_tui.Button).press()
                await wait_for(pilot, lambda: bool(chosen))
                check(chosen and chosen[0]["fs"] == "exfat" and chosen[0]["label"] == "FOTO" and chosen[0]["device"]["id"] == "sdz"
                      and chosen[0]["method"] == "overwrite", "vymazanie celého zariadenia: výsledok výberu (spôsob predvolene prepísať)")
                # Spôsob: predvolene prepísať; „len naformátovať“ vymení texty a pošle method=format (nová obrazovka, predošlá sa zavrela).
                chosen.clear()
                app.push_screen(rscc_tui.WipeScreen(), chosen.append)
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.WipeScreen) and bool(app.screen.devices))
                wipe_screen = app.screen
                shown = lambda screen: " ".join(str(screen.query_one(f"#note{n}", rscc_tui.Static).render()) for n in range(3))
                check(wipe_screen.chosen_method() == "overwrite" and "radič" in shown(wipe_screen), "vymazanie celého zariadenia: spôsob je predvolene prepísať")
                wipe_screen.query_one("#m_format", rscc_tui.RadioButton).value = True
                await pilot.pause()
                check(wipe_screen.chosen_method() == "format" and "radič" not in shown(wipe_screen) and "získať späť" in shown(wipe_screen),
                      "vymazanie celého zariadenia: pri formátovaní texty hovoria o obnoviteľných dátach")
                wipe_screen.query_one("#answer", rscc_tui.Input).value = str(wipe_screen.answer)
                await pilot.pause()
                wipe_screen.query_one("#go", rscc_tui.Button).press()
                await wait_for(pilot, lambda: bool(chosen))
                check(chosen and chosen[0]["method"] == "format", "vymazanie celého zariadenia: voľba nesie method=format")
                wiped.clear()
                app.push_screen(rscc_tui.WipeProgressScreen(fake_device, "exfat", "FOTO", "format"), lambda _r: None)
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.WipeProgressScreen) and app.screen.finished)
                check(wiped == [("sdz", "exfat", "FOTO", "format")] and "naformátované" in (app.screen.outcome or "")
                      and "prepís" not in (app.screen.outcome or ""), "vymazanie celého zariadenia (format): method=format a výsledok „naformátované“")
                await pilot.press("escape")
                await pilot.pause()
                wiped.clear()
                results = []
                app.push_screen(rscc_tui.WipeProgressScreen(fake_device, "exfat", "FOTO"), results.append)
                await wait_for(pilot, lambda: bool(wiped))
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.WipeProgressScreen) and app.screen.finished)
                check(wiped == [("sdz", "exfat", "FOTO", "overwrite")] and "FOTO" in (app.screen.outcome or ""), "vymazanie celého zariadenia: priebeh a výsledok")
                await pilot.press("escape")
                await pilot.pause()
                check(results and "FOTO" in (results[0] or ""), "vymazanie celého zariadenia: zavretie vráti správu")
                # macOS: po zrušení jadro čaká na uvoľnenie zariadenia; druhé Zrušiť (Esc) čakanie ukončí (zariadenie sa nenaformátuje)
                def fake_mac_wait(device, fs, label, progress_cb=None, cancel_event=None, method="overwrite", stop_wait_event=None, wait_cb=None, hint_mode=None):
                    progress_cb(0.5, "polovica")
                    cancel_event.wait(20)
                    progress_cb(None, "Prepisovanie zrušené, macOS ešte dopisuje.")
                    if module.ON_MAC:
                        wait_cb(True)   # jadro oznámi čakanie PO zrušení (mimo macOS sa nevolá)
                    stopped = stop_wait_event.wait(20)
                    raise module.WipeCancelled("after", f"stopped={stopped}")
                module.wipe = fake_mac_wait
                saved_mac = module.ON_MAC
                module.ON_MAC = True
                try:
                    results = []
                    app.push_screen(rscc_tui.WipeProgressScreen(fake_device, "exfat", "FOTO"), results.append)
                    await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.WipeProgressScreen) and bool(app.screen.query("#status")) and "polovica" in str(app.screen.query_one("#status", rscc_tui.Static).render()))
                    progress_screen = app.screen
                    await pilot.press("escape")
                    await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Confirm))
                    confirm_text = str(app.screen.query_one(".danger", rscc_tui.Static).render())
                    check("Ponuka (F9) → Vymazať USB kľúč, kartu alebo externý disk… → Len naformátovať (rýchle)" in confirm_text,
                          "vymazanie celého zariadenia (TUI): otázka o zrušení hovorí, AKO zariadenie znova naformátovať: " + confirm_text)
                    app.screen.query_one("#yes", rscc_tui.Button).press()
                    await wait_for(pilot, lambda: progress_screen.wait_offered and not progress_screen.query_one("#stop", rscc_tui.Button).disabled)
                    check("Prestať čakať" in str(progress_screen.query_one("#stop", rscc_tui.Button).label) and not progress_screen.stop_wait_event.is_set(),
                          "vymazanie celého zariadenia (TUI, macOS): po oznámení čakania sa ponúkne „Prestať čakať“")
                    await pilot.press("escape")
                    await wait_for(pilot, lambda: progress_screen.finished)
                    check(progress_screen.stop_wait_event.is_set() and "stopped=True" in (progress_screen.outcome or "")
                          and progress_screen.query_one("#stop", rscc_tui.Button).disabled,
                          "vymazanie celého zariadenia (TUI, macOS): Esc počas čakania nastaví stop_wait_event")
                    await pilot.press("escape")
                    await pilot.pause()
                    module.ON_MAC = False
                    results = []
                    app.push_screen(rscc_tui.WipeProgressScreen(fake_device, "exfat", "FOTO"), results.append)
                    await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.WipeProgressScreen) and bool(app.screen.query("#status")) and "polovica" in str(app.screen.query_one("#status", rscc_tui.Static).render()))
                    other_screen = app.screen
                    await pilot.press("escape")
                    await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Confirm))
                    app.screen.query_one("#yes", rscc_tui.Button).press()
                    await wait_for(pilot, lambda: other_screen.cancel_event.is_set())
                    await pilot.pause(0.5)
                    check(not other_screen.wait_offered and other_screen.query_one("#stop", rscc_tui.Button).disabled and not other_screen.stop_wait_event.is_set(),
                          "vymazanie celého zariadenia (TUI): mimo macOS sa „Prestať čakať“ neponúka")
                    other_screen.stop_wait_event.set()   # uvoľní predstierané vlákno
                    await wait_for(pilot, lambda: other_screen.finished)
                    await pilot.press("escape")
                    await pilot.pause()
                finally:
                    module.ON_MAC = saved_mac
                # L12: text z opakovania pred zrušením nie je signál na „Prestať čakať“; ponuka až po wait_cb(True) PO zrušení; wait_cb(False) ju skryje
                import threading
                release, release_end, release_done = threading.Event(), threading.Event(), threading.Event()

                def fake_busy(device, fs, label, progress_cb=None, cancel_event=None, method="overwrite", stop_wait_event=None, wait_cb=None, hint_mode=None):
                    progress_cb(0.5, "Zariadenie je zaneprázdnené, skúšam znova…")
                    cancel_event.wait(20)
                    release.wait(20)
                    wait_cb(True)
                    progress_cb(None, "Prepisovanie zrušené, macOS ešte dopisuje.")
                    release_end.wait(20)
                    wait_cb(False)
                    progress_cb(None, "Hotovo")
                    release_done.wait(20)
                    raise module.WipeCancelled("after", "koniec")
                module.wipe = fake_busy
                module.ON_MAC = True
                try:
                    app.push_screen(rscc_tui.WipeProgressScreen(fake_device, "exfat", "FOTO"), lambda _r: None)
                    await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.WipeProgressScreen) and bool(app.screen.query("#status")) and "zaneprázdnené" in str(app.screen.query_one("#status", rscc_tui.Static).render()))
                    busy_screen = app.screen
                    await pilot.press("escape")
                    await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Confirm))
                    app.screen.query_one("#yes", rscc_tui.Button).press()
                    await wait_for(pilot, lambda: busy_screen.cancel_event.is_set())
                    await pilot.pause(0.5)
                    check(not busy_screen.wait_offered and busy_screen.query_one("#stop", rscc_tui.Button).disabled,
                          "vymazanie celého zariadenia (TUI, L12): text z opakovania bez wait_cb „Prestať čakať“ neponúka")
                    release.set()
                    await wait_for(pilot, lambda: busy_screen.wait_offered and not busy_screen.query_one("#stop", rscc_tui.Button).disabled)
                    check(busy_screen.wait_offered, "vymazanie celého zariadenia (TUI, L12): po wait_cb(True) PO zrušení sa ponúkne „Prestať čakať“")
                    release_end.set()
                    await wait_for(pilot, lambda: not busy_screen.wait_offered)
                    check(busy_screen.query_one("#stop", rscc_tui.Button).disabled, "vymazanie celého zariadenia (TUI, L12): wait_cb(False) ponuku skryje")
                    release_done.set()
                    await wait_for(pilot, lambda: busy_screen.finished)
                    await pilot.press("escape")
                    await pilot.pause()
                finally:
                    module.ON_MAC = saved_mac
                # L8: vymazanie skončí, kým je otázka „Zrušiť vymazanie?“ otvorená: potvrdenie nič neprepíše
                finish = threading.Event()

                def fake_slow(device, fs, label, progress_cb=None, cancel_event=None, method="overwrite", stop_wait_event=None, wait_cb=None, hint_mode=None):
                    progress_cb(0.5, "polovica")
                    finish.wait(20)
                    return module.done_text(fs, label, method)
                module.wipe = fake_slow
                saved_can = module.can_cancel
                module.can_cancel = lambda: True
                try:
                    app.push_screen(rscc_tui.WipeProgressScreen(fake_device, "exfat", "FOTO"), lambda _r: None)
                    await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.WipeProgressScreen) and bool(app.screen.query("#status")) and "polovica" in str(app.screen.query_one("#status", rscc_tui.Static).render()))
                    slow_screen = app.screen
                    await pilot.press("escape")
                    await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Confirm))
                    finish.set()   # vymazanie skončí, kým je otázka otvorená
                    await wait_for(pilot, lambda: slow_screen.finished)
                    app.screen.query_one("#yes", rscc_tui.Button).press()
                    await pilot.pause(0.3)
                    check(slow_screen.finished and not slow_screen.cancel_event.is_set() and "Rušenie" not in str(slow_screen.query_one("#status", rscc_tui.Static).render())
                          and str(slow_screen.query_one("#status", rscc_tui.Static).render()).startswith("✓"),
                          "vymazanie celého zariadenia (TUI, L8): potvrdenie po skončení vymazania neprepíše výsledok textom „Rušenie…“")
                    await pilot.press("escape")
                    await pilot.pause()
                finally:
                    module.can_cancel = saved_can
                    finish.set()
                check("Ponuka (F9)" in module.cancelled_text(module.WipeCancelled("after"), "overwrite", rscc_tui.HINT_MODE) and module.FORMAT_HINT_MODE == "menu",
                      "vymazanie celého zariadenia (TUI, L11): režim „tui“ ide výslovne a FORMAT_HINT_MODE sa nemení")
            finally:
                module.list_devices, module.wipe = saved_list, saved_wipe
                while isinstance(app.screen, (rscc_tui.WipeScreen, rscc_tui.WipeProgressScreen)):
                    await pilot.press("escape")
                    await pilot.pause()

            # Premenovať USB kľúč, kartu alebo externý disk: položka v ponuke F9, výber zväzku, kontrola mena naživo, premenovanie (nič sa nezapisuje)
            await app.run_action("menu")
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.Choose) and any(key == "label_device" for key, _label in app.screen.options),
                  "F9 ponúka „Premenovať USB kľúč, kartu alebo externý disk…“")
            keys = [key for key, _label in app.screen.options]
            check(keys.index("label_device") == keys.index("wipe_device") + 1, "premenovanie zväzku: položka je hneď za vymazaním zariadenia")
            await pilot.press("escape")
            label_module = rscc_tui.labeler()
            fake_volume = {"platform": "linux", "id": "sdz1", "path": "/dev/sdz1", "device": "sdz", "media": "Kluc", "name": "STARE", "fs": "exfat",
                           "fsTitle": "exFAT", "size": 10**9, "mountPoint": "/media/u/STARE", "mountPoints": ["/media/u/STARE"], "uuid": "U",
                           "identity": "i" * 64, "shown": "/dev/sdz1", "title": "STARE · exFAT · 1.0 GB · Kluc · /dev/sdz1"}
            saved_label = (label_module.list_volumes, label_module.rename)
            renamed = []

            def fake_rename(volume, name, hooks=None):
                renamed.append((volume["id"], name))
                return {"ok": True, "name": name, "oldMount": "/media/u/STARE", "newMount": "/media/u/" + name, "note": ""}
            label_module.list_volumes = lambda: ([fake_volume], [{"id": "sdq1", "name": "ISO", "reason": "dôvod"}])
            label_module.rename = fake_rename
            label_done = []
            try:
                app.push_screen(rscc_tui.LabelScreen(), label_done.append)
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.LabelScreen) and bool(app.screen.volumes))
                label_screen = app.screen
                name_input = label_screen.query_one("#name", rscc_tui.Input)
                go_button = label_screen.query_one("#go", rscc_tui.Button)
                check(name_input.value == "STARE" and go_button.disabled, "premenovanie zväzku: meno predvyplnené, tlačidlo vypnuté pre nezmenené meno")
                name_input.value = "a/b"
                await pilot.pause()
                check(go_button.disabled and "Meno:" in str(label_screen.query_one("#status", rscc_tui.Static).render()),
                      "premenovanie zväzku: zlé meno ukáže dôvod a tlačidlo ostane vypnuté")
                name_input.value = "-fs"
                await pilot.pause()
                check(go_button.disabled and "pomlčkou" in str(label_screen.query_one("#status", rscc_tui.Static).render()), "premenovanie zväzku: meno s „-“ sa odmietne")
                name_input.value = "x" * 16
                await pilot.pause()
                check(go_button.disabled, "premenovanie zväzku: príliš dlhé meno (exFAT 15)")
                name_input.value = ""
                await pilot.pause()
                check(go_button.disabled and not str(label_screen.query_one("#status", rscc_tui.Static).render()).strip(), "premenovanie zväzku: prázdne pole nehlási chybu, len vypne tlačidlo")
                name_input.value = "Dovolenka"
                await pilot.pause()
                check(not go_button.disabled and not renamed, "premenovanie zväzku: platné meno zapne tlačidlo, zatiaľ sa nič nevolá")
                go_button.press()
                await wait_for(pilot, lambda: bool(label_done))
                check(renamed == [("sdz1", "Dovolenka")] and label_done[0]["text"] == "Premenované na „Dovolenka“."
                      and label_done[0]["result"]["newMount"] == "/media/u/Dovolenka", f"premenovanie zväzku: výsledok ({renamed}, {label_done})")
                # L1: počas premenovania sa obrazovka nedá zavrieť (Esc ani Zrušiť): výsledok a poznámka by sa stratili
                import threading as _th
                hold = _th.Event()

                def slow_rename(volume, name, hooks=None):
                    hold.wait(20)
                    return {"ok": True, "name": name, "oldMount": "/media/u/STARE", "newMount": "", "note": "Pripojte ho ručne."}
                label_module.rename = slow_rename
                label_done.clear()
                app.push_screen(rscc_tui.LabelScreen(), label_done.append)
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.LabelScreen) and bool(app.screen.volumes))
                busy_label = app.screen
                busy_label.query_one("#name", rscc_tui.Input).value = "Nove"
                await pilot.pause()
                busy_label.query_one("#go", rscc_tui.Button).press()
                await wait_for(pilot, lambda: busy_label.busy)
                await pilot.press("escape")
                busy_label.query_one("#no", rscc_tui.Button).press()
                await pilot.pause(0.3)
                check(app.screen is busy_label and not label_done, "premenovanie zväzku (L1): počas práce Esc ani Zrušiť obrazovku nezavrú")
                hold.set()
                await wait_for(pilot, lambda: bool(label_done))
                check(label_done and label_done[0] and "Premenované" in label_done[0]["text"], "premenovanie zväzku (L1): po dokončení sa výsledok doručí")
                label_module.rename = fake_rename
                # chyba: obrazovka ostane a povie dôvod
                def failing(volume, name, hooks=None):
                    raise label_module.LabelError("Zväzok sa nepodarilo odpojiť (busy) – zatvorte súbory a programy, ktoré ho používajú, a skúste znova. Nič sa nezmenilo.")
                label_module.rename = failing
                label_done.clear()
                app.push_screen(rscc_tui.LabelScreen(), label_done.append)
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.LabelScreen) and bool(app.screen.volumes))
                label_screen = app.screen
                label_screen.query_one("#name", rscc_tui.Input).value = "Nove"
                await pilot.pause()
                label_screen.query_one("#go", rscc_tui.Button).press()
                await wait_for(pilot, lambda: "zatvorte súbory" in str(label_screen.query_one("#status", rscc_tui.Static).render()))
                check(isinstance(app.screen, rscc_tui.LabelScreen) and not label_done, "premenovanie zväzku: pri chybe obrazovka ostane a povie dôvod")
                await pilot.press("escape")
                await pilot.pause()
                check(label_done == [None], "premenovanie zväzku: Esc zavrie bez výsledku")
                # žiadny zväzok: povie, čo urobiť, aj čo sa nedá
                label_module.list_volumes = lambda: ([], [{"id": "sdq1", "name": "ISO", "reason": "dôvod odmietnutia"}])
                app.push_screen(rscc_tui.LabelScreen(), lambda _r: None)
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.LabelScreen) and bool(app.screen.query("#status")) and "dôvod odmietnutia" in str(app.screen.query_one("#status", rscc_tui.Static).render()))
                check(app.screen.query_one("#go", rscc_tui.Button).disabled, "premenovanie zväzku: bez zväzku je tlačidlo vypnuté a stav ukazuje odmietnuté s dôvodom")
                await pilot.press("escape")
                await pilot.pause()
            finally:
                label_module.list_volumes, label_module.rename = saved_label
                while isinstance(app.screen, rscc_tui.LabelScreen):
                    await pilot.press("escape")
                    await pilot.pause()

            # téma
            before = app.theme
            await app.run_action("theme")
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.Choose), "F9 → Téma ponúkne zoznam tém")
            await pilot.press("escape")
            for key in ("green", "amber", "classic"):
                app.set_theme_key(key)
                await pilot.pause()
            check(app.theme != before and app.theme_key == "classic" and app.theme == "rscc-classic", "prepnutie témy")

            # askpass: správny token dostane odpoveď z dialógu, zlý token nič
            def ask(token: str):
                env = {**os.environ, "RSCC_TUI_ASKPASS": f"{app.askpass.port}:{token}", "RSC_HOST": "srv.example"}
                return subprocess.Popen([sys.executable, str(HERE / "rscc.py"), "--askpass", "me@srv.example's password:"],
                                        stdout=subprocess.PIPE, stdin=subprocess.DEVNULL, env=env, text=True)
            process = ask(app.askpass.token)
            await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Ask) and app.screen.query(rscc_tui.Input), 15)
            await pilot.pause()
            check(isinstance(app.screen, rscc_tui.Ask) and app.screen.password, "askpass otvorí dialóg na heslo")
            app.screen.query_one(rscc_tui.Input).value = "s3cret"
            await pilot.press("enter")
            for _ in range(100):
                if process.poll() is not None:
                    break
                await pilot.pause(0.1)
            check(process.poll() == 0 and process.stdout.read().strip() == "s3cret", "askpass vráti heslo z dialógu")
            weird = ask("é")   # token s diakritikou nesmie zhodiť server na heslá
            for _ in range(100):
                if weird.poll() is not None:
                    break
                await pilot.pause(0.1)
            check(weird.poll() == 1 and app.askpass.slots._value == 8, "askpass: token s diakritikou odmietnutý, server žije")
            # Pomalé či nečinné spojenia (iný používateľ) obsadia miesta najviac na 5 s – potom heslo zas funguje.
            import socket as _socket
            idle = [_socket.create_connection(("127.0.0.1", app.askpass.port)) for _ in range(8)]
            for sock in idle:
                sock.send(b"{")
            await pilot.pause(5.6)
            check(app.askpass.slots._value == 8, "askpass: nečinné spojenia uvoľnia miesto do 5 s")
            for sock in idle:
                sock.close()
            bad = ask("0" * 64)
            for _ in range(100):
                if bad.poll() is not None:
                    break
                await pilot.pause(0.1)
            check(bad.poll() == 1 and not isinstance(app.screen, rscc_tui.Ask), "askpass so zlým tokenom nič nedostane")

            # Server → server: kontrola dvojice, nastavenie prístupu, prenos cez tento počítač (jadro je nahradené).
            pair_calls, started = [], []
            replies = {"--pair-check": {"result": "ok", "detail": ""}, "--pair-setup": {"result": "ok", "detail": ""}}
            real_pair_call, real_start = rscc.pair_call, app._start_transfer

            def fake_pair_call(flag, a, b, timeout=120, env=None):
                pair_calls.append((flag, a, b))
                return replies[flag]
            rscc.pair_call = fake_pair_call
            app._start_transfer = lambda mode, sources, destination, contents=False, extra=None, title="", cleanup=None: \
                started.append((mode, sources, destination, list(extra or [])))
            try:
                async def run_pair(**kinds):
                    pair_calls.clear()
                    started.clear()
                    replies["--pair-check"] = kinds.get("check", {"result": "ok", "detail": ""})
                    replies["--pair-setup"] = kinds.get("setup", {"result": "ok", "detail": ""})
                    app.run_transfer("copy", ["srvA:/x"], "srvB:/y", False, ["--dry-run"], "t")
                    await wait_for(pilot, lambda: pair_calls and isinstance(app.screen, rscc_tui.Confirm) or started, 10)
                    await pilot.pause()

                await run_pair()
                check(started == [("copy", ["srvA:/x"], "srvB:/y", ["--dry-run"])] and pair_calls == [("--pair-check", "srvA:/x", "srvB:/y")],
                      f"server→server: ok → prenos bez --via-mac {started} {pair_calls}")
                await run_pair(check={"result": "auth", "detail": "x"})
                screen = app.screen
                check(isinstance(screen, rscc_tui.Confirm) and not started and screen.extra
                      and "authorized_keys" in str(screen.message) and len(pair_calls) == 1,
                      "server→server: auth ponúkne nastavenie aj prenos cez počítač, nič sa nespustí")
                app.screen.query_one("#yes", rscc_tui.Button).press()
                await wait_for(pilot, lambda: started, 10)
                check(started and "--via-mac" not in started[0][3] and [c[0] for c in pair_calls] == ["--pair-check", "--pair-setup"],
                      f"server→server: po nastavení (ok) prenos priamo {started} {pair_calls}")
                await run_pair(check={"result": "auth", "detail": "x"}, setup={"result": "auth", "detail": "stále nejde"})
                app.screen.query_one("#yes", rscc_tui.Button).press()
                await wait_for(pilot, lambda: isinstance(app.screen, rscc_tui.Confirm) and "stále nejde" in str(app.screen.message), 10)
                check(isinstance(app.screen, rscc_tui.Confirm) and not app.screen.extra and not started,
                      "server→server: nastavenie nevyšlo → ukáže dôvod a ponúkne len prenos cez počítač")
                app.screen.query_one("#yes", rscc_tui.Button).press()
                await pilot.pause()
                check(started and started[0][3] == ["--dry-run", "--via-mac"], f"server→server: cez tento počítač pridá --via-mac {started}")
                await run_pair(check={"result": "auth", "detail": "x"})
                app.screen.query_one("#extra", rscc_tui.Button).press()
                await pilot.pause()
                check(started and started[0][3] == ["--dry-run", "--via-mac"] and len(pair_calls) == 1,
                      "server→server: auth → cez tento počítač bez nastavenia")
                for kind in ("hostKey", "unreachable", "proxy", "noRsync"):
                    await run_pair(check={"result": kind, "detail": f"dôvod {kind}"})
                    check(isinstance(app.screen, rscc_tui.Confirm) and not app.screen.extra and f"dôvod {kind}" in str(app.screen.message)
                          and not started and len(pair_calls) == 1, f"server→server: {kind} ponúkne len prenos cez počítač (nikdy nastavenie)")
                    await pilot.press("escape")
                    await pilot.pause()
                    app.pop_screen() if isinstance(app.screen, rscc_tui.Confirm) else None
                await run_pair(check={"result": "sameHost", "detail": "ten istý server"})
                check(not started and not isinstance(app.screen, rscc_tui.Confirm), "server→server: sameHost sa len odmietne")
                pair_calls.clear()
                app.run_transfer("copy", ["srvA:/x"], "srvB:/y", False, ["--via-mac"], "t")
                check(started and started[0][3] == ["--via-mac"] and not pair_calls, "server→server: uložené --via-mac kontrolu preskočí")
                started.clear()
                app.run_transfer("copy", ["srvA:/x", "srvC:/z"], "srvB:/y", False, [], "t")
                check(not started and not pair_calls, "server→server: zdroje z rôznych serverov sa odmietnu")
            finally:
                rscc.pair_call, app._start_transfer = real_pair_call, real_start

            await pilot.press("f10")
        saved = json.loads((work / "rscc-tui.json").read_text())
        check(saved["theme"] == "classic", "nastavenia sa uložia")
        check("default" not in saved, "panely nevymyslia predvoľbu „samotné rscc otvorí panely“ (otázka ostane)")
        await busy_checks(work)
        if rsc_pdf_ready():
            await pdf_mkv_checks(work)
        else:
            print("      (rscc ui: PDF a MKV – chýba pypdf aj qpdf, skúšky sa preskočili)")
    finally:
        shutil.rmtree(work, ignore_errors=True)
        if rscc.ON_MAC:
            subprocess.run(["defaults", "delete", rscc.MAC_DOMAIN], capture_output=True)
            (Path.home() / "Library" / "Preferences" / f"{rscc.MAC_DOMAIN}.plist").unlink(missing_ok=True)
        elif rscc.ON_WINDOWS:
            try:
                import winreg
                winreg.DeleteKey(winreg.HKEY_CURRENT_USER, rscc.WIN_SETTINGS_KEY)
            except OSError:
                pass
    print()
    print("Všetko prešlo." if not FAILED else f"Zlyhalo: {len(FAILED)}")
    return 1 if FAILED else 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
