#!/usr/bin/env python3
"""Test príkazu rscc bez siete: prenosy cez jadro (RSYNCCOMMANDER_ENGINE), návratové kódy, obľúbené (+meno),
čítanie nastavení okna Qt a kontrolné súčty. Spúšťa ho scripts/test.sh; každý riadok „ok …“ alebo „FAIL …“."""
import json
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import rscc  # noqa: E402

failed = 0


def check(name: str, condition: bool, detail: str = "") -> None:
    global failed
    if condition:
        print(f"ok    {name}")
    else:
        failed += 1
        print(f"FAIL  {name}" + (f"\n        {detail}" if detail else ""))


work = Path(tempfile.mkdtemp(prefix="rscc-test-"))
env = dict(os.environ, RSYNCCOMMANDER_LANG="sk", NO_COLOR="1", XDG_CONFIG_HOME=str(work / "config"))


def run(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run([sys.executable, str(HERE / "rscc.py"), *args], capture_output=True, text=True, env=env,
                          stdin=subprocess.DEVNULL, timeout=120)


src = work / "zdroj č. 1"
(src / "pod priečinok").mkdir(parents=True)
(src / "a.txt").write_bytes("ahoj\n".encode())   # bez prevodu konca riadka (Windows by zapísal \r\n)
(src / "pod priečinok" / "b.txt").write_text("svet\n", encoding="utf-8")
dst = work / "cieľ"

# Prenosy a návratové kódy.
r = run("copy", str(src), str(dst))
check("copy: kód 0", r.returncode == 0, r.stdout + r.stderr)
check("copy: súbory sú v cieli/zdroj", (dst / src.name / "pod priečinok" / "b.txt").read_text() == "svet\n")
check("copy: overené", "overené" in r.stdout, r.stdout)
r = run("verify", str(src), str(dst))
check("verify: zhoda = kód 0", r.returncode == 0, r.stdout + r.stderr)
(dst / src.name / "a.txt").write_text("iné\n", encoding="utf-8")
os.utime(dst / src.name / "a.txt", (1_000_000_000, 1_000_000_000))
r = run("verify", str(src), str(dst))
check("verify: rozdiel = kód 2", r.returncode == 2 and "a.txt" in r.stdout, r.stdout + r.stderr)
r = run("compare", str(src), str(dst / src.name))
check("compare: rozdiel = kód 2", r.returncode == 2 and "a.txt" in r.stdout, r.stdout + r.stderr)
r = run("copy", str(src) + "/", str(work / "obsah"))
check("lomka na konci = len obsah", (work / "obsah" / "a.txt").is_file() and not (work / "obsah" / src.name).exists(),
      r.stdout + r.stderr)
r = run("copy", "-n", str(src), str(work / "nanečisto"))
check("--dry-run nič nevytvorí", r.returncode == 0 and not (work / "nanečisto" / src.name).exists(), r.stdout + r.stderr)
r = run("mirror", str(src), str(dst))
check("mirror bez --yes a bez terminálu = kód 3", r.returncode == 3 and "--yes" in r.stderr, r.stdout + r.stderr)
(dst / src.name / "navyše.txt").write_text("x", encoding="utf-8")
r = run("mirror", "--yes", str(src), str(dst))
check("mirror --yes zmaže navyše", r.returncode == 0 and not (dst / src.name / "navyše.txt").exists(), r.stdout + r.stderr)
(work / "presun.txt").write_text("p", encoding="utf-8")
r = run("move", str(work / "presun.txt"), str(work / "presunuté"))
check("move: zdroj zmizol až po prenose", r.returncode == 0 and not (work / "presun.txt").exists()
      and (work / "presunuté" / "presun.txt").is_file(), r.stdout + r.stderr)
r = run("copy", str(work / "neexistuje"), str(dst))
check("chýbajúci zdroj = kód 3", r.returncode == 3, r.stdout + r.stderr)
r = run("copie", "a", "b", "c")
check("neznámy príkaz = kód 3", r.returncode == 3, r.stdout + r.stderr)
r = run("copy", "--nieco", str(src), str(dst))
check("neznáma voľba = kód 3", r.returncode == 3, r.stdout + r.stderr)
r = run("copy", "--json", str(src), str(work / "json"))
lines = [json.loads(line) for line in r.stdout.splitlines() if line.strip()]
check("--json: posledný riadok je výsledok", r.returncode == 0 and lines and lines[-1].get("done") and lines[-1].get("verified"),
      r.stdout[-500:])
check("--json: fáza overovania je v priebehu", any(e.get("phase") == "verify" for e in lines), r.stdout[-500:])
r = run("ls", str(src))
check("ls: priečinky aj súbory", r.returncode == 0 and "pod priečinok/" in r.stdout and "a.txt" in r.stdout, r.stdout + r.stderr)
r = run("ls", str(work / "neexistuje"))
check("ls: chyba = kód 1", r.returncode == 1, r.stdout + r.stderr)

# Kontrolné súčty.
r = run("sum", str(src / "a.txt"))
import hashlib  # noqa: E402
check("sum: sha256", r.stdout.split()[0] == hashlib.sha256(b"ahoj\n").hexdigest(), r.stdout)
(src / "SHA256SUMS").write_text(r.stdout.split()[0] + "  a.txt\n0000000000000000000000000000000000000000000000000000000000000000  pod priečinok/b.txt\n"
                                "1111111111111111111111111111111111111111111111111111111111111111  ../mimo.txt\n", encoding="utf-8")
r = run("sum", "--check", str(src / "SHA256SUMS"))
check("sum --check: nezhoda = kód 2, mimo priečinka sa nečíta", r.returncode == 2 and "1 z 2" in r.stdout, r.stdout + r.stderr)
r = run("sum", "--crc32", str(src / "a.txt"))
check("sum --crc32", r.returncode == 0 and len(r.stdout.split()[0]) == 8, r.stdout)

# Písma sveta v názvoch priečinkov: kopírovanie, overenie a presun (na Windowse ostával zdrojový priečinok).
world = work / "svet"
names = ["日本語の写真", "한국어 폴더", "中文文件夹", "繁體中文", "مجلد عربي", "می\u200cخواهم", "👨\u200d👩\u200d👧", "שלום"]
for name in names:
    (world / name).mkdir(parents=True)
    (world / name / f"{name}.txt").write_text(name, encoding="utf-8")
r1 = run("copy", str(world), str(work / "svet-kópia"))
r2 = run("verify", str(world), str(work / "svet-kópia"))
r3 = run("move", *[str(world / n) for n in names], str(work / "svet-presun"))
moved = all((work / "svet-presun" / n / f"{n}.txt").read_text(encoding="utf-8") == n for n in names)
check("písma sveta (japonské, kórejské, čínske, arabské, perzské, emoji): copy, verify, move bez zvyškov v zdroji",
      r1.returncode == 0 and r2.returncode == 0 and r3.returncode == 0 and moved and not any(world.iterdir()),
      f"{r1.stdout}{r2.stdout}{r3.stdout}{r3.stderr}{sorted(p.name for p in world.iterdir())}"[:2000])

# Oddeľovače riadkov v názve (U+2028, U+0085): zmenený súbor musí overenie aj porovnanie nájsť, ls ho vypíše.
odd = work / "oddeľovače"
odd.mkdir()
for name in ("ls\u2028sep", "nel\x85x"):
    (odd / name).write_text("hello world", encoding="utf-8")
r = run("copy", str(odd), str(work / "odd-cieľ"))
for name in ("ls\u2028sep", "nel\x85x"):
    copy = work / "odd-cieľ" / odd.name / name
    stamp = copy.stat()
    copy.write_text("hellO world", encoding="utf-8")
    os.utime(copy, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
r1 = run("verify", str(odd), str(work / "odd-cieľ"))
r2 = run("compare", "-c", str(odd), str(work / "odd-cieľ" / odd.name))
r3 = run("ls", "-a", "--json", str(odd))
check("U+2028/U+0085 v názve: verify a compare -c nájdu zmenu, ls --json funguje",
      r.returncode == 0 and r1.returncode == 2 and r2.returncode == 2 and r3.returncode == 0
      and len(json.loads(r3.stdout)["entries"]) == 2, f"{r.stdout}{r1.stdout}{r2.stdout}{r3.stdout}{r3.stderr}"[:2000])
if os.name != "nt":   # Windows medzeru na konci názvu nedovolí
    (src / "medzera ").write_text("x", encoding="utf-8")
    (src / "SUMS-medzera").write_text(run("sum", str(src / "medzera ")).stdout.split()[0] + "  medzera \n",
                                      encoding="utf-8")
    r = run("sum", "--check", str(src / "SUMS-medzera"))
    check("sum --check: medzera na konci názvu", r.returncode == 0, r.stdout + r.stderr)
    (src / "medzera ").unlink()
    (src / "SUMS-medzera").unlink()
# Zoznam súčtov z cudzieho priečinka: C:meno, \\server, NUL v mene ani FIFO nič nezaseknú a nečítajú sa.
hostile = work / "cudzie súčty"
hostile.mkdir()
lines = ["0" * 64 + "  C:tajné", "0" * 64 + "  \\\\server\\x", "\\" + "0" * 64 + "  nul\\x00x", "0" * 64 + "  fifo"]
if hasattr(os, "mkfifo"):
    os.mkfifo(hostile / "fifo")
(hostile / "SUMS").write_text("\n".join(lines) + "\n", encoding="utf-8")
try:
    r = subprocess.run([sys.executable, str(HERE / "rscc.py"), "sum", "--check", str(hostile / "SUMS")],
                       capture_output=True, text=True, env=env, stdin=subprocess.DEVNULL, timeout=20)
    check("sum --check: cudzí zoznam (C:, UNC, NUL, FIFO) bez pádu a zaseknutia",
          r.returncode in (1, 2) and "Traceback" not in r.stderr, r.stdout + r.stderr)
except subprocess.TimeoutExpired:
    check("sum --check: cudzí zoznam (C:, UNC, NUL, FIFO) bez pádu a zaseknutia", False, "zasekol sa")

# Nastavenia okna Qt (Linux): presne to, čo zapísal QSettings v Qt 6.
check("INI: úvodzovky a spätné lomky", rscc.qt_ini_unescape(
    r'"[{\"path\": \"/home/x/Fotky \x10d. 1\", \"name\": \"Z\\\"a\"}]"') == '[{"path": "/home/x/Fotky č. 1", "name": "Z\\"a"}]')
check("INI: diakritika ako UTF-8", rscc.qt_ini_unescape('"ľščť, \\"x\\""') == 'ľščť, "x"')
check("INI: hodnota bez úvodzoviek", rscc.qt_ini_unescape(r'{\"a\": 1}') == '{"a": 1}')
check("INI: @@ na začiatku", rscc.qt_ini_unescape("@@divné") == "@divné")

rscc.LANG_CODE = "sk"
rscc.Settings._cache = {"favorites": json.dumps([
    {"path": str(src), "name": "Zálohy"}, {"path": "user@server:/data/fotky", "name": ""},
    {"path": "/a/rovnaké", "name": ""}, {"path": "/b/rovnaké", "name": ""}]),
    "favoriteNames": {}, "sshPorts": json.dumps({"user@server": 2222, "zlý": "x"})} if not rscc.ON_MAC else {
    "favorites": [str(src), "user@server:/data/fotky", "/a/rovnaké", "/b/rovnaké"], "favoriteNames": {str(src): "Zálohy"}}
check("+meno", rscc.Favorites.resolve("+zálohy") == str(src))
check("+meno/podpriečinok", rscc.Favorites.resolve("+Zálohy/pod priečinok") == str(src) + "/pod priečinok")
check("+server bez názvu podľa priečinka", rscc.Favorites.resolve("+fotky/2026") == "user@server:/data/fotky/2026")
for bad, label in (("+nič", "neexistuje"), ("+rovnaké", "nejednoznačné")):
    try:
        rscc.Favorites.resolve(bad)
        check(f"+meno {label} = chyba", False)
    except rscc.UsageError:
        check(f"+meno {label} = chyba", True)
check("obyčajná cesta ostane", rscc.Favorites.resolve("/x/+y") == "/x/+y")
if not rscc.ON_MAC:
    check("porty serverov pre jadro, zlé hodnoty vynechané",
          json.loads(rscc.Servers.environment()["RSC_SSH_PORTS"]) == {"user@server": 2222})

# Riadiace znaky v názvoch zo servera sa do terminálu nedostanú.
check("ESC v názve je viditeľné \\x1b", rscc.safe("a\x1b]0;x\x07b\x9b") == "a\\x1b]0;x\\x07b\\x9b")
if not rscc.ON_WINDOWS:   # NTFS riadiace znaky v názvoch nedovolí
    (src / "zlý\x1b[31mnázov").write_text("x", encoding="utf-8")
    r = run("ls", str(src))
    check("ls: ESC z názvu súboru sa nevypíše", "\x1b" not in r.stdout and "\\x1b[31m" in r.stdout, repr(r.stdout))

# Cesty: server vs. miestna cesta.
check("server:/cesta je server", rscc.is_remote("user@server:/a") and rscc.is_remote("server:a"))
check("miestna cesta s dvojbodkou nie je server", not rscc.is_remote("./a:b") and not rscc.is_remote("/x/a:b"))

# Heslo sa vydá len na výzvu, ktorú ssh skladá samo.
check("askpass: presná výzva", rscc.askpass_account("user@server", "user@server's password: ") == "user@server")
check("askpass: cudzia výzva nie", rscc.askpass_account("user@server", "Verification code:") is None)
check("askpass: podvrhnutý server nie", rscc.askpass_account("server", "x y@server's password:") is None)

# Obľúbené: pridať a odobrať z rscc, ten istý zoznam ako okno (len testovacie miesto, nie nastavenia používateľa)
rscc.Settings._cache = None
if rscc.ON_MAC:
    rscc.MAC_DOMAIN = env["RSCC_SETTINGS_DOMAIN"] = "local.rsynccommander.selftest"
    subprocess.run(["defaults", "delete", rscc.MAC_DOMAIN], capture_output=True)
elif rscc.ON_WINDOWS:
    rscc.WIN_SETTINGS_KEY = env["RSCC_SETTINGS_KEY"] = r"Software\rsync-commander\rsync-commander-selftest"
else:
    os.environ["XDG_CONFIG_HOME"] = str(work / "config")
    ini = rscc.qt_ini_path()
    ini.parent.mkdir(parents=True)
    ini.write_text('[General]\nsshPorts="{\\"srv\\": 2222}"\nfavorites="[{\\"path\\": \\"/x\\", \\"name\\": \\"Ďaleko \\\\\\"citát\\\\\\"\\", '
                   '\\"color\\": \\"red\\", \\"icon\\": \\"1f4c1\\"}]"\n\n[window]\ngeometry=@ByteArray(abc)\n', encoding="utf-8")
before = rscc.Favorites.load()
check("obľúbené: zoznam pred zmenou", bool(before) or rscc.ON_MAC or rscc.ON_WINDOWS, repr(before))
r = run("fav", "add", str(src), "--name", "zdroj test")
check("fav add pridá priečinok s menom", r.returncode == 0 and "zdroj test" in r.stdout, r.stdout + r.stderr)
r = run("fav", "add", "srv:/data/zálohy")
check("fav add server (meno = posledný priečinok)", r.returncode == 0, r.stdout + r.stderr)
rscc.Settings._cache = None
paths = [i["path"] for i in rscc.Favorites.load()]
check("obľúbené: nové sú v zozname, staré ostali", str(src.resolve()) in paths and "srv:/data/zálohy" in paths
      and all(p in paths for p in [b["path"] for b in before]), repr(paths))
r = run("ls", "+zdroj test")
check("nová obľúbená funguje v príkazoch (+meno)", r.returncode == 0 and "a.txt" in r.stdout, r.stdout + r.stderr)
r = run("fav", "remove", "zálohy")
rscc.Settings._cache = None
check("fav remove podľa mena", r.returncode == 0 and "srv:/data/zálohy" not in [i["path"] for i in rscc.Favorites.load()],
      r.stdout + r.stderr)
check("fav remove neexistujúcej = kód 3", run("fav", "remove", "nie-je-taká").returncode == 3)
if not rscc.ON_MAC and not rscc.ON_WINDOWS:
    text = ini.read_text(encoding="utf-8")
    check("obľúbené: ostatné nastavenia okna ostali", "sshPorts=" in text and "geometry=@ByteArray(abc)" in text, text)
    raw = rscc.Favorites.raw()
    check("obľúbené: farba, ikona a meno s úvodzovkami ostali", raw and raw[0].get("color") == "red"
          and raw[0].get("icon") == "1f4c1" and raw[0].get("name") == 'Ďaleko "citát"', repr(raw[:1]))
    try:   # to isté musí prečítať okno appky (Qt), ak je PySide6
        from PySide6.QtCore import QSettings
        qt = QSettings(str(ini), QSettings.Format.IniFormat)
        items = json.loads(qt.value("favorites"))
        check("obľúbené: okno appky (Qt) prečíta zoznam z rscc", [i["path"] for i in items] == [i["path"] for i in raw]
              and items[0]["name"] == 'Ďaleko "citát"', repr(items))
    except ImportError:
        print("skip  Qt nie je – kontrola čítania oknom preskočená")
if rscc.ON_MAC:
    subprocess.run(["defaults", "delete", rscc.MAC_DOMAIN], capture_output=True)
    (Path.home() / "Library" / "Preferences" / f"{rscc.MAC_DOMAIN}.plist").unlink(missing_ok=True)
if rscc.ON_WINDOWS:
    import winreg
    winreg.DeleteKey(winreg.HKEY_CURRENT_USER, rscc.WIN_SETTINGS_KEY)

# Uložené heslá: cez ssh, bez plochy, so zákazom správcu alebo premennou sa peňaženka nepoužije.
saved_env = {k: os.environ.pop(k) for k in ("SSH_CONNECTION", "SSH_CLIENT", "SSH_TTY", "RSCC_SAVED_PASSWORDS") if k in os.environ}
policy = work / "policy.conf"
rscc.policy_file = lambda: policy
os.environ["SSH_CONNECTION"] = "10.0.0.1 5000 10.0.0.2 22"
check("heslá: cez ssh sa peňaženka nepoužije", rscc.Secrets.blocked() == "ssh" and not rscc.Secrets.available())
check("heslá: rozhodnutie ide aj do jadra a askpass", rscc.engine_env().get("RSCC_SAVED_PASSWORDS") == "off")
del os.environ["SSH_CONNECTION"]
os.environ["RSCC_SAVED_PASSWORDS"] = "off"
check("heslá: RSCC_SAVED_PASSWORDS=off", rscc.Secrets.blocked() == "env")
del os.environ["RSCC_SAVED_PASSWORDS"]
policy.write_text("# nastavenie správcu\nSaved-Passwords = Off   # žiadne uložené heslá\n", encoding="utf-8")
check("heslá: zákaz správcu v policy.conf", rscc.Secrets.blocked() == "policy" and not rscc.Secrets.available())
policy.write_text("saved-passwords = on\n", encoding="utf-8")
if not rscc.ON_WINDOWS and not rscc.ON_MAC:
    display = {k: os.environ.pop(k) for k in ("DISPLAY", "WAYLAND_DISPLAY") if k in os.environ}
    check("heslá: bez plochy (server) sa peňaženka nepoužije", rscc.Secrets.blocked() == "desktop")
    os.environ.update(display)
rscc.Settings._cache = {"saveServerPasswords": "false"}   # vypnuté v Nastaveniach okna (Qt INI)
check("heslá: osobné vypnutie v Nastaveniach okna", rscc.Secrets.blocked() == "user")
rscc.Settings._cache = {"saveServerPasswords": False}     # macOS (bool)
check("heslá: osobné vypnutie (macOS)", rscc.Secrets.blocked() == "user")
rscc.Settings._cache = None
if not rscc.is_admin():   # ako správca by test zapísal skutočný súbor – vtedy sa preskočí
    r = run("policy", "saved-passwords", "off")
    check("rscc policy bez správcu odmietne", r.returncode == 1 and "sudo" in r.stderr, r.stdout + r.stderr)
check("rscc policy zle zadané = kód 3", run("policy", "saved-passwords", "možno").returncode == 3)
os.environ.update(saved_env)

# Presmerovaný výstup vo Windowse (cp1250): ✓ z jadra nesmie zhodiť rscc.
r = subprocess.run([sys.executable, str(HERE / "rscc.py"), "copy", str(src), str(work / "cp1250")], capture_output=True,
                   env=dict(env, PYTHONIOENCODING="cp1250"), stdin=subprocess.DEVNULL, timeout=120)
check("výstup v cp1250 (presmerovanie vo Windowse) nespadne na ✓", r.returncode == 0 and b"Traceback" not in r.stderr,
      r.stderr.decode("utf-8", "replace")[-500:])

# rscc mcp: protokol MCP cez stdin/stdout (initialize, nástroje, prenos s overením, logy, zákaz presunu).
mcp_src = work / "mcp zdroj"
mcp_src.mkdir()
(mcp_src / "faktúra 1.pdf").write_bytes(b"%PDF-1.4 test")
(mcp_src / "poznámka.txt").write_text("ahoj\n", encoding="utf-8")
# Priečinok s programami na PATH vnútri povolenej oblasti: nesmie byť cieľom ani sa doň nesmie nič dostať.
mcp_tree = work / "mcp strom"
mcp_programs = mcp_tree / "programy"
mcp_programs.mkdir(parents=True)
(mcp_tree / "obyčajný.txt").write_text("z", encoding="utf-8")
(mcp_programs / "nástroj").write_text("#!/bin/sh\n", encoding="utf-8")
mcp = subprocess.Popen([sys.executable, str(HERE / "rscc.py"), "mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE, env=dict(env, PATH=str(mcp_programs) + os.pathsep + env.get("PATH", "")),
                       text=True, encoding="utf-8")
counter = iter(range(1, 1000))


def ask(method: str, params: dict | None = None) -> dict:
    number = next(counter)
    mcp.stdin.write(json.dumps({"jsonrpc": "2.0", "id": number, "method": method, "params": params or {}}) + "\n")
    mcp.stdin.flush()
    reply = json.loads(mcp.stdout.readline())
    assert reply.get("id") == number, reply
    return reply


def tool(name: str, **arguments) -> tuple[bool, object]:
    result = ask("tools/call", {"name": name, "arguments": arguments})["result"]
    text = result["content"][0]["text"]
    try:
        value = json.loads(text)
    except ValueError:
        value = text
    return not result.get("isError"), value


try:
    hello = ask("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "test", "version": "1"}})
    check("mcp: initialize", hello["result"]["protocolVersion"] == "2025-06-18"
          and "tools" in hello["result"]["capabilities"], json.dumps(hello))
    mcp.stdin.write(json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}) + "\n")
    names = {t["name"] for t in ask("tools/list")["result"]["tools"]}
    check("mcp: zoznam nástrojov", {"list_folder", "start_transfer", "transfer_status", "recent_transfers"} <= names, str(names))
    check("mcp: nenúka vymazanie celého zariadenia", not any("wipe" in n or "device" in n or "erase" in n for n in names), str(names))
    ok, listing = tool("list_folder", path=str(mcp_src))
    check("mcp: list_folder", ok and sorted(e["name"] for e in listing["entries"]) == ["faktúra 1.pdf", "poznámka.txt"], str(listing))
    ok, found = tool("find_files", folder=str(work), mask="*.PDF")
    check("mcp: find_files (maska bez ohľadu na veľkosť)", ok and [Path(f["path"]).name for f in found["files"]] == ["faktúra 1.pdf"], str(found))
    target = work / "mcp cieľ"
    ok, started = tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination=str(target))
    check("mcp: start_transfer vráti id hneď", ok and started.get("id") == 1, str(started))
    status = {}
    for _ in range(300):
        ok, status = tool("transfer_status", id=1)
        if status.get("state") != "running":
            break
        time.sleep(0.1)
    check("mcp: prenos s overením", status.get("state") == "succeeded" and status.get("verified")
          and (target / mcp_src.name / "poznámka.txt").read_text(encoding="utf-8") == "ahoj\n", str(status))
    ok, refused = tool("start_transfer", mode="mirror", sources=[str(mcp_src)], destination=str(target))
    check("mcp: zrkadlenie bez --allow-changes odmietnuté", not ok and "--allow-changes" in refused and (target / mcp_src.name).exists(), str(refused))
    (target / mcp_src.name / "poznámka.txt").write_text("zmenené\n", encoding="utf-8")
    ok, again = tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination=str(target))
    for _ in range(300):
        ok, status = tool("transfer_status", id=again["id"])
        if status.get("state") != "running":
            break
        time.sleep(0.1)
    check("mcp: kopírovanie bez --allow-changes neprepíše existujúci súbor",
          (target / mcp_src.name / "poznámka.txt").read_text(encoding="utf-8") == "zmenené\n", str(status))
    (target / mcp_src.name / "poznámka.txt").write_text("ahoj\n", encoding="utf-8")
    original = (mcp_src / "poznámka.txt").stat()
    os.utime(target / mcp_src.name / "poznámka.txt", (original.st_atime, original.st_mtime))
    hidden = work / ".ssh-test"
    hidden.mkdir()
    ok, refused = tool("start_transfer", mode="copy", sources=[str(mcp_src / "poznámka.txt")], destination=str(hidden))
    ok2, refused2 = tool("start_transfer", mode="copy", sources=[str(hidden)], destination=str(target))
    ok3, refused3 = tool("list_folder", path="\\\\server\\share")
    check("mcp: skryté priečinky a sieťové cesty Windowsu sa odmietnu", not ok and not ok2 and not ok3
          and "hidden" in refused and "hidden" in refused2 and "network" in refused3, f"{refused} | {refused2} | {refused3}")
    # skryté položky zvnútra priečinka sa neprenesú; odkaz do skrytého priečinka a „..“ na serveri sa odmietnu
    nested = work / "mcp s tajným"
    (nested / ".tajné").mkdir(parents=True)
    (nested / ".tajné" / "kľúč").write_text("x", encoding="utf-8")
    (nested / "obyčajný.txt").write_text("y", encoding="utf-8")
    ok, third = tool("start_transfer", mode="copy", sources=[str(nested)], destination=str(target))
    for _ in range(300):
        ok, status = tool("transfer_status", id=third["id"])
        if status.get("state") != "running":
            break
        time.sleep(0.1)
    check("mcp: skryté položky vnútri priečinka sa neprenesú", (target / nested.name / "obyčajný.txt").exists()
          and not (target / nested.name / ".tajné").exists(), str(status))
    refusals = []
    if not rscc.ON_WINDOWS:
        link = work / "odkaz"
        link.symlink_to(hidden)
        refusals.append(tool("start_transfer", mode="copy", sources=[str(mcp_src / "poznámka.txt")], destination=str(link)))
    refusals.append(tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination="srv.example:data/../.ssh"))
    refusals.append(tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination="srv.example:/etc/cron.d"))
    refusals.append(tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination="srv.example://etc/cron.d"))
    refusals.append(tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination="srv.example:~root/x"))
    refusals.append(tool("start_transfer", mode="copy", sources=["srv.example:/e?c/passwd"], destination=str(target)))
    refusals.append(tool("start_transfer", mode="copy", sources=[str(nested)], destination=str(target), exclude=["+ .tajné"]))
    check("mcp: odkaz do skrytého priečinka, „..“ a systémový priečinok na serveri sa odmietnu",
          all(not ok for ok, _ in refusals), str(refusals))
    ok, compared = tool("compare_folders", left=str(mcp_src), right=str(target / mcp_src.name))
    check("mcp: compare_folders", ok and compared["same"], str(compared))
    ok, sums = tool("checksums", paths=[str(mcp_src / "poznámka.txt")])
    check("mcp: checksums", ok and sums[0].get("sha256") == rscc.file_digest(str(mcp_src / "poznámka.txt"), "sha256"), str(sums))
    ok, bad = tool("list_folder", path="-oProxyCommand=touch x:path")
    ok2, bad2 = tool("list_folder", path="user@-oProxyCommand=id:/x")
    check("mcp: cesta ako prepínač sa odmietne", not ok and not ok2 and "valid" in bad and "valid" in bad2, f"{bad} | {bad2}")

    def finished(number: int) -> dict:
        state = {}
        for _ in range(300):
            _ok, state = tool("transfer_status", id=number)
            if not isinstance(state, dict) or state.get("state") != "running":
                break
            time.sleep(0.1)
        return state

    # Zoznam povolených miest: mimo domova, dočasného priečinka a externých diskov nič (koreň disku, priečinok Pythonu).
    # Vo Windowse koreň systémového disku: iný disk (napr. D:\ na CI) je povolený ako externý disk.
    root = (os.environ.get("SystemDrive", "C:") + "\\") if os.name == "nt" else os.path.abspath(os.sep)
    outside = [tool("start_transfer", mode="copy", sources=[str(mcp_src / "poznámka.txt")], destination=root, dry_run=True),
               tool("start_transfer", mode="copy", sources=[root], destination=str(target), dry_run=True),
               tool("start_transfer", mode="copy", sources=[str(mcp_src / "poznámka.txt")],
                    destination=str(Path(sys.executable).resolve().parent), dry_run=True),
               tool("list_folder", path=root), tool("find_files", folder=root, mask="*"),
               tool("compare_folders", left=root, right=str(target)), tool("checksums", paths=[os.path.abspath(sys.executable)])]
    check("mcp: miesta mimo povolených sa odmietnu (aj na čítanie)",
          all(not ok for ok, _ in outside[:6]) and "error" in outside[6][1][0], str(outside)[:2000])
    # Priečinok na PATH: cieľ ani podpriečinok nie; zvnútra kopírovaného priečinka sa neprenesie; zdroj „programy“
    # skopírovaný do jeho rodiča (mcp strom) by ho vytvoril – zakotvený vzor ho vynechá.
    path_refused = [tool("start_transfer", mode="copy", sources=[str(mcp_src / "poznámka.txt")], destination=str(mcp_programs)),
                    tool("start_transfer", mode="copy", sources=[str(mcp_src / "poznámka.txt")],
                         destination=str(mcp_programs / "pod"))]
    ok, started = tool("start_transfer", mode="copy", sources=[str(mcp_tree)], destination=str(target))
    tree_state = finished(started["id"]) if ok else started
    other = work / "mcp iný" / "programy"
    other.mkdir(parents=True)
    (other / "podvrh").write_text("#!/bin/sh\n", encoding="utf-8")
    ok2, started2 = tool("start_transfer", mode="copy", sources=[str(other)], destination=str(mcp_tree))
    other_state = finished(started2["id"]) if ok2 else started2
    check("mcp: priečinok s programami (PATH) sa nezmení ani neprenesie",
          all(not ok for ok, _ in path_refused) and "PATH" in path_refused[0][1]
          and (target / mcp_tree.name / "obyčajný.txt").exists() and not (target / mcp_tree.name / "programy").exists()
          and not (mcp_programs / "podvrh").exists(), f"{path_refused} | {tree_state} | {other_state}")
    # Knižnica bez ohľadu na veľkosť písmen (disk macOS/Windowsu ju nerozlišuje) sa zvnútra priečinka neprenesie.
    library = work / "mcp knižnica"
    (library / "library" / "LaunchAgents").mkdir(parents=True)
    (library / "library" / "LaunchAgents" / "agent.plist").write_text("x", encoding="utf-8")
    (library / "dobrý.txt").write_text("x", encoding="utf-8")
    ok, started = tool("start_transfer", mode="copy", sources=[str(library)], destination=str(target))
    lib_state = finished(started["id"]) if ok else started
    check("mcp: library/LaunchAgents (malými) sa neprenesie", (target / library.name / "dobrý.txt").exists()
          and not (target / library.name / "library").exists(), str(lib_state))
    refused_local = [tool("start_transfer", mode="copy", sources=[str(mcp_src / "poznámka.txt")],
                          destination=str(work / "x" / "Documents" / "WindowsPowerShell")),
                     tool("start_transfer", mode="copy", sources=[str(mcp_src / "poznámka.txt")],
                          destination=str(work / "x" / "Start Menu" / "Programs" / "Startup")),
                     tool("start_transfer", mode="copy", sources=[str(mcp_src / "poznámka.txt")],
                          destination=str(work / "x" / "launchagents")),
                     tool("start_transfer", mode="copy", sources=[str(mcp_src / "poznámka.txt")],
                          destination=str(Path.home() / "bin")),
                     tool("start_transfer", mode="copy", sources=[str(mcp_src / "poznámka.txt")],
                          destination=str(Path.home() / "Applications"))]
    check("mcp: profily PowerShellu, Startup, LaunchAgents, ~/bin a ~/Applications sa odmietnu",
          all(not ok for ok, _ in refused_local), str(refused_local))
    # Démon rsyncu (rsync://, server::) nikde, ani pri porovnaní a výpise.
    daemon = [tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination="rsync://127.0.0.1:9/upload", dry_run=True),
              tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination="RSYNC://127.0.0.1/x", dry_run=True),
              tool("start_transfer", mode="copy", sources=["127.0.0.1::modul/ls"], destination=str(target), dry_run=True),
              tool("compare_folders", left=str(mcp_src), right="rsync://127.0.0.1:9/x"),
              tool("compare_folders", left=str(mcp_src), right="127.0.0.1::x"),
              tool("list_folder", path="rsync://127.0.0.1:9/x"), tool("list_folder", path="127.0.0.1::x")]
    check("mcp: démon rsyncu (rsync://, server::) sa odmietne", all(not ok and "daemon" in text for ok, text in daemon),
          str(daemon))
    # Server: mená bez ohľadu na veľkosť písmen, tvary Windowsu a ďalšie systémové priečinky.
    remote = ["srv.example:Library/LaunchAgents", "srv.example:/home/u/.SSH", "srv.example:C:/Windows/System32",
              "srv.example:c:\\Program Files\\x", "srv.example:/cygdrive/c/windows", "srv.example:/mnt/c/ProgramData",
              "srv.example:AppData/Roaming/Microsoft/Windows/Start Menu/Programs/Startup",
              "srv.example:Documents/WindowsPowerShell", "srv.example:/var/root/x", "srv.example:/LIB64",
              "srv.example:/opt/x", "srv.example:/private/etc/x", "srv.example:/var/cron/tabs", "srv.example:/System/x"]
    remote_refused = [tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination=r, dry_run=True) for r in remote]
    check("mcp: chránené miesta na serveri sa odmietnu", all(not ok for ok, _ in remote_refused),
          str(list(zip(remote, remote_refused))))
    # Profil PowerShellu a Startup podľa samotného mena: zdroj „WindowsPowerShell“ do Documents ho nevytvorí;
    # dlhé s (ſ) = s na disku macOS a Windowsu; server: len povolené miesta, bez spätných lomiek a C:priečinok.
    plant = work / "stiahnuté" / "WindowsPowerShell"
    plant.mkdir(parents=True, exist_ok=True)
    (plant / "profile.ps1").write_text("calc", encoding="utf-8")
    (work / "stiahnuté" / "Startup").mkdir(exist_ok=True)
    (work / "stiahnuté" / "Startup" / "x.lnk").write_text("x", encoding="utf-8")
    documents = work / "Documents"
    documents.mkdir(exist_ok=True)
    ok_a, _ = tool("start_transfer", mode="copy", sources=[str(plant)], destination=str(documents), dry_run=False)
    ok_b, job = tool("start_transfer", mode="copy", sources=[str(work / "stiahnuté")], destination=str(documents),
                     contents=True, dry_run=False)
    if ok_b:
        finished(job["id"])
    long_s = [tool("list_folder", path=str(work / "Applicationſ")), tool("list_folder", path=str(work / "Libraryſ"))] \
        if sys.platform == "darwin" else []
    check("mcp: WindowsPowerShell a Startup sa neprenesú ani zvnútra priečinka",
          not ok_a and not (documents / "WindowsPowerShell").exists() and not (documents / "Startup").exists()
          and not any(documents.rglob("profile.ps1")), f"{ok_a} {ok_b} {list(documents.rglob('*'))}")
    remote_more = ["srv.example:/var/www/html", "srv.example:/srv/x", "srv.example:C:/inetpub/wwwroot",
                   "srv.example:C:x", "srv.example:\\\\attacker\\share", "srv.example:/home/u/public_html",
                   "srv.example:~/Applicationſ", "srv.example:/mnt/c/Windows", "srv.example:Documents/PowerShell",
                   "srv.example:/var/www/home/x", "srv.example:/volume1/web/x", "srv.example:/share/Qweb",
                   "srv.example:/mnt/disk/home/u/bin", "srv.example:/volume1/homes/u/Applications",
                   "srv.example:C:/Users/All Users/chocolatey/bin", "srv.example:/cygdrive/c/Users/Default/x",
                   "srv.example:Documents/W\u0131ndowsPowerShell", "srv.example:~/L\u0131brary", "srv.example:/volume1/@appstore/x",
                   "srv.example:C:/Users/All Users./x", "srv.example:C:/Users/ALLUSE~1/x", "srv.example:Documents/Startup "]
    more_refused = [tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination=r, dry_run=True)
                    for r in remote_more]
    check("mcp: server – len domov, /tmp a disky; webový priečinok, \\, C:x a dlhé s sa odmietnu",
          all(not ok for ok, _ in more_refused + long_s), str(list(zip(remote_more, more_refused))) + str(long_s))
    # Kôš a záznamy systému Windows (aj na USB disku): nevypíšu sa, neprehľadajú ani neprenesú.
    for odd in ("$RECYCLE.BIN", "System Volume Information"):
        (work / odd).mkdir(exist_ok=True)
        (work / odd / "tajné.txt").write_text("x", encoding="utf-8")
    ok, listing = tool("list_folder", path=str(work))
    ok2, found = tool("find_files", folder=str(work), mask="tajné*")
    sys_refused = [tool("list_folder", path=str(work / "$RECYCLE.BIN")),
                   tool("checksums", paths=[str(work / "System Volume Information" / "tajné.txt")])]
    check("mcp: $RECYCLE.BIN a System Volume Information sa nevypíšu ani neprehľadajú",
          ok and ok2 and not any(e["name"] in ("$RECYCLE.BIN", "System Volume Information") for e in listing["entries"])
          and not found["files"] and not sys_refused[0][0] and "sha256" not in str(sys_refused[1][1]),
          f"{listing} | {found} | {sys_refused}"[:2000])
    # Domovský priečinok na serveri: ~/bin a ~/Applications (aj relatívne a /home/<meno>/…), zdroj „bin“ do neho tiež nie.
    (work / "bin").mkdir(exist_ok=True)
    home_remote = ["srv.example:~/bin", "srv.example:bin/x", "srv.example:/home/u/Bin", "srv.example:~/APPLICATIONS/x",
                   "srv.example:/Users/u/bin", "srv.example:/", "srv.example:/home", "srv.example:/Users/",
                   "srv.example:/var/home", "srv.example:/var/home/u/bin"]
    home_refused = [tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination=r, dry_run=True)
                    for r in home_remote]
    home_refused += [tool("start_transfer", mode="copy", sources=[str(work / "bin")], destination=r, dry_run=True)
                     for r in ("srv.example:", "srv.example:~", "srv.example:/home/u")]
    check("mcp: ~/bin a ~/Applications na serveri sa odmietnu", all(not ok for ok, _ in home_refused),
          str(home_refused))
    # hidden=true bez --allow-changes nič nezmení; skrytý priečinok sa nedá vypísať, porovnať ani spočítať.
    (hidden / "kľúč").write_text("tajné", encoding="utf-8")
    ok, listing = tool("list_folder", path=str(work), hidden=True)
    ok2, found = tool("find_files", folder=str(work), mask="*", hidden=True)
    read_refused = [tool("list_folder", path=str(hidden), hidden=True), tool("find_files", folder=str(hidden), mask="*"),
                    tool("compare_folders", left=str(hidden), right=str(target))]
    ok3, sums = tool("checksums", paths=[str(hidden / "kľúč")])
    check("mcp: skryté položky sa nevypíšu ani pri hidden=true",
          ok and ok2 and not any(e["name"].startswith(".") for e in listing["entries"])
          and not any("/." in f["path"].replace("\\", "/") for f in found["files"])
          and all(not ok for ok, _ in read_refused) and "error" in sums[0] and "sha256" not in sums[0],
          f"{listing} | {found} | {read_refused} | {sums}"[:3000])
    # Kontrolné súčty len obyčajných súborov (priečinok, FIFO by čakal donekonečna).
    special = [str(mcp_src)]
    if hasattr(os, "mkfifo"):
        os.mkfifo(work / "mcp fifo")
        special.append(str(work / "mcp fifo"))
    ok, sums = tool("checksums", paths=special)
    check("mcp: checksums odmietne priečinok a FIFO", ok and all("error" in item for item in sums), str(sums))
    # Čísla: rýchlosť konečná 0–100000, id prenosu celé číslo.
    numbers = [tool("start_transfer", mode="copy", sources=[str(mcp_src)], destination=str(target), dry_run=True,
                    bandwidth_mb=value) for value in (float("nan"), float("inf"), 1e300, -1, 100001, True)]
    numbers += [tool("transfer_status", id=[1]), tool("transfer_status", id="1"), tool("cancel_transfer", id=1.5)]
    check("mcp: neplatné čísla (NaN, nekonečno, obrovské, id) sa odmietnu",
          all(not ok for ok, _ in numbers) and "bandwidth_mb" in numbers[0][1], str(numbers))
    # Riadiace a neviditeľné znaky v názvoch ako \uXXXX (U+202E by otočil text pred používateľom).
    if not rscc.ON_WINDOWS:
        tricky = work / "mcp znaky"
        tricky.mkdir()
        (tricky / "faktúra\u202efdp.exe").write_text("x", encoding="utf-8")
        (tricky / "a\u200bb\x85c\x1bd").write_text("x", encoding="utf-8")
        raw = ask("tools/call", {"name": "list_folder", "arguments": {"path": str(tricky)}})["result"]["content"][0]["text"]
        try:
            names_back = sorted(e["name"] for e in json.loads(raw)["entries"])
        except (ValueError, KeyError, TypeError):
            names_back = []
        check("mcp: riadiace a formátovacie znaky v názvoch ako \\uXXXX",
              not any(c in raw for c in "\u202e\u200b\x85\x1b") and "\\u202e" in raw and "\\u200b" in raw
              and "\\u0085" in raw and names_back == sorted(["faktúra\u202efdp.exe", "a\u200bb\x85c\x1bd"]), raw)
    ok, _ = tool("nie_je")
    check("mcp: neznámy nástroj je chyba nástroja", not ok)
    check("mcp: neznáma metóda", ask("resources/list").get("error", {}).get("code") == -32601)
