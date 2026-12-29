#!/usr/bin/env python3
"""Static guard: the Qt window thread must not wait for a disk, server, keyring or helper program.

It follows calls from everything that runs on the window thread (methods of Qt classes, connected slots, timers,
module main) and lists blocking calls found there. Work handed to a thread or to a helper with a time limit
(Thread(target=…), run_async, rsc_backup.ask, DISKS.ask, DISK_ANSWERS.ask, glossary_io, run_in_thread) is not followed.

A finding passes when `# ui-ok: <reason>` stands on a line of the call, or when it is in the baseline file
(check_ui_thread.baseline next to this script; tab separated: file (relative to the repo), function, kind, call, count,
state – no line numbers). "state" says what is known about the entry ("not reviewed" = nothing); --update-baseline
keeps it for entries that stay.
  check_ui_thread.py [--root linux] [--baseline FILE]      fail on new findings
  check_ui_thread.py --update-baseline                     accept the current state
  check_ui_thread.py --list                                all findings with the call chain
  check_ui_thread.py --swift Sources/RsyncCommander        the macOS sources (baseline check_ui_thread_swift.baseline)

Limits: a name-based call graph, no types. It misses calls through variables, getattr and dictionaries,
and calls on objects whose class it cannot tell when the method name is not unique."""
import argparse
import ast
import re
import sys
from collections import Counter, deque
from pathlib import Path

HERE = Path(__file__).resolve()
ALLOW = re.compile(r"(#|//)\s*ui-ok:\s*\S")

OS_FS = {"stat", "lstat", "listdir", "scandir", "walk", "fwalk", "makedirs", "mkdir", "remove", "unlink", "rename", "renames",
         "replace", "rmdir", "removedirs", "statvfs", "access", "readlink", "chmod", "utime", "open", "link", "symlink",
         "truncate", "chdir", "startfile", "system", "popen", "getxattr", "listxattr", "fsync", "waitpid", "read", "write", "pathconf"}
OSPATH_FS = {"exists", "lexists", "isdir", "isfile", "islink", "isjunction", "ismount", "getsize", "getmtime", "getctime",
             "getatime", "realpath", "samefile"}
SHUTIL = {"rmtree", "copy", "copy2", "copyfile", "copytree", "move", "disk_usage", "which", "make_archive", "unpack_archive",
          "copystat", "chown", "copyfileobj", "copymode"}
# methods that only pathlib-like objects have (str has no such method, so the receiver does not matter)
PATH_METHODS = {"is_dir", "is_file", "is_symlink", "is_mount", "read_text", "read_bytes", "write_text", "write_bytes", "iterdir",
                "rglob", "lstat", "stat", "resolve", "samefile", "hardlink_to", "symlink_to", "exists", "mkdir", "rmdir", "unlink",
                "touch", "glob", "rename", "chmod"}
SUBPROCESS = {"run", "check_output", "check_call", "call", "getoutput", "getstatusoutput", "Popen"}
NET = {"socket": {"create_connection", "getaddrinfo", "gethostbyname", "gethostbyaddr", "getfqdn"}, "request": {"urlopen", "urlretrieve"}}
QT_PATH = {"QFileInfo", "QDir", "QStorageInfo", "QFile", "QImageReader", "QFileSystemWatcher", "QFileIconProvider"}
QT_STATIC = {("QStorageInfo", "mountedVolumes"), ("QDesktopServices", "openUrl"), ("QFileDialog", "getOpenFileName"),
             ("QFileDialog", "getOpenFileNames"), ("QFileDialog", "getExistingDirectory"), ("QFileDialog", "getSaveFileName"),
             ("QFile", "exists"), ("QFile", "remove"), ("QDir", "exists")}
# helper -> index of the argument(s) that run off the window thread (None = all)
OFF_THREAD = {"Thread": None, "run_async": (0,), "off_window": (1,), "keyring_call": (1,), "_with_target": (1,), "_check_disk": (0,), "_in_thread": (0,), "_with_keyring": (0,), "ask": None, "glossary_io": (0,), "run_in_thread": (1,), "submit": None,
              "in_background": (1,), "start_media_task": (2,), "run_media_job": (1,), "run_quick": (0,)}
