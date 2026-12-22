#!/usr/bin/env python3
"""Test prepisu reči (rsc_transcribe.py, rscc transcribe, rscc transcribe-serve) bez Qt a bez skutočného whisperu: falošný whisper-cli
(skript v Pythone) vypisuje segmenty v tvare whisper.cpp 1.9 (`[00:00:03.600 --> 00:00:06.280]   text`), kým beží. Overuje sa:
čítanie segmentov počas behu, priebežné ukladanie stavu, pokračovanie cez -ot, čiastočný výstup, srt/vtt, nepriateľský výstup,
zmena zdroja, Stop aj SIGTERM uprostred behu (stav ostane, žiadne dočasné súbory ani osirotený proces), odkaz namiesto priečinka
so stavmi, protokol JSON riadkov. Len dočasné súbory. Spúšťa scripts/test.sh.

    python3 linux/transcribe_selftest.py
"""
from __future__ import annotations

import inspect
import json
import os
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import rsc_transcribe as rt  # noqa: E402
from selftest_util import pid_alive, run_script_fakes  # noqa: E402

ON_WINDOWS = sys.platform == "win32"
failed = 0
base = Path(tempfile.mkdtemp(prefix="rsc-transcribe-"))
TMP = base / "tmp"
TMP.mkdir()
os.environ["TMPDIR"] = str(TMP)   # pracovné priečinky whisperu vznikajú tu, nech sa dá overiť, že po behu nič nezostane
tempfile.tempdir = str(TMP)


def check(ok: bool, what: str) -> None:
    global failed
    failed += 0 if ok else 1
    print(("ok    " if ok else "FAIL  ") + what)


def leftovers() -> list[str]:
    return sorted(n for n in os.listdir(TMP) if n.startswith("rsc-whisper-"))


# ---------------------------------------------------------------- falošný whisper-cli a ffmpeg

FAKE = f"""#!{sys.executable}
import json, os, sys, time
args = sys.argv[1:]
def opt(name, default=None):
    return args[args.index(name) + 1] if name in args else default
log = os.environ.get("FAKE_LOG")
if log:
    open(log, "a").write(json.dumps(args) + "\\n")
if os.environ.get("FAKE_PID"):
    open(os.environ["FAKE_PID"], "w").write(str(os.getpid()))
if os.environ.get("FAKE_CHILD"):
    import subprocess
    child = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(300)"])
    open(os.environ["FAKE_CHILD"], "w").write(str(child.pid))
offset = int(opt("-ot", "0"))
if not os.path.isfile(opt("-f")):
    sys.stderr.write("no input\\n"); sys.exit(2)
sys.stderr.write("read_audio_data: reading audio data\\n")
_raw_segments = os.environ.get("FAKE_SEGMENTS", "[]")
if _raw_segments.startswith("@"):    # dlhý obsah ide cez súbor: jedna premenná prostredia má na Linuxe najviac 128 KiB
    _raw_segments = open(_raw_segments[1:], encoding="utf-8").read()
segments = json.loads(_raw_segments)
delay = float(os.environ.get("FAKE_DELAY", "0"))
mode = os.environ.get("FAKE_MODE", "ok")
def stamp(ms):
    return "%02d:%02d:%02d.%03d" % (ms // 3600000, ms // 60000 % 60, ms // 1000 % 60, ms % 1000)
print("", flush=True)
for start, end, text in segments:
    if start < offset:
        continue
    if os.environ.get("FAKE_OVERLAP") and offset and start == offset:
        print("[%s --> %s]   %s" % (stamp(max(0, offset - 600)), stamp(offset + 100), "duplicate of earlier"), flush=True)
    if isinstance(text, str) and text.startswith("RAW:"):
        sys.stdout.write(text[4:] + "\\n"); sys.stdout.flush()
    else:
        print("[%s --> %s]   %s" % (stamp(start), stamp(end), text), flush=True)
    time.sleep(delay)
if mode == "hang":
    time.sleep(300)
if mode == "fail":
    sys.stderr.write("whisper_full: boom\\n"); sys.exit(3)
"""

FAKE_FFMPEG = f"""#!{sys.executable}
import sys, shutil
args = sys.argv[1:]
src = args[args.index("-i") + 1]
assert src.startswith("file:/") or src.startswith("file:"), src   # nikdy holá cesta: z mena súboru nesmie vzniknúť voľba
shutil.copyfile(src[5:], args[-1])
"""

SEGMENTS = [[0, 2000, "Prvá veta."], [2000, 4500, "Druhá veta."], [4500, 7000, "Tretia veta."], [7000, 9000, "Štvrtá veta."],
            [9000, 12000, "Piata veta."]]
SEGMENTS_ENV = json.dumps(SEGMENTS, ensure_ascii=False)

bin_dir = base / "bin"
bin_dir.mkdir()
# Windows skript s #! nespustí: falošným programom dá „*.exe“ a interpreter doplní run_script_fakes (len v tomto procese)
run_script_fakes(base)
EXE = ".exe" if ON_WINDOWS else ""
cli = bin_dir / ("whisper-cli" + EXE)
cli.write_text(FAKE)
ffm = bin_dir / ("ffmpeg" + EXE)
ffm.write_text(FAKE_FFMPEG)
if not ON_WINDOWS:
    cli.chmod(0o755)
    ffm.chmod(0o755)

model = base / "ggml-tiny.bin"
model.write_bytes(b"lmgg" + b"\0" * 64)
model_en = base / "ggml-small.en.bin"
model_en.write_bytes(b"lmgg" + b"\0" * 64)
fake_text = base / "ggml-fake.bin"
fake_text.write_bytes(b"not a model at all")

def make_audio(name: str, data: bytes = b"RIFF....WAVEfmt " + b"\0" * 200) -> Path:
    path = base / name
    path.write_bytes(data)
    return path


def job(path: Path, state: Path, **kwargs) -> rt.Job:
    kwargs.setdefault("language", "auto")
    return rt.Job(str(path), str(kwargs.pop("model", model)), base=str(state), cli=str(cli), ffmpeg=str(ffm), ffprobe=None, **kwargs)


def env(**extra) -> None:
    for key in ("FAKE_LOG", "FAKE_PID", "FAKE_CHILD", "FAKE_MODE", "FAKE_DELAY", "FAKE_SEGMENTS", "FAKE_OVERLAP"):
        os.environ.pop(key, None)
    os.environ["FAKE_SEGMENTS"] = SEGMENTS_ENV
    for key, value in extra.items():
        os.environ[key] = str(value)


# ---------------------------------------------------------------- čistý kód: čítanie, čistenie, výstupy