finally:
    mcp.stdin.close()
    try:
        mcp.wait(timeout=20)
    except subprocess.TimeoutExpired:
        mcp.kill()
check("mcp: po odpojení klienta skončí", mcp.returncode == 0, mcp.stderr.read() if mcp.stderr else "")

# Hľadanie má rozpočet: po limite vráti, čo našlo, s poznámkou (priamo cez modul, limit znížený).
import rscc_mcp  # noqa: E402
rscc_mcp.core = rscc
saved_budget = rscc_mcp.FIND_BUDGET_ENTRIES
rscc_mcp.FIND_BUDGET_ENTRIES = 3
try:
    cut = rscc_mcp.Server(False).tool_find_files({"folder": str(work), "mask": "*"})
finally:
    rscc_mcp.FIND_BUDGET_ENTRIES = saved_budget
check("mcp: find_files sa po rozpočte zastaví s poznámkou", cut.get("truncated") and "note" in cut, str(cut)[:500])
# Súčty majú rozpočet dát; cesta na serveri s pomlčkou a systémový disk Macu cez /Volumes sa odmietnu.
saved_bytes = rscc_mcp.CHECKSUM_BUDGET_BYTES
rscc_mcp.CHECKSUM_BUDGET_BYTES = 3
(work / "rozpočet.txt").write_text("viac ako tri bajty", encoding="utf-8")
try:
    sums_cut = rscc_mcp.Server(False).tool_checksums({"paths": [str(work / "rozpočet.txt")]})