COMMON = set("""get set add run close start stop save load read write join wait update open copy items remove name path show hide
 count index clear append pop insert keys values find replace split strip format sort reverse extend emit connect text value data
 size width height parent font icon title done cancel check refresh reset apply ask send recv flush exists resolve stat lower upper
 mkdir rename move delete touch unlink stat lstat is_file is_dir expand walk terminate kill put fail changed click toggle select enable disable setup build label key type kind result state status next first last match search sub""".split())


class Func:
    def __init__(self, module, qual, node, cls, parent):
        self.module, self.qual, self.node, self.cls, self.parent = module, qual, node, cls, parent
        self.children = {}

    @property
    def id(self):
        return f"{self.module}:{self.qual}"


class Project:
    def __init__(self, root):
        self.funcs, self.module_funcs, self.classes, self.methods, self.lines, self.trees = {}, {}, {}, {}, {}, {}
        self.imports = {}
        for path in sorted(root.glob("*.py")):
            name = path.stem
            if not (name == "rsync_commander" or name.startswith("rsc_")) or "selftest" in name:
                continue
            src = path.read_text(encoding="utf-8")
            self.lines[name], self.trees[name] = src.splitlines(), ast.parse(src)
        for module, tree in self.trees.items():
            self.imports[module] = {}
            for n in ast.walk(tree):
                if isinstance(n, ast.ImportFrom) and n.module in self.trees:
                    for a in n.names:
                        self.imports[module][a.asname or a.name] = (n.module, a.name)
            self._collect(module, tree.body, "", None, None)
        self.attr_types = {}   # (class, attr) -> class
        for f in self.funcs.values():
            if f.cls:
                for n in ast.walk(f.node):
                    if isinstance(n, ast.Assign) and isinstance(n.value, ast.Call) and isinstance(n.value.func, ast.Name) and n.value.func.id in self.classes:
                        for t in n.targets:
                            if isinstance(t, ast.Attribute) and isinstance(t.value, ast.Name) and t.value.id == "self":
                                self.attr_types[(f.cls, t.attr)] = n.value.func.id
        self.instances = {}    # module level NAME = Class()
        for tree in self.trees.values():
            for n in tree.body:
                if isinstance(n, ast.Assign) and isinstance(n.value, ast.Call) and isinstance(n.value.func, ast.Name) and n.value.func.id in self.classes:
                    for t in n.targets:
                        if isinstance(t, ast.Name):
                            self.instances[t.id] = n.value.func.id

    def _collect(self, module, body, prefix, cls, parent):
        stack = list(body)
        while stack:
            n = stack.pop(0)
            if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)):
                f = Func(module, prefix + n.name, n, cls, parent)
                self.funcs[f.id] = f
                if parent:
                    parent.children[n.name] = f
                elif cls:
                    self.classes[cls]["methods"][n.name] = f
                    self.methods.setdefault(n.name, []).append(f)
                else:
                    self.module_funcs[(module, n.name)] = f
                self._collect(module, n.body, f.qual + ".", cls, f)
            elif isinstance(n, ast.ClassDef):
                bases = [b.id if isinstance(b, ast.Name) else getattr(b, "attr", "") for b in n.bases]
                self.classes[n.name] = {"bases": bases, "methods": {}, "module": module}
                self._collect(module, n.body, n.name + ".", n.name, None)
            else:
                stack = [c for c in ast.iter_child_nodes(n) if isinstance(c, (ast.stmt, ast.excepthandler))] + stack

    def is_qt(self, cls, seen=()):
        info = self.classes.get(cls)
        if info is None:
            return bool(re.match(r"Q[A-Z]", cls))
        return any(b not in seen and self.is_qt(b, (*seen, cls)) for b in info["bases"])

    def method(self, cls, name, seen=()):
        info = self.classes.get(cls)
        if info is None:
            return None
        if name in info["methods"]:
            return info["methods"][name]
        for b in info["bases"]:
            if b not in seen:
                found = self.method(b, name, (*seen, cls))
                if found:
                    return found
        return None

    def resolve(self, f, expr):
        """Function a name/attribute expression refers to, or None."""
        if isinstance(expr, ast.Name):
            scope = f
            while scope:
                if expr.id in scope.children:
                    return scope.children[expr.id]
                scope = scope.parent
            module, name = self.imports[f.module].get(expr.id, (f.module, expr.id))
            if (module, name) in self.module_funcs:
                return self.module_funcs[(module, name)]
            if name in self.classes:
                return self.method(name, "__init__")
            return None
        if not isinstance(expr, ast.Attribute):
            return None
        owner, name = expr.value, expr.attr
        if isinstance(owner, ast.Name):
            if owner.id in ("self", "cls") and f.cls:
                return self.method(f.cls, name)
            if owner.id in self.trees:
                return self.module_funcs.get((owner.id, name)) or (self.method(name, "__init__") if name in self.classes else None)
            if owner.id in self.classes:
                return self.method(owner.id, name)
            if owner.id in self.instances:
                return self.method(self.instances[owner.id], name)
            if owner.id in ("os", "shutil", "subprocess", "re", "json", "time", "sys", "ctypes", "threading", "socket", "stat"):
                return None
        if isinstance(owner, ast.Call) and isinstance(owner.func, ast.Name) and owner.func.id == "super" and f.cls:
            for b in self.classes[f.cls]["bases"]:
                found = self.method(b, name)
                if found:
                    return found
            return None
        if isinstance(owner, ast.Attribute) and isinstance(owner.value, ast.Name) and owner.value.id == "self":
            cls = self.attr_types.get((f.cls, owner.attr))
            if cls:
                return self.method(cls, name)
        if name not in COMMON and len(self.methods.get(name, ())) == 1:
            return self.methods[name][0]
        return None