check(rt.parse_segment_line(b"[00:00:03.600 --> 00:00:06.280]   Hello there.\n") == (3600, 6280, "Hello there."), "segment: bežný riadok whisper-cli")
check(rt.parse_segment_line("[01:02:03.004 --> 01:02:04.005] x") == (3723004, 3724005, "x"), "segment: hodiny, minúty, milisekundy")
check(rt.parse_segment_line("[00:00:01.000 --> 00:00:00.500]   backwards") is None, "segment: koniec pred začiatkom sa zahodí")
check(rt.parse_segment_line("[00:99:01.000 --> 00:99:02.000]   bad minutes") is None, "segment: minúty nad 59 sa zahodia")
check(rt.parse_segment_line("[999:00:00.000 --> 999:00:01.000]   far future") is None, "segment: čas za limitom sa zahodí")
check(rt.parse_segment_line("read_audio_data: reading audio data from 'x' ...") is None and rt.parse_segment_line("") is None
      and rt.parse_segment_line("[00:00:00.000 --> 00:00:01.000]   ") is None, "segment: iné riadky a prázdny text sa ignorujú")
hostile = rt.parse_segment_line("[00:00:00.000 --> 00:00:01.000]   a\x1b[31mred\x07\x00 \u202eevil\u202c\tb\u200fc\ufeff\x85d  ")
check(hostile is not None and hostile[2] == "a[31mred evil bc d", "segment: riadiace a smerové znaky preč (" + repr(hostile[2] if hostile else None) + ")")
longtext = rt.parse_segment_line("[00:00:00.000 --> 00:00:01.000]   " + "x" * 50000)
check(longtext is not None and len(longtext[2]) == rt.MAX_SEGMENT_CHARS, "segment: dlhý text sa skráti")
check(rt.stamp(3723004, True) == "01:02:03,004" and rt.stamp(3723004, False) == "01:02:03.004" and rt.stamp(-5, True) == "00:00:00,000", "časová značka srt a vtt")
segs = [(0, 1500, "Ahoj --> svet"), (1500, 61000, "Druhý <b>riadok</b> & koniec")]
check(rt.render(segs, "txt") == "Ahoj --> svet\nDruhý <b>riadok</b> & koniec\n", "txt: jeden segment na riadok")
srt = rt.render(segs, "srt")
check(srt == "1\n00:00:00,000 --> 00:00:01,500\nAhoj → svet\n\n2\n00:00:01,500 --> 00:01:01,000\nDruhý <b>riadok</b> & koniec\n\n",
      "srt: číslovanie, čiarka pri milisekundách, „-->“ v texte nahradené")
vtt = rt.render(segs, "vtt")
check(vtt.startswith("WEBVTT\n\n00:00:00.000 --> 00:00:01.500\nAhoj → svet\n") and "&lt;b&gt;riadok&lt;/b&gt; &amp; koniec" in vtt,
      "vtt: hlavička, bodka pri milisekundách, značky escapované")
try:
    rt.render(segs, "docx")
    check(False, "neznámy formát výstupu sa odmietne")
except rt.TranscribeError:
    check(True, "neznámy formát výstupu sa odmietne")
check(rt.normalize_formats(["srt", "txt", "srt"]) == ("srt", "txt") and rt.normalize_formats(None) == ("txt",), "formáty: bez duplicít, predvolene txt")
check(rt.normalize_language(None) == "auto" and rt.normalize_language("SK") == "sk", "jazyk: auto a kód v malých písmenách")
try:
    rt.normalize_language("klingon; touch x")
    check(False, "neznámy jazyk sa odmietne")
except rt.TranscribeError:
    check(True, "neznámy jazyk sa odmietne")
check(rt.output_base("/a/b/reč.mp3") == (os.path.abspath("/a/b"), "reč") and rt.output_base("/a/b/reč.mp3", True)[1] == "reč (čiastočný)", "meno výstupu a čiastočného výstupu")

rt.model_dirs = lambda: [str(base)]
check(rt.resolve_model("tiny") == str(model) and rt.resolve_model("ggml-tiny.bin") == str(model) and rt.resolve_model(str(model)) == str(model),
      "model: skratka, meno súboru aj celá cesta")
for bad, what in (("nonexistent", "neznámy názov"), (str(fake_text), "súbor, čo nie je ggml"), (str(base / "missing.bin"), "chýbajúca cesta"),
                  ("../etc", "relatívna cesta")):
    try:
        rt.resolve_model(bad)
        check(False, f"model: {what} sa odmietne")
    except rt.TranscribeError:
        check(True, f"model: {what} sa odmietne")
check(rt.best_model([str(model_en), str(model)]) == str(model) and rt.english_only(str(model_en)) and not rt.english_only(str(model)),
      "najlepší model: viacjazyčný pred anglickým (.en)")

# ---------------------------------------------------------------- beh: segmenty naživo, stav, výstupy

audio = make_audio("rec.wav")
state = base / "state"
env(FAKE_DELAY=0.25, FAKE_LOG=base / "argv.log")
seen: list[tuple[float, int, int]] = []     # (čas, index, počet segmentov v stave v tej chvíli)
t0 = time.monotonic()
a = job(audio, state, formats=("txt", "srt", "vtt"))


def watch(index: int, start: int, end: int, text: str) -> None:
    saved_now = json.loads(Path(a.state_file).read_text(encoding="utf-8"))["segments"] if os.path.exists(a.state_file) else []
    seen.append((time.monotonic() - t0, index, len(saved_now)))


a.on_segment = watch
made = a.run()
total = time.monotonic() - t0
check([s[1] for s in seen] == [0, 1, 2, 3, 4], "segmenty prichádzajú jeden po druhom")
check(seen[0][0] < total - 0.6, "prvý segment je k dispozícii dávno pred koncom behu (naživo, nie na konci)")
check(seen[0][2] == 1 and all(count <= index + 1 for _t, index, count in seen),
      "prvý segment sa uloží hneď a stav nikdy nepredbehne prepis")
check(len({count for _t, _i, count in seen}) < len(seen), "zápis stavu je zriedený (nie celý súbor po každom segmente)")
check([os.path.basename(m) for m in made] == ["rec.txt", "rec.srt", "rec.vtt"], "výstupy txt, srt a vtt vedľa originálu")
check(Path(made[0]).read_text(encoding="utf-8") == "Prvá veta.\nDruhá veta.\nTretia veta.\nŠtvrtá veta.\nPiata veta.\n", "konečný .txt má všetky segmenty")
check("2\n00:00:02,000 --> 00:00:04,500\nDruhá veta." in Path(made[1]).read_text(encoding="utf-8"), "konečný .srt má časy segmentov")
check(not os.path.exists(a.state_file) and leftovers() == [], "po úspechu sa stav aj pracovný priečinok zmažú")
argv = json.loads((base / "argv.log").read_text().splitlines()[0])
check(argv[:1] == ["-m"] and argv[1] == str(model) and "-l" in argv and argv[argv.index("-l") + 1] == "auto" and "-np" in argv
      and "-ot" not in argv and "-tr" not in argv, "whisper-cli dostal -m, -l auto, -np a pri novom behu žiadny -ot ani -tr")