finally:
    rscc_mcp.CHECKSUM_BUDGET_BYTES = saved_bytes
check("mcp: checksums má rozpočet dát", "skipped" in str(sums_cut) and "sha256" not in str(sums_cut[0]), str(sums_cut))
odd_remote = ["srv.example:--log-file=/srv/http/x.php", "srv.example:dir/-e",
              "srv.example:/Volumes/Macintosh HD/opt/homebrew/bin", "srv.example:/Volumes/Macintosh HD/usr/local/bin",
              "srv.example:/Volumes/Data/Users/other/x"]
check("mcp: server – pomlčka na začiatku časti a systémový disk Macu cez /Volumes sa odmietnu",
      all(rscc_mcp.protected(r) for r in odd_remote) and rscc_mcp.protected("srv.example:/Volumes/USB/zaloha") is None,
      str([(r, rscc_mcp.protected(r)) for r in odd_remote]))
# Chránené vzory nezahodia bežné súbory (library.py, Startup plan.docx, Bean) a zachytia podobné písmená.
_pat = rscc_mcp.protected_excludes()
import fnmatch  # noqa: E402
def _hit(name):
    return any(fnmatch.fnmatchcase(name, p) for p in _pat)
_usr = work / "usr"
_usr.mkdir(exist_ok=True)
_vol = rscc_mcp.Server(False)
try:
    _vol.tool_start_transfer({"mode": "copy", "sources": [str(_usr)], "destination": "srv.example:/Volumes/Macintosh HD",
                              "dry_run": True})
    _vol_refused = False