def dotted(expr):
    parts = []
    while isinstance(expr, ast.Attribute):
        parts.append(expr.attr)
        expr = expr.value
    parts.append(expr.id if isinstance(expr, ast.Name) else "?")
    return ".".join(reversed(parts))


def classify(call):
    """(kind, label) of a blocking call, or None."""
    func = call.func
    if isinstance(func, ast.Name):
        if func.id == "open":
            return "file", "open"
        if func.id in QT_PATH and call.args and not (func.id == "QFileSystemWatcher" and len(call.args) < 2):
            return "qt-path", func.id
        if func.id in ("urlopen",):
            return "net", func.id
        return None
    if not isinstance(func, ast.Attribute):
        return None
    name, full = func.attr, dotted(func)
    owner = full.rsplit(".", 1)[0]
    last = owner.rsplit(".", 1)[-1]
    if owner == "os" and name in OS_FS:
        if name in ("read", "write", "fsync"):
            return None
        return "file", full
    if owner in ("os.path", "posixpath", "ntpath") and name in OSPATH_FS:
        return "file", full
    if owner == "shutil" and name in SHUTIL:
        return ("which", full) if name == "which" else ("file", full)
    if owner == "subprocess" and name in SUBPROCESS:
        return ("spawn", full) if name == "Popen" else ("subprocess", full)
    if last in NET and name in NET[last]:
        return "net", full
    if (last, name) in QT_STATIC:
        return "qt-path", full
    if "windll" in full:
        if re.search(r"Volume|Disk|File|Directory|Drive|Attributes|SH[A-Z]|WNet|NetShare|Cred", name) and name != "GetLogicalDrives":
            return "ctypes", name
        if name.startswith("WaitFor"):
            return "wait", name
        return None
    if name == "communicate":
        return "subprocess", ".communicate"
    if name == "wait" and last not in ("?",) and not call.args[1:]:
        return "wait", full
    if name == "join" and not isinstance(func.value, ast.Constant) and owner not in ("os.path", "posixpath", "ntpath", "shlex") \
            and (not call.args or all(isinstance(a, ast.Constant) and isinstance(a.value, (int, float)) for a in call.args)
                 or any(k.arg == "timeout" for k in call.keywords)):
        return "wait", full
    if name == "acquire":
        return "lock", full
    if name in PATH_METHODS:
        # str.replace/rename look-alikes: only call shapes a Path has
        if name == "exists" and owner.startswith(("QFile", "QDir")):
            return "qt-path", full
        if name in ("replace",):
            return None
        return "file", "." + name
    return None