if not ON_WINDOWS:
    check(stat.S_IMODE(os.stat(state / "transcribe").st_mode) == 0o700, "priečinok so stavmi má práva 0700")
else:
    print("preskočené: práva 0700 priečinka so stavmi (Windows nemá POSIX práva súborov) (len POSIX)")
again = job(audio, state).run()
check(os.path.basename(again[0]) == "rec 2.txt" and Path(made[0]).exists(), "druhý prepis nič neprepíše: „rec 2.txt“")

# ---------------------------------------------------------------- pokrok v percentách (dĺžka z ffprobe)

env(FAKE_DELAY=0)
percents: list = []
p = job(make_audio("dur.wav"), base / "state-p", on_progress=lambda pc, d, dur: percents.append((pc, dur)))
p.duration_ms = 20000
p.run()
check(any(pc is not None and 0 < pc < 100 for pc, _d in percents) and percents[-1][0] == 100 and percents[-1][1] == 20000,
      "percentá podľa konca segmentu a dĺžky média")
q: list = []
job(make_audio("nodur.wav"), base / "state-q", on_progress=lambda pc, d, dur: q.append(pc)).run()
check(q and q[0] is None and q[-1] == 100, "bez dĺžky média (bez ffprobe) sa percentá neudávajú")

# ---------------------------------------------------------------- Stop uprostred, čiastočný výstup, pokračovanie

audio2 = make_audio("lecture.wav")
state2 = base / "state2"
env(FAKE_DELAY=0.3, FAKE_LOG=base / "argv2.log", FAKE_PID=base / "pid2", FAKE_CHILD=base / "child2")
cancel = threading.Event()
got: list[int] = []


def stop_after_two(index: int, *_rest) -> None:
    got.append(index)
    if len(got) == 2:
        cancel.set()


b = job(audio2, state2, on_segment=stop_after_two)
try:
    b.run(cancel)
    check(False, "Stop prepis preruší")
except rt.Cancelled:
    check(True, "Stop prepis preruší (Cancelled)")
saved = json.loads(Path(b.state_file).read_text(encoding="utf-8"))
check(len(saved["segments"]) in (2, 3) and saved["segments"][0][2] == "Prvá veta.", f"po Stop ostal uložený stav ({len(saved['segments'])} segmenty)")
check(leftovers() == [], "po Stop nezostal pracovný priečinok")
time.sleep(0.3)


def alive(pid_file: Path) -> bool:
    try:
        return pid_alive(int(pid_file.read_text()))
    except (OSError, ValueError):
        return False


check(not alive(base / "pid2") and not alive(base / "child2"), "po Stop je whisper-cli aj jeho potomok zabitý (celá skupina procesov)")
info = rt.find_saved(str(state2), str(audio2), str(model), "auto", False)
check(info is not None and info["segments"] == len(saved["segments"]) and info["done_ms"] == saved["segments"][-1][1], "find_saved ohlási, čo je uložené")
check(rt.find_saved(str(state2), str(audio2), str(model), "sk", False) is None and rt.find_saved(str(state2), str(audio2), str(model_en), "auto", False) is None
      and rt.find_saved(str(state2), str(audio2), str(model), "auto", True) is None, "iný jazyk, model alebo režim prekladu = iný (žiadny) uložený prepis")
partial = job(audio2, state2, formats=("txt", "srt")).save_partial(("txt", "srt"))
check([os.path.basename(x) for x in partial] == ["lecture (čiastočný).txt", "lecture (čiastočný).srt"]
      and Path(partial[0]).read_text(encoding="utf-8").startswith("Prvá veta.\n"), "čiastočný prepis vedľa originálu: „lecture (čiastočný).txt“ a .srt")
partial2 = job(audio2, state2).save_partial(("txt",))
check(os.path.basename(partial2[0]) == "lecture (čiastočný) 2.txt" and Path(partial[0]).exists(), "čiastočný prepis nič neprepíše (voľné meno)")
check(os.path.exists(b.state_file), "stav po uložení čiastočného prepisu ostáva")
done_ms = saved["segments"][-1][1]
env(FAKE_DELAY=0, FAKE_LOG=base / "argv3.log", FAKE_OVERLAP=1)
resumed: list[int] = []
c = job(audio2, state2, resume=True, on_segment=lambda i, *_r: resumed.append(i))
out = c.run()
text = Path(out[0]).read_text(encoding="utf-8")
check(text == "Prvá veta.\nDruhá veta.\nTretia veta.\nŠtvrtá veta.\nPiata veta.\n",
      "pokračovanie: výsledok má všetky segmenty v poradí, bez zdvojenia (aj keď whisper zopakuje kus)")
resume_argv = json.loads((base / "argv3.log").read_text().splitlines()[0])
check("-ot" in resume_argv and resume_argv[resume_argv.index("-ot") + 1] == str(done_ms), f"pokračovanie spustí whisper-cli s -ot {done_ms} (koniec posledného hotového segmentu)")
check(resumed[: len(saved["segments"])] == list(range(len(saved["segments"]))) and resumed == list(range(5)),
      "okno dostane najprv už hotové segmenty (index od 0), potom nové, bez medzier")
check(os.path.basename(out[0]) == "lecture.txt" and not os.path.exists(c.state_file), "po dokončení sa stav zmaže a výstup vznikne")

# ---------------------------------------------------------------- chyba whisperu, žiadna reč, nepriateľský výstup

env(FAKE_MODE="fail", FAKE_DELAY=0)
d = job(make_audio("fail.wav"), base / "state3")
try:
    d.run()
    check(False, "chyba whisper-cli sa ohlási")
except rt.TranscribeError as error:
    check("3" in str(error) and "boom" in str(error), "chyba whisper-cli: kód a posledný riadok stderr (" + str(error)[:60] + ")")
check(os.path.exists(d.state_file) and len(json.loads(Path(d.state_file).read_text())["segments"]) == 5 and leftovers() == [],
      "po chybe ostane hotové uložené a nič dočasné")
env(FAKE_SEGMENTS="[]")
try:
    job(make_audio("empty.wav"), base / "state3").run()
    check(False, "súbor bez reči sa ohlási")
except rt.TranscribeError as error:
    check("empty.wav" in str(error), "súbor bez reči: chyba s menom súboru")