except rscc_mcp.ToolError:
    _vol_refused = True
check("mcp: zdroj „usr“ do koreňa disku pod /Volumes na serveri sa odmietne", _vol_refused)
# Odkazy sa na server neprenesú; koreň disku pod /Volumes na serveri nie je zdroj; neplatné UTF-8 nezhodí server.
_linked = work / "s odkazom"
_linked.mkdir(exist_ok=True)
try:
    os.symlink(".ssh", _linked / "k")
    _has_link = True
except (OSError, NotImplementedError):
    _has_link = False
def _refused(args):
    try:
        rscc_mcp.Server(False).tool_start_transfer(args)
        return False
    except rscc_mcp.ToolError:
        return True
check("mcp: koreň disku pod /Volumes na serveri nie je zdroj",
      _refused({"mode": "copy", "sources": ["srv.example:/Volumes/Macintosh HD/"], "destination": str(work / "korist"),
                "dry_run": True}))
if _has_link:
    # Reťaz z prieskumu: 1) priečinok s odkazom k → .ssh sa skopíruje (odkaz nie), 2) keby odkaz v cieli bol, prenos
    # priečinka k/ do toho istého cieľa sa odmietne – súbory by sa zapísali cez odkaz.
    _chain = work / "reťaz-cieľ"
    _chain.mkdir(exist_ok=True)
    _srv = rscc_mcp.Server(False)
    _first = _srv.tool_start_transfer({"mode": "copy", "sources": [str(_linked)], "destination": str(_chain),
                                       "contents": True})
    _deadline = time.time() + 60
    while _srv.transfers[_first["id"]].state == "running" and time.time() < _deadline:
        time.sleep(0.1)
    _second_src = work / "reťaz-zdroj"
    (_second_src / "k").mkdir(parents=True, exist_ok=True)
    (_second_src / "k" / "authorized_keys").write_text("kľúč", encoding="utf-8")
    os.symlink(str(work / "tajné-ssh"), _chain / "k2")
    (work / "tajné-ssh").mkdir(exist_ok=True)
    (_second_src / "k2").mkdir(exist_ok=True)
    check("mcp: odkaz sa neprenesie a cez odkaz v cieli sa nezapisuje",
          _srv.transfers[_first["id"]].state == "succeeded" and not os.path.lexists(_chain / "k")
          and _refused({"mode": "copy", "sources": [str(_second_src)], "destination": str(_chain), "contents": True}),
          f"{_srv.transfers[_first['id']].state} {sorted(os.listdir(_chain))}")
