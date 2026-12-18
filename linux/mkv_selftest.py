"""Test „Zvukové stopy a titulky“ (rsc_mkv.py): rozbor `mkvmerge -J` (aj nepriateľský JSON), príkazy mkvmerge a mkvextract,
mená výstupov bez prepísania, priebeh z --gui-mode, zrušenie a zmazanie čiastočných súborov (falošný mkvmerge), a ak je
nainštalovaný mkvmerge a ffmpeg, aj skutočný beh na malom súbore MKV. Len dočasné súbory. Spúšťa scripts/test.sh."""
from __future__ import annotations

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
    check(mkv.free_output("/x/a.mkv", exists=lambda p: p == "/x/a (upravené).mkv") == "/x/a (upravené 2).mkv", "meno: kontrola existencie sa dá podhodiť")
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
finally:
    shutil.rmtree(tmp, ignore_errors=True)

print("Všetko prešlo." if failed == 0 else f"Zlyhalo: {failed}")
sys.exit(1 if failed else 0)