canary = base / "PWNED"
evil = [[0, 1000, "RAW:\x1b]0;pwn\x07[00:00:00.000 --> 00:00:01.000]   ansi\x1b[2J"], [1000, 2000, "RAW:" + "z" * 200000],
        [2000, 3000, "RAW:not a segment"], [3000, 4000, "RAW:[00:00:03.000 --> 00:00:04.000]   \u202edrawoer\u202c ok"],
        [4000, 5000, "RAW:[00:00:05.000 --> 00:00:04.000]   backwards"],
        [5000, 6000, "RAW:[00:00:05.000 --> 00:00:06.000]   $(touch " + str(canary) + ") `touch " + str(canary) + "`; touch " + str(canary)]]
(base / "evil.json").write_text(json.dumps(evil), encoding="utf-8")
env(FAKE_SEGMENTS="@" + str(base / "evil.json"))
e = job(make_audio("evil.wav"), base / "state4", formats=("txt", "srt", "vtt"))
out = e.run()
srt_text = Path(out[1]).read_text(encoding="utf-8")
txt = Path(out[0]).read_text(encoding="utf-8")
check(all(ord(ch) >= 32 or ch == "\n" for ch in txt + srt_text + Path(out[2]).read_text(encoding="utf-8")) and "\u202e" not in txt,
      "nepriateľský výstup: v súboroch nie sú riadiace ani smerové znaky")
check(max(len(line) for line in txt.splitlines()) <= rt.MAX_SEGMENT_CHARS and "not a segment" not in txt and "backwards" not in txt,
      "nepriateľský výstup: riadky sú ohraničené a nesegmentové riadky sa ignorujú")
check(not canary.exists() and "$(touch" in txt, "nepriateľský výstup: text sa nikdy nevykoná (nie je shell)")
rt.MAX_SEGMENTS = 3
env(FAKE_SEGMENTS=SEGMENTS_ENV)
try:
    job(make_audio("many.wav"), base / "state5").run()
    check(False, "príliš veľa segmentov sa zastaví")
except rt.TranscribeError:
    check(True, "príliš veľa segmentov sa zastaví (strop počtu)")
rt.MAX_SEGMENTS = 200_000
check(leftovers() == [], "po všetkých behoch nezostal žiadny pracovný priečinok")

# ---------------------------------------------------------------- zmenený zdroj, odkaz namiesto priečinka so stavmi, model

audio3 = make_audio("change.wav")
state6 = base / "state6"
cancel = threading.Event()
env(FAKE_DELAY=0.2)
f = job(audio3, state6, on_segment=lambda i, *_r: cancel.set() if i == 1 else None)
try:
    f.run(cancel)
except rt.Cancelled:
    pass
env(FAKE_DELAY=0)
check(os.path.exists(f.state_file), "pred zmenou zdroja je stav uložený")
audio3.write_bytes(b"RIFF....WAVEfmt " + b"\0" * 999)
try:
    job(audio3, state6, resume=True).run()
    check(False, "zmenený zdroj: pokračovanie sa odmietne")
except rt.SourceChanged:
    check(True, "zmenený zdroj: pokračovanie sa odmietne (SourceChanged)")
check(not os.path.exists(f.state_file) and rt.find_saved(str(state6), str(audio3), str(model), "auto", False) is None,
      "zmenený zdroj: nepoužiteľný stav sa zmaže")
try:
    job(make_audio("nostate.wav"), base / "state6", resume=True).run()
    check(False, "pokračovanie bez uloženého stavu sa odmietne")
except rt.TranscribeError:
    check(True, "pokračovanie bez uloženého stavu sa odmietne")
state_link = base / "state-link"
target = base / "elsewhere"
target.mkdir()
state_link.mkdir()
if not ON_WINDOWS:
    os.symlink(target, state_link / "transcribe")
    try:
        job(make_audio("link.wav"), state_link).run()
        check(False, "odkaz namiesto priečinka so stavmi sa odmietne")
    except rt.TranscribeError:
        check(os.listdir(target) == [], "odkaz namiesto priečinka so stavmi sa odmietne a nič sa doň nezapíše")
    check(leftovers() == [], "po odmietnutí odkazu nezostal pracovný priečinok")
else:
    print("preskočené: odkaz namiesto priečinka so stavmi (symbolický odkaz potrebuje vo Windowse práva správcu) (len POSIX)")
corrupt_state = base / "state7"
rt.prepare_state_folder(str(corrupt_state / "transcribe"))
probe = job(make_audio("corrupt.wav"), corrupt_state)
Path(probe.state_file).write_text('{"version": 1, "segments": "no"}')
check(rt.find_saved(str(corrupt_state), probe.path, str(model), "auto", False) is None, "poškodený stav sa ignoruje")
try:
    job(Path(probe.path), corrupt_state, resume=True).run()
    check(False, "poškodený stav: pokračovanie sa odmietne")
except rt.TranscribeError:
    check(True, "poškodený stav: pokračovanie sa odmietne")
try:
    job(make_audio("en.wav"), base / "state8", model=model_en, language="sk").run()
    check(False, "anglický model so slovenčinou sa odmietne")
except rt.TranscribeError as error:
    check("small.en" in str(error), "anglický model so slovenčinou sa odmietne")
try:
    job(make_audio("en2.wav"), base / "state8", model=model_en, translate=True).run()
    check(False, "anglický model s prekladom sa odmietne")
except rt.TranscribeError:
    check(True, "anglický model s prekladom sa odmietne")
env(FAKE_DELAY=0, FAKE_LOG=base / "argv4.log")
job(make_audio("tr.wav"), base / "state9", language="sk", translate=True).run()
tr_argv = json.loads((base / "argv4.log").read_text().splitlines()[0])
check("-tr" in tr_argv and tr_argv[tr_argv.index("-l") + 1] == "sk", "preklad do angličtiny pošle -tr a zvolený jazyk")
# iný formát než WAV ide cez ffmpeg
env(FAKE_DELAY=0, FAKE_LOG=base / "argv5.log")
mp3 = make_audio("voice.mp3", b"RIFF....WAVEfmt " + b"\0" * 50)
job(mp3, base / "state9").run()
check(json.loads((base / "argv5.log").read_text().splitlines()[0])[-1].endswith("audio.wav"), "iný formát než WAV prejde cez ffmpeg na audio.wav")
no_ffmpeg = job(make_audio("voice2.mp3"), base / "state9")
no_ffmpeg.ffmpeg = None
try:
    no_ffmpeg.run()
    check(False, "bez ffmpeg sa MP3 odmietne")
except rt.TranscribeError as error:
    check("ffmpeg" in str(error), "bez ffmpeg sa MP3 odmietne s vysvetlením")
rt.find_tool = lambda name: None
nocli = rt.Job(str(audio), str(model), base=str(base / "state9"))
try:
    nocli.run()
    check(False, "bez whisper-cli sa prepis odmietne")
except rt.TranscribeError as error:
    check("whisper" in str(error).lower(), "bez whisper-cli sa prepis odmietne s vysvetlením")
check(leftovers() == [], "nakoniec nezostal žiadny pracovný priečinok")