_escaped = rscc_mcp._safe_text("x\udcff\ufe0fy")
check("mcp: osamelý náhradný znak a selektor variantu sa zapíšu ako \\u (server nespadne)",
      "\\udcff" in _escaped and "\\ufe0f" in _escaped and json.dumps({"t": _escaped}, ensure_ascii=False).encode("utf-8"))
check("mcp: chránené vzory – bežné mená ostanú, podobné písmená sa zachytia",
      not any(_hit(n) for n in ("library.py", "Startup plan.docx", "ApplicationForm.pdf", "powershell.md", "Bean"))
      and all(_hit(n) for n in ("Library", "Startup.", "Startup . .", "Applicat\u0131ons", "Application\u017f",
                                "W\u0131ndowsPowerShell")),
      str([n for n in ("library.py", "Startup plan.docx", "Bean") if _hit(n)]))

# rscc rm: bez terminálu sa nepýta (bez --yes nič), natrvalo, prepísať a zmazať, server a koreň odmietne.
_rm = work / "rm"
_rm.mkdir()
for _name in ("a.txt", "b.txt"):
    (_rm / _name).write_text("tajné\n", encoding="utf-8")
(_rm / "priečinok").mkdir()
(_rm / "priečinok" / "c.txt").write_text("x", encoding="utf-8")
r = run("rm", str(_rm / "a.txt"))
check("rm: bez terminálu a bez --yes nič nezmaže (kód 3)", r.returncode == 3 and (_rm / "a.txt").exists(), r.stdout + r.stderr)
r = run("rm", "--permanent", "-y", str(_rm / "a.txt"))
check("rm --permanent: zmazané", r.returncode == 0 and not (_rm / "a.txt").exists(), r.stdout + r.stderr)
r = run("rm", "--overwrite", "-y", str(_rm / "b.txt"), str(_rm / "priečinok"))
check("rm --overwrite: súbor aj priečinok zmazané, nič s ich menom neostalo",
      r.returncode == 0 and list(_rm.iterdir()) == [], r.stdout + r.stderr + str(list(_rm.iterdir())))
