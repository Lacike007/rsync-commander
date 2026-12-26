"""Test „Zvukové stopy a titulky“ (rsc_mkv.py): rozbor `mkvmerge -J` (aj nepriateľský JSON), príkazy mkvmerge a mkvextract,
mená výstupov bez prepísania, priebeh z --gui-mode, zrušenie a zmazanie čiastočných súborov (falošný mkvmerge), a ak je
nainštalovaný mkvmerge a ffmpeg, aj skutočný beh na malom súbore MKV. Len dočasné súbory. Spúšťa scripts/test.sh."""
from __future__ import annotations

import selftest_tmp  # noqa: F401 – prvý: vlastný dočasný priečinok, na konci sa zmaže
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_mkv as mkv  # noqa: E402
from selftest_util import pid_gone  # noqa: E402

mkv.DISK_FIGURE_RELIABLE = True   # testy miesta na disku podhadzujú vlastné údaje; na macOS je predvolene False (APFS: vyčistiteľné miesto)

failed = 0
POSIX = os.name == "posix"


def check(ok: bool, what: str) -> None:
    global failed
    if not ok:
        failed += 1
    print("ok  " if ok else "FAIL", what)


def track(tid, kind, codec="X", codec_id="", lang="und", name=None, default=False, forced=False, **props):
    p = {"codec_id": codec_id, "language": lang, "default_track": default, "forced_track": forced, **props}
    if name is not None:
        p["track_name"] = name
    return {"id": tid, "type": kind, "codec": codec, "properties": p}


def canned(tracks, recognized=True) -> str:
    return json.dumps({"container": {"recognized": recognized, "type": "Matroska"}, "tracks": tracks, "errors": []})


CANNED = canned([
    track(0, "video", "AVC/H.264/MPEG-4p10", "V_MPEG4/ISO/AVC", pixel_dimensions="1920x1080"),
    track(1, "audio", "AAC", "A_AAC", "slo", "Dabing", True, audio_channels=6),
    track(2, "audio", "AC-3", "A_AC3", "eng", None, False, audio_channels=2),
    track(3, "subtitles", "SubRip/SRT", "S_TEXT/UTF8", "cze", None, False, True),
    track(4, "subtitles", "HDMV PGS", "S_HDMV/PGS", "eng"),
    track(5, "subtitles", "VobSub", "S_VOBSUB", "ger"),
    track(6, "buttons", "x", "", "und"),
])
TRACKS = mkv.parse_tracks(CANNED)
by_id = {t["id"]: t for t in TRACKS}

# ---- rozbor
check([t["id"] for t in TRACKS] == [0, 1, 2, 3, 4, 5], "rozbor: stopy video, zvuk, titulky; tlačidlá sa vynechajú")
check(by_id[1]["lang"] == "sk" and by_id[2]["lang"] == "en" and by_id[3]["lang"] == "cs" and by_id[0]["lang"] == "und", "rozbor: 3-písmenové jazyky na 2-písmenové")
check(by_id[1]["detail"] == "5.1" and by_id[2]["detail"] == "stereo" and by_id[0]["detail"] == "1920×1080", "rozbor: podrobnosti (kanály, rozlíšenie)")
check(by_id[1]["default"] and by_id[1]["name"] == "Dabing" and by_id[3]["forced"] and not by_id[2]["default"], "rozbor: predvolená a vynútená")
ietf = mkv.parse_tracks(canned([{"id": 0, "type": "audio", "codec": "AAC", "properties": {"language": "eng", "language_ietf": "cs-CZ"}}]))
check(ietf[0]["lang"] == "cs", "rozbor: language_ietf má prednosť pred language")
hostile = mkv.parse_tracks(canned([
    track(0, "audio", "AAC\u202e\x1b[31m", "A_AAC", "en\x00g/../x", "<b>Film</b>\n\r\t\u202eevil" + "x" * 500),
    {"id": "1", "type": "audio"}, {"id": True, "type": "audio"}, {"id": -3, "type": "audio"}, {"id": 0, "type": "audio"},
    [], "x", None, {"id": 9, "type": "subtitles", "properties": "zle", "codec": 5},
    {"id": 10, "type": "subtitles", "properties": {"language": ["x"], "track_name": {"a": 1}, "audio_channels": "9", "default_track": "true"}},
]))
check([t["id"] for t in hostile] == [0, 9, 10], "nepriateľský JSON: zlé id, duplicity a nie-objekty sa preskočia")
check("\x1b" not in hostile[0]["codec"] and "\u202e" not in hostile[0]["codec"] and "\u202e" not in hostile[0]["name"]
      and "\n" not in hostile[0]["name"] and len(hostile[0]["name"]) <= 200 and hostile[0]["name"].startswith("<b>Film</b>"),
      "nepriateľský JSON: riadiace a bidi znaky preč, názov skrátený (HTML ostáva obyčajný text)")
check(hostile[0]["lang"] == "und" and hostile[1]["codec"] == "?" and hostile[2]["name"] == "" and not hostile[2]["default"], "nepriateľský JSON: zlé typy polí dajú predvolené hodnoty")
for bad, what in (("", "prázdny"), ("{", "rozbitý"), ("[]", "pole"), ("null", "null"), ("{}", "bez container"),
                  (canned([], True), "bez stôp"), (canned([track(0, "video")], False), "nerozpoznaný"), ("[" * 100000, "hlboké vnorenie"),
                  (json.dumps({"container": {"recognized": True}, "tracks": "x"}), "tracks nie je pole")):
    try:
        mkv.parse_tracks(bad)
        check(False, f"rozbor: {what} má dať chybu")
    except mkv.MkvError:
        check(True, f"rozbor: {what} dá čitateľnú chybu")
check(mkv.is_mkv("/a/B.MKV") and mkv.is_mkv("x.webm") and mkv.is_mkv("x.mka") and mkv.is_mkv("x.mks") and not mkv.is_mkv("x.mp4") and not mkv.is_mkv("mkv"), "prípony: mkv, mka, mks, webm (aj veľké)")

# ---- príkazy
SRC = os.path.abspath("/tmp/film.mkv")
a = mkv.remux_args("mkvmerge", SRC, "/tmp/o.mkv", TRACKS, {0, 1, 2, 3, 4, 5}, {1})
check(a[:4] == ["mkvmerge", "--gui-mode", "-o", "/tmp/o.mkv"] and a[-1] == SRC, "remux: začiatok a film na konci")
check(a[4:] == ["--video-tracks", "0", "--audio-tracks", "1,2", "--subtitle-tracks", "3,4,5",
                "--default-track-flag", "1:1", "--default-track-flag", "2:0",
                "--default-track-flag", "3:0", "--default-track-flag", "4:0", "--default-track-flag", "5:0", SRC], "remux: všetko ponechané, predvolený zvuk 1")
a = mkv.remux_args("mkvmerge", SRC, "/o", TRACKS, {0, 2, 4}, {4})
check("--audio-tracks" in a and a[a.index("--audio-tracks") + 1] == "2" and "--subtitle-tracks" in a and a[a.index("--subtitle-tracks") + 1] == "4"
      and "2:1" in a and "4:1" in a and "1:0" not in a and "3:0" not in a, "remux: zmazaný zvuk 1 a titulky 3 a 5; prvý ponechaný zvuk je predvolený, titulky podľa výberu")
a = mkv.remux_args("mkvmerge", SRC, "/o", TRACKS, {0, 1, 2}, {2})
check("--no-subtitles" in a and "--subtitle-tracks" not in a, "remux: bez titulkov → --no-subtitles")
check("1:0" in a and "2:1" in a, "remux: zmena predvoleného zvuku")
a = mkv.remux_args("mkvmerge", SRC, "/o", TRACKS, {0, 3}, set())
check("--no-audio" in a and "--audio-tracks" not in a and "3:0" in a and not any(x.startswith(("1:", "2:")) for x in a), "remux: bez zvuku → --no-audio; titulky bez predvolenej majú 0")
a = mkv.remux_args("mkvmerge", SRC, "/o", TRACKS, {1}, {1})
check("--no-video" in a and "--no-subtitles" in a, "remux: video sa dá vynechať (--no-video)")
audio_only = mkv.parse_tracks(canned([track(0, "audio", "AAC", "A_AAC", "eng")]))
a = mkv.remux_args("mkvmerge", SRC, "/o", audio_only, {0}, set())
check("--video-tracks" not in a and "--no-video" not in a and "0:1" in a, "remux: druh, ktorý film nemá, sa nespomenie")
a = mkv.remux_args("mkvmerge", "-film.mkv", "/o", TRACKS, {0}, set())
check(a[-1] == os.path.abspath("-film.mkv") and not a[-1].startswith("-"), "cesta k filmu je vždy absolútna, nezačne pomlčkou")
ex = mkv.extract_args("mkvextract", SRC, [(3, "/t/f.cs.srt"), (4, "/t/f.en.sup")])
check(ex == ["mkvextract", "--gui-mode", "tracks", SRC, "3:/t/f.cs.srt", "4:/t/f.en.sup"], "extract: príkaz")