# ---------------------------------------------------------------- rscc transcribe: SIGTERM uprostred, --resume, --save-partial

rscc = HERE / "rscc.py"
home = base / "home"
home.mkdir()
run_env = {**os.environ, "HOME": str(home), "XDG_DATA_HOME": str(home / "data"), "XDG_CONFIG_HOME": str(home / "config"), "LOCALAPPDATA": str(home / "local"),
           "PATH": str(bin_dir) + os.pathsep + os.environ.get("PATH", ""), "RSC_WHISPER_MODEL": str(model), "RSYNCCOMMANDER_LANG": "sk",
           "FAKE_SEGMENTS": SEGMENTS_ENV, "FAKE_DELAY": "0.4", "FAKE_PID": str(base / "pid-cli"), "FAKE_CHILD": str(base / "child-cli")}
cli_audio = make_audio("cli.wav")


def rscc_run(*args: str, **extra) -> subprocess.CompletedProcess:
    return subprocess.run([sys.executable, str(rscc), *args], capture_output=True, text=True, timeout=60, env={**run_env, **extra}, stdin=subprocess.DEVNULL)


helped = rscc_run("transcribe", "--help")
check(helped.returncode == 0 and "--save-partial" in helped.stdout and "whisper" in helped.stdout, "rscc transcribe --help")
check(rscc_run("transcribe", "--help", RSYNCCOMMANDER_LANG="en").stdout.startswith("rscc transcribe FILE"), "rscc transcribe --help po anglicky")
check(rscc_run("transcribe").returncode == 3 and rscc_run("transcribe", str(cli_audio), "--format", "docx").returncode == 3
      and rscc_run("transcribe", str(cli_audio), "--language", "klingon").returncode == 3, "rscc transcribe: zlé použitie = kód 3")
check(rscc_run("transcribe", str(base / "nothing.wav")).returncode == 1, "rscc transcribe: chýbajúci súbor = kód 1")
models = rscc_run("transcribe", "--models", "--json")
check(models.returncode in (0, 1) and json.loads(models.stdout)["command"] == "transcribe models", "rscc transcribe --models --json")


def state_files() -> list[Path]:
    folders = (home / "data" / "rsync-commander" / "transcribe", home / "Library" / "Application Support" / "RsyncCommander" / "transcribe")
    return [f for folder in folders if folder.is_dir() for f in folder.glob("*.json")]


if not ON_WINDOWS:
    proc = subprocess.Popen([sys.executable, str(rscc), "transcribe", str(cli_audio), "--format", "txt,srt"], env=run_env, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, stdin=subprocess.DEVNULL, text=True)
    deadline = time.time() + 20
    while time.time() < deadline:
        found = state_files()
        if found and len(json.loads(found[0].read_text())["segments"]) >= 2:
            break
        time.sleep(0.05)
    proc.send_signal(signal.SIGTERM)
    try:
        proc.wait(20)
    except subprocess.TimeoutExpired:
        proc.kill()
    found = state_files()
    check(proc.returncode == 130, f"SIGTERM počas prepisu: kód 130 (je {proc.returncode})")
    check(len(found) == 1 and len(json.loads(found[0].read_text())["segments"]) >= 2, "SIGTERM: uložené segmenty ostali")
    check(leftovers() == [] and not (base / "cli.txt").exists(), "SIGTERM: žiadny pracovný priečinok ani nedokončený výstup")
    time.sleep(0.3)
    check(not alive(base / "pid-cli") and not alive(base / "child-cli"), "SIGTERM: whisper-cli aj jeho potomok sú zabité")
    saved_cli = rscc_run("transcribe", str(cli_audio), "--save-partial")
    check(saved_cli.returncode == 0 and saved_cli.stdout.strip().endswith("cli (čiastočný).txt") and (base / "cli (čiastočný).txt").exists(),
          "rscc transcribe --save-partial")
    resumed_cli = rscc_run("transcribe", str(cli_audio), "--format", "txt,srt", "--resume", FAKE_DELAY="0")
    check(resumed_cli.returncode == 0 and (base / "cli.txt").exists() and (base / "cli.srt").exists()
          and (base / "cli.txt").read_text(encoding="utf-8").count("\n") == 5, "rscc transcribe --resume dokončí a zapíše txt aj srt")
    check(rscc_run("transcribe", str(cli_audio), "--resume").returncode == 1, "--resume bez uloženého stavu = kód 1")
    check(not state_files(), "po dokončení v stavoch nič nezostalo")
else:
    print("preskočené: rscc transcribe: SIGTERM, --save-partial, --resume (POSIX signály a skupiny procesov; falošný whisper-cli v podprocese) (len POSIX)")

# ---------------------------------------------------------------- rscc transcribe-serve (JSON riadky)