r = run("rm", "--overwrite", "--permanent", "-y", str(_rm))
check("rm: --overwrite s --permanent je zlé použitie", r.returncode == 3 and _rm.exists(), r.stdout + r.stderr)
if sys.platform == "win32":
    r = run("rm", "--overwrite", "-y", "C:\\")
    check("rm: holý disk (C:\\) sa nemaže", r.returncode == 3, r.stdout + r.stderr)
r = run("rm", "-y", "server:/etc/passwd")
check("rm: server odmietne", r.returncode == 3, r.stdout + r.stderr)
r = run("rm", "--permanent", "-y", "/")
check("rm: koreň disku odmietne", r.returncode == 3, r.stdout + r.stderr)
# wipe-device: bez terminálu odmietne bez --yes (kód 3), zlý názov = kód 3, pomoc, žiadne zariadenie sa nemení.
r = run("wipe-device", "sdb")
check("wipe-device: bez terminálu a bez --yes odmietne (kód 3)", r.returncode == 3 and "--yes" in r.stderr, r.stdout + r.stderr)
r = run("wipe-device", "sdb", "--name", 'a"b', "--yes")
check("wipe-device: zlý názov oddielu = kód 3", r.returncode == 3, r.stdout + r.stderr)
r = run("wipe-device", "sdb", "--fs", "ntfs", "--yes")
check("wipe-device: neznámy súborový systém = kód 3", r.returncode == 3, r.stdout + r.stderr)
r = run("wipe-device", "--help")
check("wipe-device --help", r.returncode == 0 and "--fs" in r.stdout and "PhotoRec" in r.stdout, r.stdout + r.stderr)
r = run("wipe-device", "neexistujuce-zariadenie-xyz", "--yes", "--serial", "X1")
check("wipe-device: neznáme zariadenie sa nemaže (kód 1)", r.returncode == 1, r.stdout + r.stderr)
r = run("wipe-device", "sdb", "--yes")
check("wipe-device --yes bez --serial / --expect-size + --expect-model = kód 3", r.returncode == 3 and "--serial" in r.stderr and "--expect-model" in r.stderr, r.stdout + r.stderr)
r = run("wipe-device", "sdb", "--yes", "--expect-size", "16000000000")
check("wipe-device --yes len s veľkosťou (bez modelu) = kód 3", r.returncode == 3, r.stdout + r.stderr)
r = run("wipe-device", "sdb", "--yes", "--expect-model", "Cruzer")
check("wipe-device --yes len s modelom (bez veľkosti) = kód 3", r.returncode == 3, r.stdout + r.stderr)
r = run("wipe-device", "sdb", "--yes", "--serial", "X1", "--expect-size", "abc")
check("wipe-device: --expect-size musí byť číslo (kód 3)", r.returncode == 3, r.stdout + r.stderr)
r = run("wipe-device", "--help")
check("wipe-device --help: --serial, --expect-size, --expect-model", all(x in r.stdout for x in ("--serial", "--expect-size", "--expect-model")), r.stdout)
for code in ("en", "fr", "es", "cs", "pl"):
    r = subprocess.run([sys.executable, str(HERE / "rscc.py"), "wipe-device", "--help"], capture_output=True, text=True, stdin=subprocess.DEVNULL,
                       env=dict(env, RSYNCCOMMANDER_LANG=code), timeout=60)
    check(f"wipe-device --help ({code}): nové voľby", all(x in r.stdout for x in ("--serial", "--expect-size", "--expect-model")), r.stdout)

