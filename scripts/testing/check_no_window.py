#!/usr/bin/env python3
"""Static guard: no subprocess call in the GUI-side modules may flash a console window on Windows.

A call passes when it has a creationflags= argument or a **kwargs (e.g. **NO_WINDOW), or when
a comment `# console-ok: <reason>` stands on one of the lines of the call."""
import ast
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "linux"
FILES = ["rsync_commander.py", "rsc_wipe.py", "rsc_shred.py", "rsc_devices.py"]
CALLS = {"run", "Popen", "check_output", "check_call", "call", "getoutput", "getstatusoutput"}
ALLOW = re.compile(r"#\s*console-ok:\s*\S")


def main() -> int:
    bad = 0
    total = 0
    for name in FILES:
        path = ROOT / name
        if not path.exists():
            continue
        source = path.read_text(encoding="utf-8")
        lines = source.splitlines()
        for node in ast.walk(ast.parse(source)):
            if not isinstance(node, ast.Call):
                continue
            func = node.func
            if not (isinstance(func, ast.Attribute) and isinstance(func.value, ast.Name)):
                continue
            owner, attr = func.value.id, func.attr
            if not ((owner == "subprocess" and attr in CALLS) or (owner == "os" and attr == "system")):
                continue
            total += 1
            if any(k.arg is None or k.arg == "creationflags" for k in node.keywords):
                continue
            if any(ALLOW.search(lines[i]) for i in range(node.lineno - 1, node.end_lineno)):
                continue
            bad += 1
            print(f"{name}:{node.lineno}: {owner}.{attr} without creationflags / **NO_WINDOW / '# console-ok: <reason>'")
    print(f"{total} subprocess calls checked, {bad} without protection")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