if not ON_WINDOWS:
    serve = subprocess.Popen([sys.executable, str(rscc), "transcribe-serve"], env={**run_env, "FAKE_DELAY": "0.3"}, stdin=subprocess.PIPE,
                             stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, bufsize=1)
    events: list[dict] = []
    lock = threading.Lock()

    def reader() -> None:
        for line in serve.stdout:
            with lock:
                events.append(json.loads(line))
    threading.Thread(target=reader, daemon=True).start()

    def send(**request) -> None:
        serve.stdin.write(json.dumps(request) + "\n")
        serve.stdin.flush()

    def wait(predicate, seconds: float = 20.0) -> bool:
        end = time.time() + seconds
        while time.time() < end:
            with lock:
                if predicate(events):
                    return True
            time.sleep(0.05)
        return False

    serve_audio = make_audio("serve.wav")
    sdir = str(base / "serve-state")
    send(cmd="bogus")
    send(cmd="start", path="relative.wav", model=str(model))
    send(cmd="start", path=str(serve_audio), model="/nonexistent/ggml-x.bin")
    send(cmd="start", path=str(serve_audio), model=str(model), language="klingon")
    send(cmd="start", path=str(base), model=str(model))
    send(cmd="start", path=str(serve_audio), model=str(model), formats=["docx"])
    send(cmd="start", path=str(serve_audio), model=str(model), translate="yes")
    wait(lambda ev: sum(1 for x in ev if x["event"] == "error") >= 7)
    with lock:
        check(sum(1 for x in events if x["event"] == "error") == 7 and not [x for x in events if x["event"] in ("segment", "finished")],
              "serve: zlé požiadavky dajú len udalosť error")
        events.clear()
    send(cmd="models")
    wait(lambda ev: any(x["event"] == "models" for x in ev))
    with lock:
        listed = next((x for x in events if x["event"] == "models"), {})
        check(listed.get("whisper_cli") is True and "models" in listed, "serve: udalosť models")
        events.clear()
    send(cmd="saved", path=str(serve_audio), model=str(model), state_dir=sdir, tag=9)
    wait(lambda ev: any(x["event"] == "saved" for x in ev))
    with lock:
        check(events[0] == {"event": "saved", "path": str(serve_audio), "segments": 0, "done_ms": 0, "duration_ms": None, "tag": 9},
              "serve: bez uloženého stavu saved = 0")
        events.clear()
    send(cmd="start", path=str(serve_audio), model=str(model), language="sk", state_dir=sdir, formats=["txt", "vtt"])
    wait(lambda ev: sum(1 for x in ev if x["event"] == "segment") >= 2)
    send(cmd="stop")
    wait(lambda ev: any(x["event"] == "failed" for x in ev))
    with lock:
        failed_event = next((x for x in events if x["event"] == "failed"), {})
        segs_seen = [x for x in events if x["event"] == "segment"]
        check(failed_event.get("cancelled") is True and (failed_event.get("saved") or {}).get("segments", 0) >= 2 and len(segs_seen) >= 2
              and segs_seen[0]["text"] == "Prvá veta." and segs_seen[0]["index"] == 0 and segs_seen[1]["start"] == 2000,
              "serve: segmenty naživo, Stop = failed(cancelled) s uloženým stavom")
        events.clear()
    send(cmd="saved", path=str(serve_audio), model=str(model), language="sk", state_dir=sdir, tag=3)
    wait(lambda ev: any(x["event"] == "saved" for x in ev))
    with lock:
        check(events[0]["segments"] >= 2 and events[0]["done_ms"] >= 4500 and events[0]["tag"] == 3, "serve: saved ohlási uložené segmenty")
        events.clear()
    send(cmd="partial", path=str(serve_audio), model=str(model), language="sk", state_dir=sdir, formats=["txt"])
    wait(lambda ev: any(x["event"] in ("partial", "failed") for x in ev))
    with lock:
        part = next((x for x in events if x["event"] == "partial"), {})
        check(part.get("outputs") == [str(base / "serve (čiastočný).txt")] and (base / "serve (čiastočný).txt").exists(),
              "serve: partial zapíše „serve (čiastočný).txt“")
        events.clear()
    send(cmd="start", path=str(serve_audio), model=str(model), language="sk", state_dir=sdir, resume=True, formats=["txt", "vtt"])
    wait(lambda ev: any(x["event"] in ("finished", "failed") for x in ev), 40)
    with lock:
        fin = next((x for x in events if x["event"] in ("finished", "failed")), {})
        replay = [x for x in events if x["event"] == "segment"]
        check(fin.get("event") == "finished" and [os.path.basename(o) for o in fin["outputs"]] == ["serve.txt", "serve.vtt"],
              "serve: pokračovanie (resume) skončí a zapíše txt a vtt")
        check([x["index"] for x in replay] == [0, 1, 2, 3, 4], "serve: pri pokračovaní sa najprv ohlásia hotové segmenty a potom nové, indexy bez medzier")
        check(any(x["event"] == "progress" for x in events), "serve: udalosti progress")
    check("WEBVTT" in (base / "serve.vtt").read_text(encoding="utf-8"), "serve: výsledné .vtt")
    send(cmd="quit")
    try:
        serve.wait(15)
    except subprocess.TimeoutExpired:
        serve.kill()
    check(serve.returncode == 0, "serve skončí po quit")
    check(leftovers() == [], "serve: nezostal pracovný priečinok")
else:
    print("preskočené: rscc transcribe-serve (podproces nevie spustiť falošný whisper-cli, skript s #!) (len POSIX)")

# ---------------------------------------------------------------- kontrola kódu: zámok zdroja, výmysly whisperu, limity, mená, siroty

