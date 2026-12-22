"""Pomocník samotestov (nie je súčasťou aplikácie ani balíkov)."""
import os
import subprocess
import sys
import time


def pid_alive(pid: int) -> bool:
    """Beží proces? Zombie je mŕtvy: v kontajneri CI siroty nikto neodpratá a kill(pid, 0) pri nich uspeje."""
    if pid <= 0:
        return False
    if sys.platform == "win32":   # os.kill(pid, 0) by vo Windowse poslal Ctrl+C, nie otázku
        import ctypes
        kernel = ctypes.windll.kernel32
        handle = kernel.OpenProcess(0x1000, False, pid)   # PROCESS_QUERY_LIMITED_INFORMATION
        if not handle:
            return False
        code = ctypes.c_ulong()
        ok = kernel.GetExitCodeProcess(handle, ctypes.byref(code))
        kernel.CloseHandle(handle)
        return bool(ok) and code.value == 259   # STILL_ACTIVE
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    try:
        with open(f"/proc/{pid}/stat", "rb") as f:
            return f.read().rsplit(b")", 1)[1].split()[0] != b"Z"
    except (OSError, IndexError):
        pass
    try:
        state = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True, timeout=10).stdout.strip()
        return bool(state) and not state.startswith("Z")
    except (OSError, subprocess.SubprocessError):
        return True


def pid_gone(pid: int, limit: float = 3.0) -> bool:
    """Počká najviac `limit` sekúnd, kým proces skončí. Neplatné číslo procesu = chyba testu, nie úspech."""
    if pid <= 0:
        return False
    end = time.monotonic() + limit
    while pid_alive(pid):
        if time.monotonic() > end:
            return False
        time.sleep(0.05)
    return True


def run_script_fakes(folder) -> None:
    """Windows: falošné programy testov sú skripty v Pythone s „#!“, ktoré Windows nevie spustiť. Kto spúšťa taký súbor z priečinka
    `folder` (aj keď sa volá „*.exe“), dostane pred neho interpreter. Mimo Windowsu nerobí nič. Platí len v procese testu – potomkovia
    (napr. rscc spustený testom) túto náhradu nemajú."""
    if sys.platform != "win32":
        return
    root = os.path.normcase(os.path.abspath(str(folder))) + os.sep
    # venv python.exe je len presmerovač (spustí ďalší proces): skutočný interpreter, nech sedí číslo procesu aj jeho ukončenie
    python = getattr(sys, "_base_executable", None) or sys.executable

    class Popen(subprocess.Popen):
        def __init__(self, args, *rest, **named):
            if isinstance(args, (list, tuple)) and args and os.path.normcase(os.path.abspath(str(args[0]))).startswith(root):
                try:
                    with open(args[0], "rb") as handle:
                        script = handle.read(2) == b"#!"
                except OSError:
                    script = False
                if script:
                    args = [python, *args]
            super().__init__(args, *rest, **named)

    subprocess.Popen = Popen


def command_lines() -> list[str]:
    """Bežiace procesy ako riadky „pid príkazový riadok“ (Windows nemá ps: zoznam z WMI cez PowerShell)."""
    if sys.platform == "win32":
        root = os.environ.get("SystemRoot") or "C:\\Windows"
        shell = os.path.join(root, "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
        query = ("[Console]::OutputEncoding=[Text.Encoding]::UTF8; "
                 "Get-CimInstance Win32_Process | ForEach-Object { \"$($_.ProcessId) $($_.CommandLine)\" }")
        argv = [shell, "-NoProfile", "-NonInteractive", "-Command", query]
    else:
        argv = ["ps", "-axo", "pid,command"]
    done = subprocess.run(argv, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60, stdin=subprocess.DEVNULL, check=True)
    return done.stdout.splitlines()