def scan(project, f):
    """(blocking calls [(node, kind, label)], callees [Func]) of f's own body."""
    hits, edges, roots, threads = [], [], [], []
    local_refs = {}   # job = self._job_single ... Thread(target=job)
    for n in ast.walk(f.node):
        if isinstance(n, ast.Assign) and len(n.targets) == 1 and isinstance(n.targets[0], ast.Name) and isinstance(n.value, ast.Attribute):
            local_refs.setdefault(n.targets[0].id, []).append(n.value)
    stack = list(ast.iter_child_nodes(f.node))
    while stack:
        n = stack.pop()
        if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            continue
        if isinstance(n, ast.With):
            for item in n.items:
                e = item.context_expr
                if isinstance(e, (ast.Name, ast.Attribute)) and re.search(r"lock", dotted(e), re.I):
                    hits.append((n, "lock", "with " + dotted(e)))
        if isinstance(n, ast.Call):
            name = n.func.attr if isinstance(n.func, ast.Attribute) else getattr(n.func, "id", "")
            hit = classify(n)
            if hit:
                hits.append((n, *hit))
            target = project.resolve(f, n.func)
            if target:
                edges.append(target)
            stack.append(n.func)
            args = [(i, a) for i, a in enumerate(n.args)] + [(k.arg, k.value) for k in n.keywords]
            off = OFF_THREAD.get(name, ())
            for key, a in args:
                if (name in OFF_THREAD and (off is None or key in off)) or key == "target":
                    for sub in [*ast.walk(a), *local_refs.get(getattr(a, "id", None), ())]:
                        if isinstance(sub, (ast.Name, ast.Attribute)):
                            t = project.resolve(f, sub)
                            if t:
                                threads.append(t)
                    continue
                if isinstance(a, (ast.Name, ast.Attribute)):
                    t = project.resolve(f, a)
                    if t and t.node.name != "__init__":
                        edges.append(t)
                        if name in ("connect", "singleShot", "addAction"):
                            roots.append(t)
                stack.append(a)
            continue
        stack.extend(ast.iter_child_nodes(n))
    return hits, edges, roots, threads


def analyse(root):
    project = Project(root)
    data = {i: scan(project, f) for i, f in project.funcs.items()}
    threaded = {t.id for d in data.values() for t in d[3]}
    roots = []
    for name, info in project.classes.items():
        if project.is_qt(name):
            roots += [m for n, m in info["methods"].items() if m.id not in threaded and n != "run"]
    for d in data.values():
        roots += d[2]
    if ("rsync_commander", "main") in project.module_funcs:
        roots.append(project.module_funcs[("rsync_commander", "main")])
    parent = {}
    queue = deque()
    for r in roots:
        if r.id not in parent:
            parent[r.id] = None
            queue.append(r.id)
    while queue:
        cur = queue.popleft()
        for t in data[cur][1]:
            if t.id not in parent:
                parent[t.id] = cur
                queue.append(t.id)
    findings = []
    for fid in parent:
        f = project.funcs[fid]
        lines = project.lines[f.module]
        for node, kind, label in data[fid][0]:
            end = node.body[0].lineno - 1 if isinstance(node, ast.With) else node.end_lineno
            if any(ALLOW.search(lines[i]) for i in range(node.lineno - 1, max(end, node.lineno))):
                continue
            findings.append((f.module, node.lineno, f.qual, kind, label))
    return project, parent, sorted(findings)


SWIFT_CALLS = re.compile(
    r"FileManager\.default\.(fileExists|contentsOfDirectory|attributesOfItem|createDirectory|moveItem|removeItem|copyItem|trashItem|"
    r"enumerator|isReadableFile|isWritableFile|isExecutableFile|destinationOfSymbolicLink|createFile|displayName)\b"
    r"|\b(?:fm|manager)\.(fileExists|contentsOfDirectory|attributesOfItem|createDirectory|moveItem|removeItem|copyItem|trashItem|enumerator)\b"
    r"|\.(resourceValues)\(|\b(Data|String|NSImage)\(contentsOf|\b(icon)\(forFile|\.(resolvingSymlinksInPath)\b|\b(FileHandle)\(for(?:Reading|Writing|Updating)"
    r"|(?<![\w.])(stat|lstat|statfs|realpath|open)\(|\.(waitUntilExit|readDataToEndOfFile)\(|\b(DispatchQueue\.main\.sync)\b"
    r"|\b(?:done|group|finished|exited|semaphore)\.(wait)\(|\b(SecItem\w+)\(")
SWIFT_BACKGROUND = re.compile(r"DispatchQueue\.global|Thread\.detachNewThread|\bThread\s*\{|PathProbe\.ask|[qQ]ueue\.async|Task\.detached|\bnonisolated\b")
SWIFT_FUNC = re.compile(r"\b(?:func\s+(\w+)|(init)\s*\(|var\s+(\w+)\s*:[^={]*\{)")