if not ON_WINDOWS:
    # M2: dva prepisy jedného súboru sa neprelínajú
    env(FAKE_DELAY=0.3)
    lock_state = base / "lock-state"
    lock_audio = make_audio("lock.wav")
    first = job(lock_audio, lock_state)
    stop_first = threading.Event()
    box: dict = {}

    def run_first() -> None:
        try:
            first.run(stop_first)
        except rt.TranscribeError as problem:
            box["error"] = problem
    thread = threading.Thread(target=run_first, daemon=True)
    thread.start()
    end = time.time() + 15
    while time.time() < end and not first.segments:
        time.sleep(0.05)
    for what, other in (("rovnaký model a jazyk", job(lock_audio, lock_state)), ("iný jazyk", job(lock_audio, lock_state, language="sk")),
                        ("pokračovanie", job(lock_audio, lock_state, resume=True))):
        try:
            other.run()
            check(False, "druhý prepis toho istého súboru je odmietnutý (" + what + ")")
        except rt.TranscribeError as problem:
            check("inde" in str(problem), "druhý prepis toho istého súboru je odmietnutý (" + what + "): " + str(problem))
    try:
        job(lock_audio, lock_state).save_partial(("txt",))
        check(False, "čiastočný výstup počas behu toho istého súboru je odmietnutý")
    except rt.TranscribeError as problem:
        check("inde" in str(problem), "čiastočný výstup počas behu toho istého súboru je odmietnutý")
    other_audio = make_audio("lock2.wav")
    env(FAKE_DELAY=0, FAKE_SEGMENTS=SEGMENTS_ENV)
    check(job(other_audio, lock_state).run() != [], "iný súbor sa prepisuje vedľa bez problémov")
    env(FAKE_DELAY=0.3)
    stop_first.set()
    thread.join(20)
    check(isinstance(box.get("error"), rt.Cancelled) and first.segments, "prvý prepis sa dá zastaviť a stav ostane")
    check(not list((lock_state / "transcribe").glob("*.lock")), "po skončení zámok zanikne")
    env(FAKE_DELAY=0)
    check(job(lock_audio, lock_state, resume=True).run() != [], "po uvoľnení zámku sa dá pokračovať")
    # zostatý súbor zámku (proces zomrel / starý pid) nikoho neblokuje
    stale = Path(rt.lock_path(str(lock_state), str(lock_audio)))
    stale.write_text("999999\n")
    check(job(lock_audio, lock_state).run() != [], "zostatý súbor zámku po mŕtvom procese sa obíde")
    holder = subprocess.Popen([sys.executable, "-c", "import sys, time; sys.path.insert(0, sys.argv[1]); import rsc_transcribe as r; "
                               "l = r.SourceLock(sys.argv[2], sys.argv[3]).acquire(); print('held', flush=True); time.sleep(60)",
                               str(HERE), str(lock_state), str(lock_audio)], stdout=subprocess.PIPE, text=True)
    holder.stdout.readline()
    try:
        job(lock_audio, lock_state).run()
        check(False, "zámok drží iný proces")
    except rt.TranscribeError as problem:
        check("inde" in str(problem), "zámok drží iný proces: odmietnutie")
    holder.kill()
    holder.wait()
    check(job(lock_audio, lock_state).run() != [], "po zabití držiteľa zámku sa dá prepisovať (zámok zanikol sám)")

    # L1: výmysel whisperu (čas 399 h) nepoškodí prepis; stav s takým časom sa pri pokračovaní oreže
    ffprobe = bin_dir / "ffprobe"
    ffprobe.write_text(f"#!{sys.executable}\nprint('10.000000')\n")
    ffprobe.chmod(0o755)
    poisoned = [[0, 2000, "Prvá veta."], [2000, 1_437_000_000, "Výmysel s časom 399 hodín."], [2500, 5000, "Druhá veta."], [5000, 8000, "Tretia veta."]]
    env(FAKE_DELAY=0, FAKE_SEGMENTS=json.dumps(poisoned, ensure_ascii=False), FAKE_LOG=base / "argv-l1.log")
    ghost = rt.Job(str(make_audio("ghost.wav")), str(model), base=str(base / "state-l1"), cli=str(cli), ffmpeg=str(ffm), ffprobe=str(ffprobe))
    ghost_made = ghost.run()
    ghost_text = Path(ghost_made[0]).read_text(encoding="utf-8")
    check("Výmysel" not in ghost_text and "Druhá veta." in ghost_text and ghost.duration_ms == 10000,
          "segment s koncom ďaleko za dĺžkou média sa zahodí, ostatné ostanú")
    unknown = job(make_audio("ghost2.wav"), base / "state-l1")
    unknown_made = unknown.run()
    check("Výmysel" not in Path(unknown_made[0]).read_text(encoding="utf-8"), "aj bez známej dĺžky sa nemožný skok času zahodí")
    seed = rt.Job(str(make_audio("seed.wav")), str(model), base=str(base / "state-l1"), cli=str(cli), ffmpeg=str(ffm), ffprobe=str(ffprobe))
    seed.check_source()
    seed.segments = [(0, 2000, "Prvá veta."), (2000, 1_437_000_000, "Otrávený koniec.")]
    seed.save(sync=True)
    env(FAKE_DELAY=0, FAKE_SEGMENTS=SEGMENTS_ENV, FAKE_LOG=base / "argv-l1b.log")
    healed = rt.Job(str(base / "seed.wav"), str(model), base=str(base / "state-l1"), cli=str(cli), ffmpeg=str(ffm), ffprobe=str(ffprobe), resume=True)
    healed_text = Path(healed.run()[0]).read_text(encoding="utf-8")
    argv_l1 = json.loads((base / "argv-l1b.log").read_text().splitlines()[0])
    check("Otrávený" not in healed_text and "Druhá veta." in healed_text and argv_l1[argv_l1.index("-ot") + 1] == "2000",
          "uložený stav s nemožným časom sa pri pokračovaní oreže a prepis sa dokončí od posledného dobrého segmentu")

    # L4: príliš veľa iného výstupu než segmentov zastaví prepis, stav ostane
    noise = [[0, 0, "RAW:junk line"]] * (rt.NOISE_LINES + 50)
    env(FAKE_DELAY=0, FAKE_SEGMENTS=json.dumps([[0, 1000, "Dobrý segment."]] + noise))
    noisy = job(make_audio("noisy.wav"), base / "state-noise")
    try:
        noisy.run()
        check(False, "záplava iného výstupu sa zastaví")
    except rt.TranscribeError as problem:
        check("output limit" in str(problem) and noisy.segments and leftovers() == [], "záplava iného výstupu sa zastaví, hotový segment ostane")

    # L3: už vyzdvihnutý proces sa nezabíja cez číslo skupiny (číslo mohol dostať cudzí proces)
    done = subprocess.Popen([sys.executable, "-c", "pass"])
    done.wait()
    calls: list = []
    original = os.killpg
    os.killpg = lambda *args: calls.append(args)
    try:
        rt.kill_group(done)
    finally:
        os.killpg = original
    check(calls == [], "kill_group na už vyzdvihnutom procese nič nezabíja")

    # L2: osirelé pracovné priečinky sa zmažú len keď patria nám, sú staré a pid už nebeží
    fake_tmp = base / "faketmp"
    fake_tmp.mkdir()
    dead = fake_tmp / "rsc-whisper-999999-abcd1234"
    alive = fake_tmp / f"rsc-whisper-{os.getpid()}-abcd1234"
    young = fake_tmp / "rsc-whisper-999998-abcd1234"
    other_name = fake_tmp / "rsc-whisperer-999999-abcd1234"
    for folder in (dead, alive, young, other_name):
        folder.mkdir()
    old = time.time() - 3600
    for folder in (dead, alive, other_name):
        os.utime(folder, (old, old))
    victim = base / "victim"
    victim.mkdir()
    link = fake_tmp / "rsc-whisper-999997-abcd1234"
    os.symlink(victim, link)
    os.utime(link, (old, old), follow_symlinks=False)
    removed = rt.clean_stale_work_dirs(temp=str(fake_tmp))
    check(removed == 1 and not dead.exists() and alive.exists() and young.exists() and other_name.exists() and link.is_symlink() and victim.exists(),
          "osirelý pracovný priečinok sa zmaže (žijúci pid, mladý, cudzie meno a odkaz nie)")

    # M3: originál sa nikdy nekopíruje do dočasného priečinka, ffmpeg dostane „file:“ + absolútnu cestu
    env(FAKE_DELAY=0, FAKE_SEGMENTS=SEGMENTS_ENV, FAKE_LOG=base / "argv-m3.log")
    dash = base / "-i evil.mp3"
    dash.write_bytes(b"ID3" + b"\0" * 100)
    copies: list = []
    real_copy, real_link = rt.shutil.copyfile, os.link
    media = {str(dash), str(base / "direct.wav")}
    rt.shutil.copyfile = lambda *a, **k: (copies.append(a) if str(a[0]) in media else None) or real_copy(*a, **k)
    os.link = lambda *a, **k: (copies.append(a) if str(a[0]) in media else None) or real_link(*a, **k)
    try:
        job(dash, base / "state-m3").run()
        job(make_audio("direct.wav"), base / "state-m3").run()
    finally:
        rt.shutil.copyfile, os.link = real_copy, real_link
    check(not copies and (base / "-i evil.txt").exists(), "originál sa nekopíruje ani nelinkuje do dočasného priečinka; meno začínajúce „-i“ je bezpečné")
    direct_argv = json.loads((base / "argv-m3.log").read_text().splitlines()[-1])
    check(direct_argv[-1] == str(base / "direct.wav"), "WAV sa číta priamo z originálu (absolútna cesta)")

    # L5: dlhé mená výstupov (v bajtoch, nie v znakoch)
    env(FAKE_DELAY=0, FAKE_SEGMENTS=SEGMENTS_ENV)
    long_audio = make_audio("ž" * 120 + ".wav")
    names = []
    for _round in range(2):
        names += [os.path.basename(m) for m in job(long_audio, base / "state-long", formats=("txt", "srt", "vtt")).run()]
    names += [os.path.basename(m) for m in job(long_audio, base / "state-long", formats=("txt", "srt", "vtt")).run()]
    job(long_audio, base / "state-long")  # len konštrukcia
    partial_job = job(long_audio, base / "state-long")
    partial_job.check_source()
    partial_job.segments = [(0, 1000, "x")]
    partial_job.save(sync=True)
    names += [os.path.basename(m) for m in job(long_audio, base / "state-long").save_partial(("txt", "srt"))]
    check(names and all(len(n.encode("utf-8")) <= 255 for n in names) and len(set(names)) == len(names),
          "dlhé mená: každý výstup (aj „2“, „3“ a čiastočný) sa zmestí do 255 bajtov a nič sa neprepíše")
    check(rt.fit_stem("é" * 200).encode("utf-8").decode("utf-8") == "é" * 75 and len(rt.fit_stem("😀" * 100).encode("utf-8")) <= 150,
          "fit_stem skracuje na bajty a nikdy nerozdelí znak")

    # L2 + M1: serve zabitý SIGKILL-om nenechá whisper bežať; saved s chybnou voľbou vždy odpovie
    env()
    kill_env = {**run_env, "FAKE_DELAY": "0.3", "FAKE_PID": str(base / "pid-kill"), "FAKE_SEGMENTS": json.dumps([[i * 1000, i * 1000 + 900, f"v{i}"] for i in range(40)])}
    serve2 = subprocess.Popen([sys.executable, str(rscc), "transcribe-serve"], env=kill_env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, text=True, bufsize=1)
    kill_audio = make_audio("kill.wav")
    for request in ({"cmd": "saved", "path": str(kill_audio), "model": str(fake_text), "state_dir": str(base / "kill-state"), "tag": 5},
                    {"cmd": "saved", "path": str(base / "missing.wav"), "model": str(model), "state_dir": str(base / "kill-state"), "tag": 6},
                    {"cmd": "saved", "path": str(kill_audio), "model": str(model), "language": "klingon", "state_dir": str(base / "kill-state"), "tag": 7}):
        serve2.stdin.write(json.dumps(request) + "\n")
    serve2.stdin.flush()
    replies = [json.loads(serve2.stdout.readline()) for _ in range(3)]
    check([r["event"] for r in replies] == ["saved"] * 3 and [r["tag"] for r in replies] == [5, 6, 7] and all(r["segments"] == 0 and r.get("message") for r in replies),
          "serve: saved s chybnou voľbou (zlý model, chýbajúci súbor, zlý jazyk) vždy odpovie, s textom chyby")
    serve2.stdin.write(json.dumps({"cmd": "start", "path": str(kill_audio), "model": str(model), "state_dir": str(base / "kill-state")}) + "\n")
    serve2.stdin.flush()
    pid_file = base / "pid-kill"
    end = time.time() + 15
    while time.time() < end and not (pid_file.exists() and pid_file.read_text().strip()):
        time.sleep(0.05)
    serve2.stdout.readline()
    whisper_pid = int(pid_file.read_text())
    serve2.kill()
    serve2.wait()

    def alive_pid(pid: int) -> bool:
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return False
        except OSError:
            return True
        return True
    end = time.time() + 10
    while time.time() < end and alive_pid(whisper_pid):
        time.sleep(0.1)
    check(not alive_pid(whisper_pid), "po zabití `rscc transcribe-serve` (SIGKILL) nezostane bežať whisper-cli")
    if alive_pid(whisper_pid):
        os.kill(whisper_pid, signal.SIGKILL)