# wipe-device v tom istom procese: predstierané zariadenie, nič sa nezapisuje
import contextlib  # noqa: E402
import io  # noqa: E402
import threading  # noqa: E402

import rsc_wipe  # noqa: E402

_fake_device = {"id": "sdz", "path": "/dev/sdz", "vendor": "SanDisk", "model": "Cruzer", "serial": "SER 42", "size": 16 * 10**9,
                "bus": "USB", "partitions": [{"name": "sdz1", "path": "/dev/sdz1", "label": "KLUC", "fstype": "vfat", "mountpoint": "",
                                             "mountpoints": [], "size": 16 * 10**9}], "warnings": [], "big": False, "platform": "linux"}


def wipe_in_process(args, device=_fake_device, tty=False, answer="", wipe_raises=None):
    wiped = []
    saved = (rsc_wipe.list_devices, rsc_wipe.wipe, rscc.sys.platform, rscc.LANG_CODE, rscc.is_terminal, rscc.rsc_shred_captcha)
    saved_input = __builtins__["input"] if isinstance(__builtins__, dict) else __builtins__.input
    rsc_wipe.list_devices = lambda refused=None: [dict(device)]

    def fake_wipe(dev, fs, label, progress_cb=None, cancel_event=None):
        if callable(wipe_raises):
            wipe_raises(cancel_event)
        if wipe_raises and not callable(wipe_raises):
            raise wipe_raises
        wiped.append((dev["id"], fs, label))
        return "Hotovo"
    rsc_wipe.wipe = fake_wipe
    rscc.sys.platform = "linux"
    rscc.LANG_CODE = "sk"
    rscc.is_terminal = lambda _stream: tty
    rscc.rsc_shred_captcha = lambda: ("2 + 3", 5)
    import builtins
    builtins.input = lambda _prompt="": answer
    out, err = io.StringIO(), io.StringIO()
    try:
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = rscc.cmd_wipe_device(args)
    finally:
        rsc_wipe.list_devices, rsc_wipe.wipe, rscc.sys.platform, rscc.LANG_CODE, rscc.is_terminal, rscc.rsc_shred_captcha = saved
        builtins.input = saved_input
    return code, wiped, out.getvalue(), err.getvalue()


code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes"])
check("wipe-device --yes bez odtlačku: kód 3, nič sa nemaže", code == 3 and not wiped, err_text)
code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes", "--serial", "INY"])
check("wipe-device --yes so zlým sériovým číslom: kód 3, nič sa nemaže", code == 3 and not wiped and "--serial" in err_text, err_text)
code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes", "--serial", "ser  42"])
check("wipe-device --yes so správnym sériovým číslom (iné medzery a veľkosť písmen) zmaže", code == 0 and wiped == [("sdz", "exfat", "USB")]
      and "/dev/sdz" in out_text and "SER 42" in out_text and "oddiely: 1" in out_text, out_text + err_text)
code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes", "--expect-size", "16000000000", "--expect-model", "sandisk cruzer"])
check("wipe-device --yes s veľkosťou a modelom zmaže", code == 0 and len(wiped) == 1, out_text + err_text)
code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes", "--expect-size", "16000000001", "--expect-model", "Cruzer"])
check("wipe-device --yes s inou veľkosťou nezmaže", code == 3 and not wiped and "--expect-size" in err_text, err_text)
code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes", "--expect-size", "16000000000", "--expect-model", "Iny model"])
check("wipe-device --yes s iným modelom nezmaže", code == 3 and not wiped and "--expect-model" in err_text, err_text)
no_serial = dict(_fake_device, serial="")
code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes", "--serial", "SER 42"], no_serial)
check("wipe-device --serial pri zariadení bez sériového čísla nezmaže", code == 3 and not wiped, err_text)
code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes", "--expect-size", "16000000000", "--expect-model", "Cruzer"], no_serial)
check("wipe-device bez sériového čísla: výrazný riadok a veľkosť + model stačia", code == 0 and len(wiped) == 1 and "sériové číslo" in out_text and "! " in out_text, out_text + err_text)
code, wiped, out_text, err_text = wipe_in_process(["sdz"], tty=True, answer="5")
check("wipe-device interaktívne: pred otázkou celý riadok (cesta, sériové číslo, veľkosť, model, oddiely) a zmaže", code == 0 and len(wiped) == 1
      and all(x in out_text for x in ("/dev/sdz", "SER 42", "16000000000", "Cruzer", "oddiely: 1")), out_text + err_text)
code, wiped, out_text, err_text = wipe_in_process(["sdz"], tty=True, answer="4")
check("wipe-device interaktívne: zlý súčet nič nezmaže", code == 1 and not wiped, out_text + err_text)
code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes", "--serial", "SER 42"], wipe_raises=rsc_wipe.WipeCancelled("before"))
check("wipe-device: zrušenie pred zápisom hlási, že sa nič nezmazalo (kód 130)", code == 130 and "Nič sa nezmazalo" in err_text and "nepoužiteľný" not in err_text, err_text)
code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes", "--serial", "SER 42"], wipe_raises=rsc_wipe.WipeCancelled("after"))
check("wipe-device: zrušenie počas zápisu hlási nepoužiteľný kľúč", code == 130 and "nepoužiteľný" in err_text, err_text)
code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes", "--serial", "SER 42"], wipe_raises=rsc_wipe.WipeCancelled("unsure"))
check("wipe-device: nepotvrdené zrušenie hlási, že prepisovanie môže ešte bežať", code == 130 and "ešte môže bežať" in err_text, err_text)
def _error_after_cancel(event):
    event.set()   # ako po Ctrl-C: zrušenie je nastavené, ale vlákno skončí skutočnou chybou
    raise rsc_wipe.WipeError("Skutočná chyba zápisu")


code, wiped, out_text, err_text = wipe_in_process(["sdz", "--yes", "--serial", "SER 42"], wipe_raises=_error_after_cancel)
check("wipe-device: po Ctrl-C sa skutočná chyba nezakryje textom o zrušení", code == 1 and "Skutočná chyba zápisu" in err_text and "zrušilo" not in err_text, err_text)
r = run("rm", "--help")
check("rm --help", r.returncode == 0 and "--overwrite" in r.stdout, r.stdout)