def swift_scan(root):
    """Ratchet, not a proof: blocking calls outside blocks that visibly start on a background queue or thread."""
    findings = []
    for path in sorted(root.glob("*.swift")):
        if path.name == "main.swift" or path.name.endswith("Tests.swift"):
            continue
        stack, name = [], "-"   # stack of (is_background, function name)
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            code = re.sub(r'"(?:\\.|[^"\\])*"', '""', line).split("//")[0]
            found = SWIFT_FUNC.search(code)
            pending = next((g for g in found.groups() if g), None) if found else None
            background = bool(SWIFT_BACKGROUND.search(code))
            inside = any(b for b, _ in stack) or background
            if not inside and not ALLOW.search(line):
                for m in SWIFT_CALLS.finditer(code):
                    label = next(g for g in m.groups() if g)
                    findings.append((path.stem, number, stack[-1][1] if stack else "-", "swift", label))
            for ch in code:
                if ch == "{":
                    inherited = stack[-1][1] if stack else "-"
                    stack.append((background and "main.async" not in code, pending or inherited))
                    pending = None
                elif ch == "}" and stack:
                    stack.pop()
    return findings


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    default = next((p / "linux" for p in HERE.parents if (p / "linux" / "rsync_commander.py").exists()), None)
    ap.add_argument("--root", type=Path, default=default)
    ap.add_argument("--baseline", type=Path, default=HERE.with_suffix(".baseline"))
    ap.add_argument("--swift", type=Path, help="folder with the macOS sources (Sources/RsyncCommander): line-based ratchet")
    ap.add_argument("--update-baseline", action="store_true")
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args()
    if not args.swift and (not args.root or not (args.root / "rsync_commander.py").exists()):
        sys.exit("--root: folder with rsync_commander.py")
    if args.swift:
        findings, project, parent = swift_scan(args.swift), None, None
        args.baseline = args.baseline.with_name(args.baseline.stem + "_swift.baseline")
        if args.list:
            for module, line, qual, _kind, label in findings:
                print(f"{module}.swift:{line}\t{label}\t{qual}")
    else:
        project, parent, findings = analyse(args.root)
    if args.list and project:
        for module, line, qual, kind, label in findings:
            chain, cur = [], f"{module}:{qual}"
            while cur and len(chain) < 8:
                chain.append(cur.split(":", 1)[1])
                cur = parent[cur]
            print(f"{module}.py:{line}\t{kind}\t{label}\t{' < '.join(chain)}")
    folder, suffix = ("Sources/RsyncCommander", "swift") if args.swift else ("linux", "py")

    def key_of(module, qual, kind, label):
        return f"{folder}/{module}.{suffix}\t{qual}\t{kind}\t{label}"
    keys = Counter(key_of(m, q, k, lab) for m, _l, q, k, lab in findings)
    known, states = Counter(), {}
    if args.baseline.exists():
        for row in args.baseline.read_text(encoding="utf-8").splitlines():
            cells = row.split("\t")
            if len(cells) >= 5 and not row.startswith("#"):
                key = "\t".join(cells[:4])
                known[key], states[key] = int(cells[4]), cells[5] if len(cells) > 5 else "not reviewed"
    if args.update_baseline:
        args.baseline.write_text("".join(f"{k}\t{v}\t{states.get(k, 'not reviewed')}\n" for k, v in sorted(keys.items())),
                                 encoding="utf-8")
        known = keys
    new = keys - known
    for module, line, qual, kind, label in findings:
        if key_of(module, qual, kind, label) in new:
            print(f"{folder}/{module}.{suffix}:{line}: {label} ({kind}) in {qual} runs on the window thread – move it off "
                  f"(off_window) or add '# ui-ok: <reason>'")
    if args.swift:
        print(f"{len(findings)} blocking calls outside visible background blocks; {sum(new.values())} new")
        return 1 if new else 0
    by_kind = Counter(f[3] for f in findings)
    print(f"{len(project.funcs)} functions, {len(parent)} reachable from the window thread, {len(findings)} blocking calls there "
          f"({', '.join(f'{k} {v}' for k, v in by_kind.most_common())}); {sum(new.values())} new")
    return 1 if new else 0


if __name__ == "__main__":
    sys.exit(main())
