"""Pomocník samotestov (nie je súčasťou aplikácie ani balíkov)."""
import os
import subprocess
import time


def pid_alive(pid: int) -> bool:
    """Beží proces? Zombie je mŕtvy: v kontajneri CI siroty nikto neodpratá a kill(pid, 0) pri nich uspeje."""
    if pid <= 0:
        return False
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