# Server → server: falošné jadro (RSYNCCOMMANDER_ENGINE) zapíše argumenty do logu a vráti výsledok kontroly z RSC_FAKE_PAIR.
if sys.platform != "win32":
    _fake = work / "fake-engine.sh"
    _log = work / "fake-engine.log"
    _fake.write_text("""#!/bin/sh
printf '%s\\n' "$*" >> "$RSC_FAKE_LOG"
case "$*" in
  *--pair-check*) printf '{"result":"%s","detail":"podrobnosť %s","rsyncVersion":"3.2","appKey":false}\\n' "$RSC_FAKE_PAIR" "$RSC_FAKE_PAIR" ;;
  *--pair-setup*) printf '{"result":"%s","detail":"po nastavení","rsyncVersion":"3.2","appKey":true}\\n' "${RSC_FAKE_SETUP:-ok}" ;;
  *--pair-forget*) if [ "$RSC_FAKE_PAIR" = nothing ]; then printf '{"ok":false,"problems":[],"nothing":true}\\n'; else printf '{"ok":true,"problems":[]}\\n'; fi ;;
  *--headless*) printf '{"done":true,"ok":true,"state":"succeeded","text":"hotovo"}\\n' ;;
esac
""", encoding="utf-8")
    _fake.chmod(0o755)

    def run_fake(pair: str, *args: str, setup: str = "ok", tty_input: str | None = None) -> tuple[subprocess.CompletedProcess, list[str]]:
        _log.write_text("", encoding="utf-8")
        fake_env = dict(env, RSYNCCOMMANDER_ENGINE=str(_fake), RSC_FAKE_LOG=str(_log), RSC_FAKE_PAIR=pair, RSC_FAKE_SETUP=setup)
        result = subprocess.run([sys.executable, str(HERE / "rscc.py"), *args], capture_output=True, text=True, env=fake_env,
                                input=tty_input if tty_input is not None else None,
                                stdin=None if tty_input is not None else subprocess.DEVNULL, timeout=60)
        return result, _log.read_text(encoding="utf-8").splitlines()

    def transfers_in(lines):
        return [l for l in lines if "--headless" in l]

    r, lines = run_fake("ok", "copy", "srvA:/x", "srvB:/y")
    check("server→server: ok → prenos bez --via-mac", r.returncode == 0 and len(transfers_in(lines)) == 1
          and "--via-mac" not in transfers_in(lines)[0] and any("--pair-check srvA:/x srvB:/y" in l for l in lines), r.stdout + r.stderr + str(lines))
    r, lines = run_fake("auth", "copy", "srvA:/x", "srvB:/y")
    check("server→server: auth bez terminálu = kód 4, nápoveda, prenos sa nespustí",
          r.returncode == 4 and "rscc pair setup" in r.stderr and "--via-host" in r.stdout and not transfers_in(lines)
          and not any("--pair-setup" in l for l in lines), r.stdout + r.stderr)
    r, lines = run_fake("unreachable", "move", "srvA:/x", "srvB:/y")
    check("server→server: unreachable bez terminálu = kód 4, --via-host v nápovede",
          r.returncode == 4 and "--via-host" in r.stdout and "podrobnosť unreachable" in r.stdout and not transfers_in(lines),
          r.stdout + r.stderr)
    r, lines = run_fake("hostKey", "copy", "srvA:/x", "srvB:/y", "--via-host")
    check("server→server: --via-host pridá --via-mac a kontrolu preskočí",
          r.returncode == 0 and len(transfers_in(lines)) == 1 and "--via-mac" in transfers_in(lines)[0]
          and not any("--pair-check" in l for l in lines), r.stdout + r.stderr + str(lines))
    r, lines = run_fake("sameHost", "copy", "srvA:/x", "srvB:/y")
    check("server→server: sameHost = zlé použitie, bez prenosu", r.returncode == 3 and not transfers_in(lines), r.stdout + r.stderr)
    r, lines = run_fake("sameHost", "copy", "srvA:/x", "srvA:/y")
    check("server→server: ten istý server na oboch stranách ide cez kontrolu (sameHost)",
          r.returncode == 3 and any("--pair-check" in l for l in lines) and not transfers_in(lines), r.stdout + r.stderr)
    r, lines = run_fake("ok", "copy", "srvA:/x", "srvB:/y", "srvC:/z")
    check("server→server: zdroje na rôznych serveroch odmietne", r.returncode == 3 and not lines, r.stdout + r.stderr)
    r, lines = run_fake("ok", "copy", str(src), str(dst), "--via-host")
    check("--via-host mimo prenosu server → server je zlé použitie", r.returncode == 3 and not lines, r.stdout + r.stderr)
    r, lines = run_fake("ok", "copy", "srvA:/x", str(dst))
    check("server → tento počítač: bez kontroly dvojice", r.returncode == 0 and not any("--pair-" in l for l in lines)
          and "--via-mac" not in "".join(lines), r.stdout + r.stderr + str(lines))
    r, lines = run_fake("ok", "pair", "forget", "srvA", "srvB", "--yes")
    check("pair forget: argumenty jadra", r.returncode == 0 and any("--pair-forget srvA: srvB:" in l for l in lines), r.stdout + r.stderr + str(lines))
    r, lines = run_fake("nothing", "pair", "forget", "srvA", "srvB", "--yes")
    check("pair forget: nič sa nenašlo → nie je úspech", r.returncode != 0 and "Nič sa nenašlo" in r.stderr + r.stdout
          and "Prístup sa zrušil" not in r.stdout, r.stdout + r.stderr)
    r, lines = run_fake("ok", "pair", "forget", "srvA", "srvB")
    check("pair forget bez --yes a bez terminálu: nič nezruší", r.returncode == 3 and not lines, r.stdout + r.stderr)
    r, lines = run_fake("auth", "pair", "setup", "srvA:/x", "srvB:/y")
    check("pair setup bez --yes a bez terminálu: nič nenastaví, vypíše čo by sa stalo",
          r.returncode == 3 and "authorized_keys" in r.stdout and not lines, r.stdout + r.stderr)
    r, lines = run_fake("auth", "pair", "setup", "srvA:/x", "srvB:/y", "--yes")
    check("pair setup --yes: --pair-setup s oboma cestami", r.returncode == 0 and any("--pair-setup srvA:/x srvB:/y" in l for l in lines),
          r.stdout + r.stderr + str(lines))
    r, lines = run_fake("auth", "pair", "check", "srvA", "-evil")
    check("pair: cesta s pomlčkou sa nepošle jadru", r.returncode == 3 and not lines, r.stdout + r.stderr)
    r, lines = run_fake("unreachable", "pair", "check", "srvA", "srvB")
    check("pair check: neúspech = kód 4 a podrobnosť", r.returncode == 4 and "podrobnosť unreachable" in r.stdout, r.stdout + r.stderr)
    # S terminálom (cez rscc.pair_preflight priamo): auth → áno → nastavenie → ok → prenos priamo.
    import builtins
    _answers = iter(["a"])
    _real_input, _real_tty = builtins.input, rscc.is_terminal
    _saved_env = {k: os.environ.get(k) for k in ("RSYNCCOMMANDER_ENGINE", "RSC_FAKE_LOG", "RSC_FAKE_PAIR", "RSC_FAKE_SETUP")}
    os.environ.update(RSYNCCOMMANDER_ENGINE=str(_fake), RSC_FAKE_LOG=str(_log), RSC_FAKE_PAIR="auth", RSC_FAKE_SETUP="ok")
    _log.write_text("", encoding="utf-8")
    builtins.input, rscc.is_terminal = (lambda prompt="": next(_answers)), (lambda stream: True)
    try:
        _extra, _code = rscc.pair_preflight(["srvA:/x"], "srvB:/y", False, False)
        _seen = _log.read_text(encoding="utf-8")
        check("server→server (terminál): auth, áno → nastavenie a priamy prenos",
              _extra == [] and _code == 0 and "--pair-setup" in _seen, f"{_extra} {_code} {_seen}")
        os.environ["RSC_FAKE_SETUP"] = "auth"
        _answers = iter(["a", "n"])
        _extra, _code = rscc.pair_preflight(["srvA:/x"], "srvB:/y", False, False)
        check("server→server (terminál): nastavenie nevyšlo, nie cez počítač = zrušené", _extra is None and _code == 1, f"{_extra} {_code}")
        _answers = iter(["n", "a"])
        _extra, _code = rscc.pair_preflight(["srvA:/x"], "srvB:/y", False, False)
        check("server→server (terminál): auth, nie → ponuka cez počítač, áno = --via-mac", _extra == ["--via-mac"] and _code == 0, f"{_extra} {_code}")
        os.environ["RSC_FAKE_PAIR"] = "hostKey"
        _log.write_text("", encoding="utf-8")
        _answers = iter(["a"])
        _extra, _code = rscc.pair_preflight(["srvA:/x"], "srvB:/y", False, False)
        check("server→server (terminál): hostKey nikdy nenavrhne nastavenie, len cez počítač",
              _extra == ["--via-mac"] and "--pair-setup" not in _log.read_text(encoding="utf-8"), f"{_extra}")
    finally:
        builtins.input, rscc.is_terminal = _real_input, _real_tty
        for _k, _v in _saved_env.items():
            if _v is None:
                os.environ.pop(_k, None)
            else:
                os.environ[_k] = _v
    # MCP: server → server ostáva odmietnuté.
    check("mcp: server → server ostáva odmietnuté", _refused({"mode": "copy", "sources": ["srvA:/x"], "destination": "srvB:/y"}))

# Windows: koreňové certifikáty zo systému cez truststore (ssl v Pythone ich inak nenájde na čerstvom Windowse)
import types  # noqa: E402
_calls = []
_fake = types.ModuleType("truststore")
_fake.inject_into_ssl = lambda: _calls.append(1)
_real_platform, _real_mod = sys.platform, sys.modules.get("truststore")
try:
    sys.modules["truststore"] = _fake
    sys.platform = "linux"
    check("truststore: mimo Windowsu sa nevolá", rscc.use_windows_trust_store() is False and not _calls)
    sys.platform = "win32"
    check("truststore: na Windowse sa volá", rscc.use_windows_trust_store() is True and _calls == [1])
    sys.modules["truststore"] = None  # import zlyhá → ostáva staré správanie
    check("truststore: bez balíka bez chyby", rscc.use_windows_trust_store() is False)
finally:
    sys.platform = _real_platform
    if _real_mod is None:
        sys.modules.pop("truststore", None)
    else:
        sys.modules["truststore"] = _real_mod

print("Všetko prešlo." if not failed else f"Zlyhalo: {failed}")
sys.exit(1 if failed else 0)