# ---- mená
tmp = Path(tempfile.mkdtemp(prefix="rsc-mkv-test-"))
try:
    film = tmp / "Film (2020).MKV"
    film.write_bytes(b"x")
    out1 = mkv.free_output(str(film))
    check(os.path.basename(out1) == "Film (2020) (upravené).mkv" and os.path.dirname(out1) == str(tmp), "meno: „<názov> (upravené).mkv“ vedľa originálu, prípona malými")
    Path(out1).write_bytes(b"1")
    out2 = mkv.free_output(str(film))
    Path(out2).write_bytes(b"2")
    out3 = mkv.free_output(str(film))
    check([os.path.basename(p) for p in (out2, out3)] == ["Film (2020) (upravené 2).mkv", "Film (2020) (upravené 3).mkv"], "meno: ďalšie voľné (upravené 2), 3")
    check(Path(out1).read_bytes() == b"1" and film.read_bytes() == b"x", "meno: nič sa neprepísalo")
    virtual = os.path.abspath("/x/a")   # vo Windowse C:\\x\\a
    check(mkv.free_output(virtual + ".mkv", exists=lambda p: p == virtual + " (upravené).mkv") == virtual + " (upravené 2).mkv", "meno: kontrola existencie sa dá podhodiť")
    # publikovanie: cudzí súbor na cieľovom mene sa neprepíše
    part = tmp / "p.part.mkv"
    part.write_bytes(b"new")
    target = tmp / "Film (2020) (upravené 4).mkv"
    target.write_bytes(b"stranger")
    final = mkv._publish(str(part), str(target))
    check(final != str(target) and target.read_bytes() == b"stranger" and Path(final).read_bytes() == b"new" and not part.exists(), "publikovanie: obsadené meno sa neprepíše, nájde sa ďalšie")

    # titulky
    srcs = tmp / "m.mkv"
    srcs.write_bytes(b"x")
    two = mkv.parse_tracks(canned([track(1, "subtitles", "SRT", "S_TEXT/UTF8", "eng"), track(2, "subtitles", "SRT", "S_TEXT/UTF8", "eng"),
                                    track(3, "subtitles", "SRT", "S_TEXT/UTF8", "eng", None, False, True), track(4, "subtitles", "ASS", "S_TEXT/ASS", "cze"),
                                    track(5, "subtitles", "PGS", "S_HDMV/PGS", "ger"), track(6, "subtitles", "Vob", "S_VOBSUB", "fre"),
                                    track(7, "subtitles", "?", "S_NEZNAMY", "und"), track(8, "subtitles", "SRT", "S_TEXT/WEBVTT", "ru/../x"),
                                    track(9, "audio", "AAC", "A_AAC", "eng")]))
    names = [os.path.basename(p) for _, p in mkv.subtitle_targets(str(srcs), two, {1, 2, 3, 4, 5, 6, 7, 8, 9})]
    check(names == ["m.en.srt", "m.en.2.srt", "m.en.forced.srt", "m.cs.ass", "m.de.sup", "m.fr.idx", "m.und.sub", "m.und.vtt"],
          f"titulky: mená podľa jazyka a kodeku, kolízie v dávke majú .2, zvuk sa nezoberie ({names})")
    (tmp / "m.en.srt").write_text("old")
    (tmp / "m.fr.sub").write_text("old")
    names = [os.path.basename(p) for _, p in mkv.subtitle_targets(str(srcs), two, {1, 2, 6})]
    check(names == ["m.en.2.srt", "m.en.3.srt", "m.fr.2.idx"], f"titulky: existujúci súbor (aj sprievodný .sub) sa nikdy neprepíše ({names})")
    check(mkv.subtitle_targets(str(srcs), two, set()) == [] and mkv.subtitle_targets(str(srcs), two, {9}) == [], "titulky: bez výberu nič")

    # priebeh
    check(mkv.parse_gui_line("#GUI#progress 42%") == ("progress", 42) and mkv.parse_gui_line("#GUI#progress 100%") == ("progress", 100)
          and mkv.parse_gui_line("#GUI#progress 900%") == ("progress", 100) and mkv.parse_gui_line("#GUI#progress abc%") is None
          and mkv.parse_gui_line("#GUI#warning Pozor\x1b[1m") == ("warning", "Pozor[1m") and mkv.parse_gui_line("#GUI#error Zle") == ("error", "Zle")
          and mkv.parse_gui_line("Using the demultiplexer") is None, "priebeh: riadky #GUI#progress, warning, error")

    # falošné mkvmerge / mkvextract (POSIX shell skripty)
    if POSIX:
        def fake(name: str, body: str) -> str:
            path = tmp / name
            path.write_text("#!/bin/sh\n" + body)
            path.chmod(path.stat().st_mode | stat.S_IXUSR)
            return str(path)
        # -o je tretí argument (po --gui-mode); výstup sa zapíše hneď a potom sa „pracuje“
        slow = fake("slow-mkvmerge", 'out="$3"\necho partial > "$out"\nfor i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do echo "#GUI#progress $((i*5))%"; sleep 0.25; done\n')
        seen: list[int] = []
        cancel = threading.Event()
        threading.Timer(0.8, cancel.set).start()
        t0 = time.time()
        res = mkv.remux(slow, str(film), TRACKS, {0, 1}, {1}, seen.append, cancel)
        check(res["cancelled"] and not res["ok"] and time.time() - t0 < 4 and seen and seen == sorted(seen), "zrušenie: beh sa ukončí rýchlo a priebeh rastie")
        left = sorted(p.name for p in tmp.iterdir() if ".part" in p.name or p.name.startswith(".rsc-mkv-"))
        check(left == [], f"zrušenie: čiastočný súbor sa zmazal ({left})")
        fail = fake("fail-mkvmerge", 'echo partial > "$3"\necho "#GUI#error Disk je plný"\necho "#GUI#warning Varovanie 1"\nexit 2\n')
        before = sorted(p.name for p in tmp.iterdir())
        res = mkv.remux(fail, str(film), TRACKS, {0, 1}, {1}, None, None)
        check(not res["ok"] and "Disk je plný" in res["error"] and res["warnings"] == ["Varovanie 1"] and sorted(p.name for p in tmp.iterdir()) == before,
              "chyba: text z mkvmerge sa ukáže a čiastočný súbor sa zmazal")
        warn = fake("warn-mkvmerge", 'echo data > "$3"\necho "#GUI#progress 100%"\necho "#GUI#warning Pozor"\nexit 1\n')
        res = mkv.remux(warn, str(film), TRACKS, {0, 1}, {1}, None, None)
        check(res["ok"] and res["warnings"] == ["Pozor"] and len(res["paths"]) == 1 and Path(res["paths"][0]).read_bytes() == b"data\n"
              and os.path.basename(res["paths"][0]) == "Film (2020) (upravené 5).mkv" and not any(".part" in p.name or p.name.startswith(".rsc-mkv-") for p in tmp.iterdir()),
              "kód 1 (varovanie) je úspech: nový súbor má voľné meno a čiastočný zmizol")
        check(film.read_bytes() == b"x", "originál ostal nedotknutý")
        res = mkv.remux(warn, str(film), TRACKS, set(), set(), None, None)
        check(not res["ok"] and res["error"], "remux bez ponechanej stopy sa nespustí")
        missing = mkv.remux(str(tmp / "neexistuje"), str(film), TRACKS, {0}, set(), None, None)
        check(not missing["ok"] and missing["error"] and not any(".part" in p.name or p.name.startswith(".rsc-mkv-") for p in tmp.iterdir()), "chýbajúci program: chyba, nič nezostane")
        # mkvextract: zapíše súbory, potom sa zruší
        exfake = fake("slow-mkvextract", 'shift 3\nfor spec in "$@"; do echo sub > "${spec#*:}"; done\nfor i in 1 2 3 4 5 6 7 8 9 10 11 12; do echo "#GUI#progress $((i*8))%"; sleep 0.25; done\n')
        cancel = threading.Event()
        threading.Timer(0.7, cancel.set).start()
        res = mkv.extract(exfake, str(srcs), two, {1, 4}, None, cancel)
        mine = sorted(p.name for p in tmp.iterdir() if p.name.startswith("m.") and p.name not in ("m.en.srt", "m.fr.sub", "m.mkv"))
        check(res["cancelled"] and mine == [] and (tmp / "m.en.srt").read_text() == "old", f"extract: zrušenie zmaže len súbory tohto behu ({mine})")
        okfake = fake("ok-mkvextract", 'shift 3\nfor spec in "$@"; do echo sub > "${spec#*:}"; done\necho "#GUI#progress 100%"\n')
        res = mkv.extract(okfake, str(srcs), two, {1, 4}, None, None)
        check(res["ok"] and [os.path.basename(p) for p in res["paths"]] == ["m.en.2.srt", "m.cs.ass"], f"extract: hotové súbory ({res['paths']})")
        badfake = fake("bad-mkvextract", 'shift 3\necho x > "${1#*:}"\necho "#GUI#error Nejde to"\nexit 2\n')
        res = mkv.extract(badfake, str(srcs), two, {5}, None, None)
        check(not res["ok"] and "Nejde to" in res["error"] and not (tmp / "m.de.sup").exists(), "extract: chyba zmaže čiastočný súbor")
        res = mkv.extract(okfake, str(srcs), two, set(), None, None)
        check(not res["ok"] and res["error"], "extract bez výberu sa nespustí")
        # symbolické odkazy na cieľových menách: nič sa nezapíše cez odkaz, výsledok dostane ďalšie meno
        def temps() -> list[str]:
            return sorted(p.name for p in tmp.iterdir() if p.name.startswith(".rsc-mkv-"))
        check(temps() == [], f"pracovný priečinok po úspechu, chybe aj zrušení zmizol ({temps()})")
        outside = tmp / "outside.txt"
        outside.write_text("precious")
        gone = tmp / "does-not-exist" / "x.srt"
        for stale in ("m.de.sup", "m.cs.ass"):
            (tmp / stale).unlink(missing_ok=True)
        os.symlink(str(gone), str(tmp / "m.de.sup"))            # visiaci odkaz
        os.symlink(str(outside), str(tmp / "m.cs.ass"))         # odkaz na existujúci cudzí súbor
        names = [os.path.basename(p) for _, p in mkv.subtitle_targets(str(srcs), two, {4, 5})]
        check("m.de.sup" not in names and "m.cs.ass" not in names, f"odkaz (aj visiaci) sa počíta za obsadené meno ({names})")
        res = mkv.extract(okfake, str(srcs), two, {4, 5}, None, None)
        check(res["ok"] and not gone.parent.exists() and outside.read_text() == "precious" and os.path.islink(tmp / "m.de.sup") and os.path.islink(tmp / "m.cs.ass")
              and all(not os.path.islink(p) and Path(p).read_text() == "sub\n" for p in res["paths"]) and temps() == [],
              f"extract: nič sa nezapísalo cez odkaz, výsledok má ďalšie meno ({res['paths']})")
        # odkaz, ktorý vznikne až počas behu (po výbere mien): publikovanie ho neprepíše
        racefake = fake("race-mkvextract", 'shift 3\nfor spec in "$@"; do echo sub > "${spec#*:}"; done\nln -s "$RACE_OUT" "$RACE_LINK"\n')
        os.environ["RACE_OUT"], os.environ["RACE_LINK"] = str(outside), str(tmp / "m.zz.srt")
        zz = [dict(t) for t in two]
        res = mkv.extract(racefake, str(srcs), [{"id": 20, "type": "subtitles", "lang": "zz", "codec_id": "S_TEXT/UTF8", "forced": False}], {20}, None, None)
        check(res["ok"] and outside.read_text() == "precious" and os.path.islink(tmp / "m.zz.srt") and os.path.basename(res["paths"][0]) == "m.zz.2.srt" and temps() == [],
              f"extract: odkaz vzniknutý počas behu sa neprepíše ({res['paths']})")
        # remux: odkazy na meste výstupu
        film_out = mkv.free_output(str(film))
        os.symlink(str(outside), film_out)
        res = mkv.remux(warn, str(film), TRACKS, {0, 1}, {1}, None, None)
        check(res["ok"] and outside.read_text() == "precious" and res["paths"][0] != film_out and temps() == [], "remux: odkaz na mieste výstupu sa neprepíše")
        racemerge = fake("race-mkvmerge", 'echo data > "$3"\nln -s "$RACE_OUT" "$RACE_LINK"\n')
        os.environ["RACE_LINK"] = mkv.free_output(str(film))
        res = mkv.remux(racemerge, str(film), TRACKS, {0, 1}, {1}, None, None)
        check(res["ok"] and outside.read_text() == "precious" and res["paths"][0] != os.environ["RACE_LINK"] and temps() == [], "remux: odkaz vzniknutý počas behu sa neprepíše")
        res = mkv.remux(fail, str(film), TRACKS, {0, 1}, {1}, None, None)
        check(not res["ok"] and temps() == [], "remux: po chybe pracovný priečinok zmizol")
    else:
        print("preskočené: zrušenie a priebeh cez falošné mkvmerge/mkvextract (falošné programy sú shell skripty) (len POSIX)")

    # ---- opravy po bezpečnostnej kontrole
    check(len(mkv.clean("a" + "\u0301" * 10000, 200)) == 200 and mkv.clean("a\u061Cb\ue000c\u200ed") == "abcd", "clean: 10 000 spojovacích znakov sa skráti, U+061C a súkromné znaky preč")
    many = canned([{"id": i, "type": "audio", "codec": "AAC", "properties": {}} for i in range(501)])
    try:
        mkv.parse_tracks(many)
        check(False, "501 stôp sa odmietne")
    except mkv.MkvError as error:
        check(True, f"501 stôp sa odmietne ({error})")
    check(len(mkv.parse_tracks(canned([{"id": i, "type": "audio", "codec": "AAC", "properties": {}} for i in range(500)]))) == 500, "500 stôp prejde")
    for kind in ("AVI", "MPEG-4", "Ogg/OGM", None):
        try:
            mkv.parse_tracks(json.dumps({"container": {"recognized": True, "type": kind}, "tracks": [{"id": 0, "type": "audio"}]}))
            check(False, f"kontajner {kind} sa odmietne")
        except mkv.MkvError:
            check(True, f"kontajner {kind} sa odmietne")
    check(len(mkv.parse_tracks(json.dumps({"container": {"recognized": True, "type": "WebM"}, "tracks": [{"id": 0, "type": "audio"}]}))) == 1, "WebM prejde")
    # VobSub + DVB v tom istom jazyku: rôzne mená vrátane .sub
    pair = [{"id": 10, "type": "subtitles", "lang": "de", "codec_id": "S_VOBSUB", "forced": False},
            {"id": 11, "type": "subtitles", "lang": "de", "codec_id": "S_DVBSUB", "forced": False}]
    for order in (pair, pair[::-1]):
        got = [p for _, p in mkv.subtitle_targets(str(tmp / "v.mkv"), order, {10, 11}, lambda p: False)]
        every = got + [p[:-3] + "sub" for p in got if p.endswith(".idx")]
        check(len(got) == 2 and len({p.lower() for p in every}) == len(every), f"VobSub + DVB: rôzne mená vrátane .sub ({[os.path.basename(p) for p in every]})")
    if POSIX:
        import errno as _errno
        real_link = os.link
        # tvrdý odkaz vznikol, ale zdroj sa nedá zmazať: uverejnenie sa nepovažuje za zlyhané
        rm_src, rm_dst = tmp / "rm-src", tmp / "rm-dst"
        rm_src.write_text("hotovo")
        real_remove = os.remove
        os.remove = lambda *a, **k: (_ for _ in ()).throw(PermissionError(_errno.EACCES, "no"))
        try:
            mkv._link_new(str(rm_src), str(rm_dst))
            check(rm_dst.read_text() == "hotovo", "uverejnenie: zlyhanie zmazania zdroja nie je zlyhanie")
        except OSError:
            check(False, "uverejnenie: zlyhanie zmazania zdroja nie je zlyhanie")
        finally:
            os.remove = real_remove
        # tvrdý odkaz nejde (SMB/FAT): zabratie mena prázdnym súborom a premenovanie naň
        os.link = lambda a, b, **k: (_ for _ in ()).throw(OSError(_errno.ENOTSUP, "no links"))
        try:
            src_a = tmp / "fb-src-a"
            src_a.write_text("hotovo")
            mkv._link_new(str(src_a), str(tmp / "fb-out-a"))
            check((tmp / "fb-out-a").read_text() == "hotovo" and not src_a.exists(), "bez tvrdých odkazov: súbor sa dostal na cieľ, zdroj preč")
            src_b = tmp / "fb-src-b"
            src_b.write_text("druhy")
            (tmp / "fb-taken").write_text("cudzi")
            try:
                mkv._link_new(str(src_b), str(tmp / "fb-taken"))
                check(False, "obsadené meno sa nesmie prepísať")
            except FileExistsError:
                check((tmp / "fb-taken").read_text() == "cudzi" and src_b.exists(), "bez tvrdých odkazov: obsadené meno sa neprepíše")
            os.symlink(str(tmp / "fb-nowhere" / "x"), str(tmp / "fb-dangling"))
            try:
                mkv._link_new(str(src_b), str(tmp / "fb-dangling"))
                check(False, "visiaci odkaz je obsadené meno")
            except FileExistsError:
                check(not (tmp / "fb-nowhere").exists(), "bez tvrdých odkazov: visiaci odkaz je obsadené meno")
            # meno vznikne tesne pred zabratím (po zlyhaní renameat2): neprepíše sa
            real_noreplace = mkv._renameat2_noreplace
            def appears(src, target):
                Path(target).write_text("vznikol medzitym")
                return False
            mkv._renameat2_noreplace = appears
            try:
                mkv._link_new(str(src_b), str(tmp / "fb-race"))
                check(False, "súbor, ktorý vznikol medzitým, sa nesmie prepísať")
            except FileExistsError:
                check((tmp / "fb-race").read_text() == "vznikol medzitym" and src_b.exists(), "súbor, ktorý vznikol medzitým, sa neprepíše")
            finally:
                mkv._renameat2_noreplace = real_noreplace
            # premenovanie zlyhá: zabrané meno sa uvoľní
            real_replace = os.replace
            os.replace = lambda *a, **k: (_ for _ in ()).throw(OSError(_errno.EIO, "io"))
            try:
                mkv._reserve_and_replace(str(src_b), str(tmp / "fb-fail"))
            except OSError:
                pass
            finally:
                os.replace = real_replace
            check(not (tmp / "fb-fail").exists() and src_b.exists(), "zlyhané premenovanie uvoľní zabrané meno")
            # a publikovanie ako celok funguje bez tvrdých odkazov
            src_c = tmp / "fb-src-c.mkv"
            src_c.write_text("film")
            target = mkv._publish(str(src_c), str(tmp / "fb final.mkv"))
            check(Path(target).read_text() == "film" and not src_c.exists(), "publikovanie bez tvrdých odkazov")
        finally:
            os.link = real_link
        if sys.platform.startswith("linux"):
            a, b = tmp / "r2-a", tmp / "r2-b"
            a.write_text("1")
            b.write_text("2")
            try:
                mkv._renameat2_noreplace(str(a), str(b))
                check(False, "renameat2 neprepíše")
            except FileExistsError:
                check(b.read_text() == "2", "renameat2(RENAME_NOREPLACE) neprepíše existujúci súbor")
        # zabudnuté pracovné priečinky: starý označený preč; nový, bez značky, s .keep, s cudzím súborom, vnorený, odkaz, súbor nie
        sweep = tmp / "sweep"
        sweep.mkdir()
        victim = tmp / "victim"
        victim.mkdir()
        (victim / "keep.txt").write_text("x")
        week = time.time() - 7 * 86400
        def marked(name, files=("out.mkv",), marker=True, age=True):
            d = sweep / (".rsc-mkv-" + name)
            d.mkdir()
            if marker:
                (d / ".rsc-mkv-work").write_text("rsc-mkv TOKEN\n")
            for f in files:
                (d / f).write_text("x")
            if age:
                for f in list(files) + ([".rsc-mkv-work"] if marker else []):
                    if not os.path.islink(d / f):
                        os.utime(d / f, (week, week))
                os.utime(d, (week, week))
            return d
        old, fresh, no_marker = marked("old"), marked("new", age=False), marked("nom", marker=False)
        keep = marked("keep")
        (keep / ".keep").write_text("")
        os.utime(keep, (week, week))
        extra, inside, nested = marked("extra", ("out.mkv", "notes.txt")), marked("lnk", ()), marked("nes", ())
        os.symlink(str(victim / "keep.txt"), str(inside / "out.mkv"))
        (nested / "sub").mkdir()
        os.symlink(str(victim), str(sweep / ".rsc-mkv-link"))
        (sweep / ".rsc-mkv-file").write_text("x")
        # L6: priečinok sám je starý, ale výstup v ňom sa ešte mení (úloha beží) → ostane; keď prestane, zmizne
        live = marked("live")
        os.utime(live / "out.mkv", None)
        os.utime(live, (week, week))
        removed = mkv.sweep_stale(str(sweep))
        check(live.exists() and str(live) not in removed, "čistenie: priečinok s čerstvo zapisovaným výstupom (bežiaca úloha) sa nezmazal")
        os.utime(live / "out.mkv", (week, week))
        os.utime(live, (week, week))
        check(str(live) in mkv.sweep_stale(str(sweep)) and not live.exists(), "čistenie: keď sa zápis dávno skončil, priečinok preč")
        removed = [r for r in removed if r != str(live)]
        check(removed == [str(old)] and not old.exists(), f"čistenie: starý označený priečinok preč ({removed})")
        check(all(p.exists() or p.is_symlink() for p in (fresh, no_marker, keep, extra, inside, nested, sweep / ".rsc-mkv-link", sweep / ".rsc-mkv-file")),
              "čistenie: nový, bez značky, s .keep, s cudzím súborom, vnorený, odkaz aj súbor ostali")
        check((victim / "keep.txt").read_text() == "x" and os.path.islink(inside / "out.mkv"), "čistenie: odkaz vnútri sa nenasledoval")
        # výmena priečinka za odkaz tesne pred čistením: cez deskriptory sa odkaz neotvorí (O_NOFOLLOW), cieľ ostane
        if mkv.os.unlink in mkv.os.supports_dir_fd:
            swap = marked("swap")
            shutil.rmtree(swap)
            os.symlink(str(victim), str(swap))
            pfd = os.open(str(sweep), os.O_RDONLY | os.O_DIRECTORY)
            try:
                try:
                    done = mkv._sweep_one_fd(pfd, swap.name, 0, time.time() + 9)
                except OSError:
                    done = False
            finally:
                os.close(pfd)
            check(not done and (victim / "keep.txt").read_text() == "x" and swap.is_symlink(), "čistenie: priečinok vymenený za odkaz sa nedotkne cieľa")
            # značka ako FIFO nezavesí čistenie (O_NONBLOCK + fstat) a priečinok ostane
            fifo = marked("fifo", ("out.mkv",), marker=False)
            os.mkfifo(str(fifo / ".rsc-mkv-work"))
            t0 = time.monotonic()
            removed = mkv.sweep_stale(str(sweep))
            check(time.monotonic() - t0 < 5 and fifo.exists() and str(fifo) not in removed, "čistenie: značka FIFO nezavesí a nič sa nezmaže")
        real_getuid = os.getuid
        os.utime(fresh, (week, week))
        os.getuid = lambda: real_getuid() + 1   # „cudzí“ vlastník
        try:
            removed = mkv.sweep_stale(str(sweep))
        finally:
            os.getuid = real_getuid
        check(removed == [] and fresh.exists(), "čistenie: priečinok iného vlastníka sa nezmaže")
        # zrušenie zabije aj podproces nástroja; dlhý riadok sa nenačíta celý; cancel tesne po skončení zahodí výsledok
        pidfile = tmp / "child.pid"
        spawner = fake("spawner", f'sleep 60 &\necho $! > "{pidfile}"\necho "#GUI#progress 1%"\nwait\n')
        stop = threading.Event()
        res = mkv.run_gui([spawner], lambda v: stop.set(), stop)
        child = int(pidfile.read_text().strip())
        alive = not pid_gone(child)
        check(res[3] and not alive, f"zrušenie zabilo aj podproces (pid {child})")
        if alive:
            os.kill(child, 9)
        flood = fake("flood", 'head -c 3000000 /dev/zero | tr "\\0" "a"\necho\necho "#GUI#progress 77%"\n')
        got: list[int] = []
        res = mkv.run_gui([flood], got.append, None)
        check(res[0] == 0 and got == [77], f"run_gui: obrovský riadok sa zahodí, ďalší sa prečíta ({got})")
        late = threading.Event()
        quick = fake("quick", 'echo "#GUI#progress 100%"\n')
        res = mkv.run_gui([quick], lambda v: late.set(), late)
        check(res[3], "run_gui: zrušenie tesne pred skončením sa neprehliadne")
        res2 = mkv.remux(quick, str(film), TRACKS, {0, 1}, {1}, lambda v: late.set(), late)
        check(res2["cancelled"] and not res2["ok"] and not any(p.name.startswith(".rsc-mkv-") for p in tmp.iterdir()), "remux: výsledok po zrušení sa zahodí")
        # uloženie zlyhá z iného dôvodu než obsadené meno: hotový súbor sa nezmaže
        import errno as _e2
        okmerge = fake("ok-merge2", 'echo hotovy > "$3"\n')
        for f in tmp.glob(film.stem + " (upravené*"):
            f.unlink()
        real_pub = mkv._link_new
        calls = {"n": 0}
        def flaky(a, b):
            calls["n"] += 1
            if calls["n"] == 1:
                raise OSError(_e2.EIO, "io")
            return real_pub(a, b)
        mkv._link_new = flaky
        try:
            res = mkv.remux(okmerge, str(film), TRACKS, {0, 1}, {1}, None, None)
        finally:
            mkv._link_new = real_pub
        rescued = list(tmp.glob(film.stem + " (upravené – nedokončené uloženie*"))
        check(not res["ok"] and len(rescued) == 1 and rescued[0].read_text() == "hotovy\n" and "nedokončené uloženie" in res["error"]
              and not any(p.name.startswith(".rsc-mkv-") for p in tmp.iterdir()), f"remux: hotový súbor dostal viditeľné meno ({res['error']})")
        rescued[0].unlink()
        mkv._link_new = lambda a, b: (_ for _ in ()).throw(OSError(_e2.EIO, "io"))
        try:
            res = mkv.remux(okmerge, str(film), TRACKS, {0, 1}, {1}, None, None)
        finally:
            mkv._link_new = real_pub
        kept_dirs = [p for p in tmp.iterdir() if p.is_dir() and (p / ".keep").exists()]
        check(not res["ok"] and len(kept_dirs) == 1 and (kept_dirs[0] / "out.mkv").read_text() == "hotovy\n" and str(kept_dirs[0]) in res["error"],
              "remux: ak nejde ani záchrana, ostane pracovný priečinok a ohlási sa jeho cesta")
        check(not (kept_dirs[0] / ".rsc-mkv-work").exists(), "ponechaný priečinok nemá značku, čistenie ho nezmaže")
        os.utime(kept_dirs[0], (time.time() - 9 * 86400,) * 2)
        mkv.sweep_stale(str(tmp), now=time.time() + 9 * 86400)
        check((kept_dirs[0] / "out.mkv").read_text() == "hotovy\n", "čistenie: ponechaný priečinok s hotovým súborom prežije")
        shutil.rmtree(kept_dirs[0])
        exfake = fake("ok-extract2", 'shift 3\nfor spec in "$@"; do echo sub > "${spec#*:}"; done\n')
        two_subs = [{"id": 30, "type": "subtitles", "lang": "q1", "codec_id": "S_TEXT/UTF8", "forced": False},
                    {"id": 31, "type": "subtitles", "lang": "q2", "codec_id": "S_TEXT/UTF8", "forced": False}]
        calls["n"] = 0
        def flaky2(a, b):
            calls["n"] += 1
            if calls["n"] == 2:
                raise OSError(_e2.EIO, "io")
            return real_pub(a, b)
        mkv._link_new = flaky2
        try:
            res = mkv.extract(exfake, str(film), two_subs, {30, 31}, None, None)
        finally:
            mkv._link_new = real_pub
        kept_dirs = [p for p in tmp.iterdir() if p.is_dir() and (p / ".keep").exists()]
        check(not res["ok"] and len(res["paths"]) == 1 and Path(res["paths"][0]).exists() and len(kept_dirs) == 1 and (kept_dirs[0] / (film.stem + ".q2.srt")).exists(),
              "extract: zverejnené súbory aj pracovný priečinok ostali")
        for p in res["paths"]:
            os.remove(p)
        shutil.rmtree(kept_dirs[0])
        # `mkvmerge -J`: príliš dlhý výstup sa zabije hneď; zrušenie funguje
        big = fake("big-j", 'head -c 40000000 /dev/zero\nsleep 30\n')
        t0 = time.time()
        try:
            mkv.load_tracks(big, str(film))
            check(False, "-J: obrovský výstup sa odmietne")
        except mkv.MkvError:
            check(time.time() - t0 < 10, f"-J: obrovský výstup sa zabije hneď ({time.time() - t0:.1f} s)")
        hang = fake("hang-j", 'sleep 30\n')
        stop2 = threading.Event()
        threading.Timer(0.5, stop2.set).start()
        t0 = time.time()
        try:
            mkv.load_tracks(hang, str(film), stop2)
            check(False, "-J: zrušenie")
        except mkv.MkvError:
            check(time.time() - t0 < 10, f"-J: zrušenie ukončí čakanie ({time.time() - t0:.1f} s)")
    else:
        print("preskočené: skutočný beh cez falošné nástroje: uverejnenie, práva, odkazy (falošné programy sú shell skripty) (len POSIX)")

    # skutočný beh
    merge, extract_tool, ffmpeg = shutil.which("mkvmerge"), shutil.which("mkvextract"), shutil.which("ffmpeg")
    if merge and extract_tool and ffmpeg:
        (tmp / "a.srt").write_text("1\n00:00:00,000 --> 00:00:01,000\nAhoj\n\n")
        (tmp / "b.srt").write_text("1\n00:00:00,000 --> 00:00:01,000\nHello\n\n")
        real = tmp / "real.mkv"
        made = subprocess.run([ffmpeg, "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=d=2:s=64x48:r=10", "-f", "lavfi", "-i", "sine=d=2",
                               "-f", "lavfi", "-i", "sine=f=300:d=2", "-i", str(tmp / "a.srt"), "-i", str(tmp / "b.srt"),
                               "-map", "0", "-map", "1", "-map", "2", "-map", "3", "-map", "4", "-c:v", "mpeg4", "-c:a", "aac", "-c:s", "srt",
                               "-metadata:s:a:0", "language=slk", "-metadata:s:a:1", "language=eng", "-metadata:s:s:0", "language=slo",
                               "-metadata:s:s:1", "language=eng", str(real)], capture_output=True)
        if made.returncode != 0:
            check(False, "skutočný beh: ffmpeg nevyrobil skúšobný MKV: " + made.stderr.decode()[-200:])
        else:
            tracks = mkv.load_tracks(merge, str(real))
            check([t["type"] for t in tracks] == ["video", "audio", "audio", "subtitles", "subtitles"] and tracks[1]["lang"] == "sk", "skutočný beh: mkvmerge -J prečítaný")
            seen = []
            res = mkv.remux(merge, str(real), tracks, {0, 2, 3}, {2}, seen.append, None)
            check(res["ok"] and os.path.basename(res["paths"][0]) == "real (upravené).mkv" and seen and seen[-1] == 100, f"skutočný beh: remux ({res['error']})")
            after = mkv.load_tracks(merge, res["paths"][0])
            check([(t["type"], t["lang"]) for t in after] == [("video", "und"), ("audio", "en"), ("subtitles", "sk")] and after[1]["default"] and not after[2]["default"],
                  f"skutočný beh: výsledok má len ponechané stopy a predvolený zvuk ({[(t['type'], t['lang'], t['default']) for t in after]})")
            res = mkv.remux(merge, str(real), tracks, {0, 1}, set(), None, None)
            check(os.path.basename(res["paths"][0]) == "real (upravené 2).mkv" and (tmp / "real (upravené).mkv").exists(), "skutočný beh: druhý beh nepremaže prvý")
            res = mkv.extract(extract_tool, str(real), tracks, {3, 4}, None, None)
            check(res["ok"] and [os.path.basename(p) for p in res["paths"]] == ["real.sk.srt", "real.en.srt"] and "Ahoj" in (tmp / "real.sk.srt").read_text(),
                  f"skutočný beh: titulky zvlášť ({res['paths']} {res['error']})")
            res = mkv.extract(extract_tool, str(real), tracks, {3}, None, None)
            check(res["ok"] and os.path.basename(res["paths"][0]) == "real.sk.2.srt", "skutočný beh: druhé uloženie neprepíše prvé")
            (tmp / "junk.mkv").write_bytes(os.urandom(2000))
            try:
                mkv.load_tracks(merge, str(tmp / "junk.mkv"))
                check(False, "skutočný beh: textový súbor nie je video")
            except mkv.MkvError:
                check(True, "skutočný beh: súbor, ktorý nie je video, dá čitateľnú chybu")
    else:
        print("skip  skutočný beh: chýba mkvmerge/mkvextract alebo ffmpeg")

    # ---- viac filmov naraz: čisté funkcie (jazyky, výber stôp, preskočenie)
    def parsed(tracks):
        return mkv.parse_tracks(canned(tracks))
    film1 = parsed([track(0, "video", "AVC", "V_MPEG4/ISO/AVC"), track(1, "audio", "AAC", "A_AAC", "slo", None, True), track(2, "audio", "AC-3", "A_AC3", "eng"),
                    track(3, "subtitles", "SRT", "S_TEXT/UTF8", "cze", None, False, True), track(4, "subtitles", "SRT", "S_TEXT/UTF8", "eng", None, True),
                    track(5, "subtitles", "SRT", "S_TEXT/UTF8", "ger")])
    film2 = parsed([track(0, "video", "AVC", "V_MPEG4/ISO/AVC"), track(1, "audio", "AAC", "A_AAC", "ger", None, True)])
    film3 = parsed([track(0, "video", "AVC", "V_MPEG4/ISO/AVC"), track(1, "audio", "AAC", "A_AAC", "eng", None, True), track(2, "audio", "AAC", "A_AAC", "eng"),
                    track(3, "subtitles", "SRT", "S_TEXT/UTF8", "eng")])
    langs = mkv.batch_languages([film1, film2, film3])
    check(langs["audio"] == [("en", 2), ("de", 1), ("sk", 1)] and langs["subtitles"] == [("en", 2), ("cs", 1), ("de", 1)],
          f"dávka: zjednotenie jazykov s počtom filmov (dve stopy jedného jazyka v jednom filme sa rátajú raz) ({langs})")
    check(mkv.batch_languages([]) == {"audio": [], "subtitles": []}, "dávka: bez filmov nie sú jazyky")
    plan = mkv.batch_plan(film1, {"sk", "en"}, {"en"}, "en", True)
    check(plan["keep"] == {0, 1, 2, 4} and plan["defaults"] == {2, 4} and plan["skip"] == "" and plan["changes"],
          f"dávka: výber podľa jazyka, predvolený zvuk je anglický, predvolené titulky ostanú ({plan})")
    plan = mkv.batch_plan(film1, {"sk", "en"}, {"en"}, None, True)
    check(plan["defaults"] == {1, 4}, "dávka: bez predvoleného jazyka ostane pôvodná predvolená stopa")
    plan = mkv.batch_plan(film1, {"en"}, set(), "sk", True)
    check(plan["keep"] == {0, 2} and plan["defaults"] == {2}, "dávka: jazyk predvoleného zvuku film nemá → prvá ponechaná stopa; titulky preč")
    plan = mkv.batch_plan(film3, {"en"}, {"en"}, "en", True)
    check(plan["keep"] == {0, 1, 2, 3} and plan["defaults"] == {1} and not plan["changes"], "dávka: nič sa neodstráni ani nezmení → bez zmeny")
    plan = mkv.batch_plan(film2, {"sk", "en"}, {"en"}, "en", True)
    check(plan["skip"] != "" and plan["keep"] == {0}, "dávka: film, z ktorého by neostal žiadny zvuk, sa preskočí")
    only_video = parsed([track(0, "video", "AVC", "V_MPEG4/ISO/AVC")])
    check(mkv.batch_plan(only_video, set(), set(), None, False)["skip"] != "", "dávka: nič by neostalo → preskočiť")
    only_subs = parsed([track(0, "subtitles", "SRT", "S_TEXT/UTF8", "eng"), track(1, "subtitles", "SRT", "S_TEXT/UTF8", "cze")])
    plan = mkv.batch_plan(only_subs, set(), {"en"}, None, True)
    check(plan["skip"] == "" and plan["keep"] == {0} and plan["changes"], "dávka: súbor len s titulkami nemá zvuk, takže sa nepreskakuje")
    plan = mkv.batch_plan(film1, {"sk", "en"}, {"en"}, "en", False)
    check(0 not in plan["keep"], "dávka: bez „ponechať video“ video odpadne")

    # ---- viac filmov naraz: beh s falošnými nástrojmi
    if POSIX:
        bdir = tmp / "batch"
        bdir.mkdir()

        def batch_tool(name: str, delay: str) -> str:
            tool = bdir / name
            (bdir / (name + ".json")).write_text(canned([
                track(0, "video", "AVC", "V_MPEG4/ISO/AVC"), track(1, "audio", "AAC", "A_AAC", "slo", None, True), track(2, "audio", "AC-3", "A_AC3", "eng"),
                track(3, "subtitles", "SRT", "S_TEXT/UTF8", "cze", None, False, True), track(4, "subtitles", "SRT", "S_TEXT/UTF8", "eng", None, True)]))
            (bdir / (name + ".silent")).write_text(canned([track(0, "video", "AVC", "V_MPEG4/ISO/AVC"), track(1, "audio", "AAC", "A_AAC", "ger", None, True)]))
            tool.write_text('#!/bin/sh\nif [ "$1" = "-J" ]; then case "$2" in *silent*) cat "$0.silent";; *) cat "$0.json";; esac; exit 0; fi\n'
                            'echo "$@" >> "$0.log"\nout="$3"\nfor last; do :; done\n'
                            'case "$last" in *bad*) echo "#GUI#error Rozbite"; exit 2;; esac\n'
                            'echo data > "$out"\nfor i in 1 2 3 4; do echo "#GUI#progress $((i*25))%"; sleep ' + delay + '; done\n')
            tool.chmod(tool.stat().st_mode | stat.S_IXUSR)
            return str(tool)
        bmerge = batch_tool("bmerge", "0.05")
        bextract = fake("bextract", 'shift 3\nfor spec in "$@"; do echo sub > "${spec#*:}"; done\necho "#GUI#progress 100%"\n')
        films = []
        for name in ("a.mkv", "b silent.mkv", "c.mkv"):
            (bdir / name).write_bytes(b"x")
            films.append(str(bdir / name))
        opts = {"audio": {"sk", "en"}, "subtitles": {"en"}, "default_audio": "en", "keep_video": True, "extract_subs": False}
        marks: list[tuple[int, str]] = []
        res = mkv.run_batch(bmerge, bextract, films, opts, lambda p, t: marks.append((p, t)), None)
        check([i["status"] for i in res["items"]] == ["done", "skipped", "done"] and res["done"] == 2 and res["skipped"] == 1 and res["failed"] == 0 and res["ok"],
              f"dávka: dva filmy hotové, jeden bez zvuku preskočený ({[i['status'] for i in res['items']]} {res['items'][1]['reason']})")
        check(res["items"][1]["reason"] != "" and (bdir / "a (upravené).mkv").exists() and (bdir / "c (upravené).mkv").exists()
              and not (bdir / "b silent (upravené).mkv").exists() and (bdir / "a.mkv").read_bytes() == b"x", "dávka: nové súbory vedľa originálov, preskočený nemá výstup, originál nezmenený")
        percents = [p for p, _t in marks]
        check(percents == sorted(percents) and percents[-1] == 100 and any(t.startswith("1/3: a.mkv") for _p, t in marks) and any(t.startswith("3/3: c.mkv") for _p, t in marks),
              f"dávka: priebeh rastie do 100 a nesie „n/m: názov“ ({percents[:3]}…{percents[-2:]})")
        log = (bdir / "bmerge.log").read_text().splitlines()
        check(len(log) == 2 and "--audio-tracks 1,2" in log[0] and "--subtitle-tracks 4" in log[0] and "--default-track-flag 2:1" in log[0] and "--default-track-flag 1:0" in log[0],
              f"dávka: mkvmerge dostal výber podľa jazyka a predvolený anglický zvuk ({log[0] if log else ''})")
        res = mkv.run_batch(bmerge, bextract, films[:1], {**opts, "extract_subs": True}, None, None)
        check(res["done"] == 1 and (bdir / "a.en.srt").exists() and any(p.endswith("a.en.srt") for p in res["paths"]), f"dávka: titulky sa uložia aj zvlášť ({res['paths']})")
        res = mkv.run_batch(bmerge, bextract, [films[0], films[2]], {"audio": {"sk", "en"}, "subtitles": {"cs", "en"}, "default_audio": None, "keep_video": True, "extract_subs": False}, None, None)
        check(res["skipped"] == 2 and res["done"] == 0 and res["ok"] and all(i["reason"] for i in res["items"]),
              f"dávka: keď sa na filme nič nemení, nový súbor sa nerobí ({[i['status'] for i in res['items']]})")
        # chyba jedného filmu nezastaví ostatné
        (bdir / "bad.mkv").write_bytes(b"x")
        res = mkv.run_batch(bmerge, bextract, [str(bdir / "bad.mkv"), films[0]], opts, None, None)
        check([i["status"] for i in res["items"]] == ["failed", "done"] and "Rozbite" in res["items"][0]["reason"] and not res["ok"] and res["failed"] == 1,
              f"dávka: zlyhaný film sa nahlási a ostatné pokračujú ({[i['status'] for i in res['items']]})")
        # zrušenie uprostred: hotový film ostane, zvyšné sa nespracujú
        before = sorted(p.name for p in bdir.iterdir())
        cancel_mid = threading.Event()
        res = mkv.run_batch(bmerge, bextract, [films[0], films[2], films[0]], opts, lambda p, t: cancel_mid.set() if t.startswith("2/3") else None, cancel_mid)
        check(res["cancelled"] and [i["status"] for i in res["items"]] == ["done", "cancelled", "cancelled"] and not res["ok"] and len(res["paths"]) == 1,
              f"dávka: zrušenie zastaví aktuálny aj zvyšné, hotový film ostane ({[i['status'] for i in res['items']]})")
        after = sorted(p.name for p in bdir.iterdir())
        check(len(after) == len(before) + 1 and not any(n.startswith(".rsc-mkv-") for n in after), f"dávka: po zrušení nezostali čiastočné súbory ({set(after) - set(before)})")
        slowmerge = batch_tool("slowmerge", "0.3")
        cancel_now = threading.Event()
        threading.Timer(0.4, cancel_now.set).start()
        t0 = time.time()
        res = mkv.run_batch(slowmerge, bextract, [films[0], films[2]], opts, None, cancel_now)
        check(res["cancelled"] and time.time() - t0 < 4 and [i["status"] for i in res["items"]] == ["cancelled", "cancelled"] and not res["paths"],
              f"dávka: zrušenie počas filmu ho prerušilo ({[i['status'] for i in res['items']]})")
        check(not any(n.startswith(".rsc-mkv-") for n in os.listdir(bdir)), "dávka: po zrušení počas filmu nič nezostalo")
    else:
        print("preskočené: viac filmov naraz (falošné programy sú shell skripty) (len POSIX)")
    # ---- kolo 3: práva výsledku, miesto na disku, zrušenie signálom, bežiaca úloha
    if POSIX:
        r3 = tmp / "r3"
        r3.mkdir()

        def fake3(name: str, body: str) -> str:
            path = r3 / name
            path.write_text("#!/bin/sh\n" + body)
            path.chmod(path.stat().st_mode | stat.S_IXUSR)
            return str(path)
        quick_merge = fake3("quick-merge", 'echo hotovy > "$3"\necho "#GUI#progress 100%"\n')
        quick_extract = fake3("quick-extract", 'shift 3\nfor spec in "$@"; do echo sub > "${spec#*:}"; done\n')

        # L2: výsledok má práva originálu (bez x), nie podľa umask; zlyhanie chmod úlohu nezruší
        private = r3 / "tajny.mkv"
        private.write_bytes(b"x")
        os.chmod(private, 0o600)
        old_mask = os.umask(0o022)
        try:
            res = mkv.remux(quick_merge, str(private), TRACKS, {0, 1}, {1}, None, None)
            check(res["ok"] and stat.S_IMODE(os.stat(res["paths"][0]).st_mode) == 0o600, "práva: upravený film z 0600 originálu je 0600, nie 0644 podľa umask")
            os.chmod(private, 0o640)
            res = mkv.extract(quick_extract, str(private), TRACKS, {3, 4}, None, None)
            check(res["ok"] and all(stat.S_IMODE(os.stat(p).st_mode) == 0o640 for p in res["paths"]) and len(res["paths"]) == 2, "práva: uložené titulky majú práva originálu (0640)")
            real_chmod = os.chmod
            os.chmod = lambda *a, **k: (_ for _ in ()).throw(PermissionError(1, "FAT"))
            try:
                res = mkv.remux(quick_merge, str(private), TRACKS, {0, 1}, {1}, None, None)
            finally:
                os.chmod = real_chmod
            check(res["ok"] and os.path.isfile(res["paths"][0]), "práva: zlyhanie chmod (FAT, sieťový disk) úlohu nezruší")
        finally:
            os.umask(old_mask)

        # L3: miesto na disku. Horná hranica výstupu je známa len keď sa žiadna stopa neodstráni; inak stráži priebeh a jasná chyba.
        class Usage:
            def __init__(self, free: int, total: int = 10**12):
                self.free, self.total, self.used = free, total, 0
        real_usage = shutil.disk_usage
        every = set(by_id)
        ran = r3 / "ran.txt"
        probe = fake3("probe-merge", f'echo x >> "{ran}"\necho hotovy > "$3"\necho "#GUI#progress 100%"\n')

        def run_with(free: int, total: int, keep: set, tool: str = probe):
            if ran.exists():
                ran.unlink()
            shutil.disk_usage = lambda folder: Usage(free, total)
            try:
                return mkv.remux(tool, str(private), TRACKS, keep, {1}, None, None)
            finally:
                shutil.disk_usage = real_usage
        check(mkv.output_bound(1000, TRACKS, every) is not None and mkv.output_bound(1000, TRACKS, {0, 1}) is None, "miesto: horná hranica len keď sa nič neodstráni")
        res = run_with(1 << 20, 10**12, every)
        check(not res["ok"] and "voľného miesta" in res["error"] and not ran.exists() and not [p for p in r3.iterdir() if p.name.startswith(".rsc-mkv-")],
              f"miesto: nič sa neodstraňuje a voľné miesto je pod hranicou → odmietnuté pred spustením ({res['error'][:60]})")
        res = run_with(0, 10**12, every)
        check(not res["ok"] and "voľného miesta" in res["error"] and not ran.exists(), "miesto: celkom > 0 a voľné 0 je naozaj plný disk → odmietnuté")
        res = run_with(0, 0, every)
        check(res["ok"] and ran.exists(), "miesto: pripojenie s celkovou veľkosťou 0 = neznáme → nekontroluje sa, úprava prebehne")
        shutil.disk_usage = lambda folder: (_ for _ in ()).throw(OSError(5, "I/O"))
        try:
            res = mkv.remux(probe, str(private), TRACKS, every, {1}, None, None)
        finally:
            shutil.disk_usage = real_usage
        check(res["ok"], "miesto: chyba disk_usage = neznáme → úprava prebehne")
        res = run_with(20 << 20, 10**12, {0, 1})
        check(res["ok"] and ran.exists(), "miesto: keď sa stopy odstraňujú, hranicu nepoznáme → úprava, ktorá by sa zmestila, sa neodmietne")
        # poistka počas behu a jasná chyba pri plnom disku
        slow_progress = fake3("slow-progress", f'echo "$$" > "{r3}/tool.pid"\necho partial > "$3"\nfor i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do echo "#GUI#progress $((i*5))%"; sleep 0.25; done\n')
        t0 = time.time()
        res = run_with(1 << 20, 10**12, {0, 1}, slow_progress)
        check(not res["ok"] and not res["cancelled"] and "došlo voľné miesto" in res["error"] and time.time() - t0 < 3
              and pid_gone(int((r3 / "tool.pid").read_text())) and not [p for p in r3.iterdir() if p.name.startswith(".rsc-mkv-")],
              f"miesto: počas behu klesne voľné miesto pod rezervu → nástroj sa zastaví, čiastočný súbor preč ({res['error'][:50]})")
        # dokončený výstup sa nezahodí, keď poistka zareagovala na posledný riadok priebehu a nástroj hneď skončil sám
        published = 0
        for _ in range(5):
            res = run_with(1 << 20, 10**12, {0, 1}, quick_merge)
            published += bool(res["ok"] and not res["cancelled"] and res["paths"] and os.path.isfile(res["paths"][0]))
        check(published == 5, f"miesto: nástroj, čo skončil sám (kód 0) hneď po poslednom riadku priebehu, má výsledok zverejnený ({published}/5)")
        full_flag, user_flag = threading.Event(), threading.Event()
        full_flag.set()
        late = mkv.run_gui([quick_merge, "x", "y", str(r3 / "late-out.mkv")], None, mkv._Either(None, full_flag))
        check(late[0] == 0 and late[3] is False, "run_gui: poistka (nie používateľ) nastavená po skončení nástroja nič nezahodí")
        late = mkv.run_gui([quick_merge, "x", "y", str(r3 / "late-out2.mkv")], None, mkv._Either(user_flag, threading.Event()))
        user_flag.set()
        late = mkv.run_gui([quick_merge, "x", "y", str(r3 / "late-out3.mkv")], None, mkv._Either(user_flag, threading.Event()))
        check(late[3] is True, "run_gui: zrušenie používateľom tesne po skončení výsledok zahodí (ako doteraz)")
        enospc = fake3("enospc-merge", 'echo partial > "$3"\necho "#GUI#error write error"\nexit 2\n')
        res = run_with(1 << 20, 10**12, {0, 1}, enospc)
        check(not res["ok"] and "došlo voľné miesto" in res["error"], "miesto: mkvmerge zlyhá pri plnom disku → jasná chyba, nie len „write error“")
        res = run_with(10**11, 10**12, {0, 1}, enospc)
        check(not res["ok"] and "write error" in res["error"], "miesto: iná chyba mkvmerge pri dosť voľnom mieste ostane pôvodná")

        # macOS (APFS): údaj o voľnom mieste nie je dôkaz → žiadne odmietnutie ani poistka; rozhodne chyba nástroja, ktorú poznáme podľa textu
        mkv.DISK_FIGURE_RELIABLE = False
        try:
            check(mkv.free_space(str(r3)) is None, "miesto (macOS): údaj sa nepoužije")
            res = run_with(0, 10**12, every)
            check(res["ok"] and ran.exists(), "miesto (macOS): zdanlivo plný disk nič neodmietne")
            res = run_with(1 << 20, 10**12, {0, 1}, slow_progress)
            check(res["ok"], "miesto (macOS): zdanlivo plný disk nezastaví bežiacu úpravu")
            enospc_text = fake3("enospc-text", 'echo partial > "$3"\necho "#GUI#error Error writing to the output file: No space left on device"\nexit 2\n')
            res = run_with(10**11, 10**12, {0, 1}, enospc_text)
            check(not res["ok"] and "došlo voľné miesto" in res["error"], "miesto (macOS): chyba nástroja „No space left on device“ dá jasnú hlášku o plnom disku")
            res = run_with(10**11, 10**12, {0, 1}, enospc)
            check(not res["ok"] and "write error" in res["error"], "miesto (macOS): iná chyba nástroja ostane pôvodná")
        finally:
            mkv.DISK_FIGURE_RELIABLE = True
        check(mkv.looks_disk_full("Error: No space left on device") and mkv.looks_disk_full(os.strerror(28)) and not mkv.looks_disk_full("Disk je plný"),
              "looks_disk_full: pozná strerror ENOSPC")

        # M1: druhé zrušenie zabije nástroj hneď (tvrdo); nástroj, čo SIGTERM ignoruje, ani nepotrebuje 3 s; pracovný priečinok preč
        stubborn = fake3("stubborn-merge", f'trap "" TERM\necho "$$" > "{r3}/stub.pid"\necho partial > "$3"\nwhile true; do echo "#GUI#progress 1%"; sleep 0.1; done\n')
        cancel = mkv.Cancel()
        threading.Timer(0.5, cancel.set).start()
        threading.Timer(0.9, cancel.kill).start()
        t0 = time.time()
        res = mkv.remux(stubborn, str(private), TRACKS, {0, 1}, {1}, None, cancel)
        took = time.time() - t0
        check(res["cancelled"] and took < 2.5 and pid_gone(int((r3 / "stub.pid").read_text())) and not [p for p in r3.iterdir() if p.name.startswith(".rsc-mkv-")],
              f"zrušenie: kill() zabije nástroj, čo ignoruje SIGTERM, hneď ({took:.1f} s) a priečinok je preč")
        # upratovanie sa dokončí aj pri prerušení uprostred mazania
        victim_dir = r3 / ".rsc-mkv-del"
        victim_dir.mkdir()
        (victim_dir / "out.mkv").write_text("x")
        real_rmtree, calls = shutil.rmtree, []

        def interrupted_rmtree(path, *a, **k):
            calls.append(path)
            if len(calls) == 1:
                raise KeyboardInterrupt
            return real_rmtree(path, *a, **k)
        shutil.rmtree = interrupted_rmtree
        try:
            try:
                mkv._remove_workdir(str(victim_dir))
                check(False, "upratanie: prerušenie sa zopakuje")
            except KeyboardInterrupt:
                check(not victim_dir.exists() and len(calls) == 2, "upratanie: signál počas mazania → mazanie sa dokončí a prerušenie sa zopakuje")
        finally:
            shutil.rmtree = real_rmtree

        # M1: skutočný SIGTERM pre rscc mkv keep s falošným mkvmerge, ktorý spúšťa podproces
        import signal
        rscc_py = str(Path(__file__).resolve().parent / "rscc.py")
        tooldir = r3 / "tools"
        tooldir.mkdir()
        ident = canned([track(0, "video", "AVC", "V_MPEG4/ISO/AVC"), track(1, "audio", "AAC", "A_AAC", "eng"), track(2, "subtitles", "SRT", "S_TEXT/UTF8", "eng")])
        (r3 / "ident.json").write_text(ident)

        def sigterm_run(ignore_term: bool, signals: int) -> tuple[int, bool, bool, list[str], float]:
            for stale in (r3 / "tool.pid", r3 / "child.pid", r3 / "go"):
                if stale.exists():
                    stale.unlink()
            body = ('if [ "$1" = "-J" ]; then cat "' + str(r3 / "ident.json") + '"; exit 0; fi\n'
                    + ('trap "" TERM\n' if ignore_term else "")
                    + f'echo "$$" > "{r3}/tool.pid"\necho partial > "$3"\nsleep 60 &\necho $! > "{r3}/child.pid"\ntouch "{r3}/go"\n'
                    'while true; do echo "#GUI#progress 1%"; sleep 0.1; wait $! 2>/dev/null; done\n')
            (tooldir / "mkvmerge").write_text("#!/bin/sh\n" + body)
            (tooldir / "mkvmerge").chmod(0o755)
            movie = r3 / "signal.mkv"
            movie.write_bytes(b"x")
            home = r3 / "home"
            home.mkdir(exist_ok=True)
            env = dict(os.environ, RSC_MKVTOOLNIX=str(tooldir), HOME=str(home), XDG_CONFIG_HOME=str(home), XDG_DATA_HOME=str(home), PYTHONDONTWRITEBYTECODE="1")
            proc = subprocess.Popen([sys.executable, "-B", rscc_py, "mkv", "keep", "--tracks", "0,1", str(movie)], env=env, stdin=subprocess.DEVNULL,
                                    stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
            deadline = time.time() + 20
            while not (r3 / "go").exists() and time.time() < deadline and proc.poll() is None:
                time.sleep(0.05)
            started = (r3 / "go").exists()
            tool, child = (int((r3 / n).read_text()) for n in ("tool.pid", "child.pid")) if started else (0, 0)
            t_sig = time.time()
            proc.send_signal(signal.SIGTERM)
            if signals > 1:
                time.sleep(0.4)
                proc.send_signal(signal.SIGTERM)
            try:
                code = proc.wait(25)
            except subprocess.TimeoutExpired:
                proc.kill()
                code = -999
            took = time.time() - t_sig
            proc.communicate()
            gone = pid_gone(tool, 2.0) and pid_gone(child, 2.0)
            leftovers = sorted(p.name for p in r3.iterdir() if p.name.startswith((".rsc-mkv-", "signal (")))
            return code, started and gone, started, leftovers, took
        code, gone, started, leftovers, took = sigterm_run(False, 1)
        check(started and code == 130 and gone and not leftovers, f"SIGTERM: rscc mkv keep skončí kódom 130, mkvmerge aj jeho podproces sú preč, pracovný priečinok zmazaný (kód {code}, zvyšky {leftovers})")
        code, gone, started, leftovers, took = sigterm_run(True, 2)
        check(started and code == 130 and gone and not leftovers and took < 2.9,
              f"SIGTERM dvakrát: nástroj, čo SIGTERM ignoruje, sa zabije hneď (nie po 3 s), priečinok preč (kód {code}, {took:.1f} s, zvyšky {leftovers})")
        for pidfile in ("tool.pid", "child.pid"):   # istota: nič nezostalo bežať
            try:
                os.kill(int((r3 / pidfile).read_text()), 9)
            except (OSError, ValueError):
                pass
    else:
        print("preskočené: práva výsledku, miesto na disku, zrušenie signálom (falošné programy sú shell skripty, POSIX signály a skupiny procesov) (len POSIX)")

finally:
    shutil.rmtree(tmp, ignore_errors=True)

print("Všetko prešlo." if failed == 0 else f"Zlyhalo: {failed}")
sys.exit(1 if failed else 0)