else:
    print("preskočené: zámky zdroja, limity, siroty po SIGKILL (POSIX signály a skupiny procesov; falošné programy v podprocesoch) (len POSIX)")

# L2: ffprobe/ffmpeg s -format_whitelist: playlist vydávajúci sa za .mp3 sa odmietne (HLS aj concat); skutočný ffmpeg/ffprobe, ak sú
_real_ffmpeg, _real_ffprobe = shutil.which("ffmpeg"), shutil.which("ffprobe")
if _real_ffmpeg and _real_ffprobe and not ON_WINDOWS:
    _real_audio = base / "real.wav"
    subprocess.run([_real_ffmpeg, "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "sine=d=1", str(_real_audio)], check=True)
    _fake_mp3 = base / "disguised.mp3"
    _fake_mp3.write_text("#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXTINF:1,\n" + str(_real_audio) + "\n#EXT-X-ENDLIST\n")
    _concat_mp3 = base / "concat.mp3"
    _concat_mp3.write_text("ffconcat version 1.0\nfile 'real.wav'\n")   # relatívna cesta: bez whitelistu by ho ffmpeg prečítal
    _good_mp3 = base / "good.mp3"
    _made = subprocess.run([_real_ffmpeg, "-nostdin", "-loglevel", "error", "-i", str(_real_audio), str(_good_mp3)]).returncode == 0
    check(rt.probe_duration(_real_ffprobe, str(_real_audio)) is not None, "ffprobe s whitelistom stále číta skutočný WAV")
    if _made:
        check(rt.probe_duration(_real_ffprobe, str(_good_mp3)) is not None, "ffprobe s whitelistom stále číta skutočný MP3")
    check(rt.probe_duration(_real_ffprobe, str(_fake_mp3)) is None and rt.probe_duration(_real_ffprobe, str(_concat_mp3)) is None,
          "ffprobe odmietne HLS a concat zoznam skrytý v .mp3")
    for _bad in (_fake_mp3, _concat_mp3):
        _out = base / ("conv-" + _bad.name + ".wav")
        _code, _o, _e = rt.run_process([_real_ffmpeg, "-nostdin", "-hide_banner", "-loglevel", "error", "-protocol_whitelist", "file",
                                        "-format_whitelist", rt.FFPROBE_FORMATS, "-i", "file:" + str(_bad), "-vn", str(_out)], str(base), None)
        check(_code != 0 and not _out.exists(), f"ffmpeg s whitelistom odmietne {_bad.name} (kód {_code})")
check("-format_whitelist" in inspect.getsource(rt.Job.prepare_audio) and "-format_whitelist" in inspect.getsource(rt.probe_duration),
      "obe volania ffmpeg/ffprobe majú -format_whitelist")
check(rt._parent_death_prefix() in ([], [rt.SETPRIV, "--pdeathsig", "KILL", "--"]) and "preexec_fn" not in inspect.getsource(rt.run_process),
      "run_process nepoužíva preexec_fn (len voliteľný setpriv)")

print()
print("Zlyhalo: %d" % failed if failed else "Všetko v poriadku.")
sys.exit(1 if failed else 0)
