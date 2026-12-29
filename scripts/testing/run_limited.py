#!/usr/bin/env python3
"""Spustí príkaz s časovým limitom (testy nesmú visieť donekonečna):

    python3 scripts/testing/run_limited.py SEKUNDY príkaz [argumenty…]

Príkaz beží vo vlastnej relácii; po limite dostane celá jeho skupina procesov TERM, po chvíli KILL a kód je 124.
Na proces, ktorý neskončí ani po KILL (uviazol v zápise na disk), sa už nečaká. INT, TERM a HUP sa posúvajú ďalej."""
import os, signal, subprocess, sys, time

GRACE = float(os.environ.get("RSC_LIMIT_GRACE") or 30)   # čas na upratanie po TERM (odpojenie obrazov diskov)


class Stopped(Exception):
    pass


def stop(signum, _frame):
    raise Stopped(signum)


def alive(process):
    process.poll()   # pozbiera skončeného potomka, inak by skupina „žila“ ďalej ako zombie
    try:
        os.killpg(process.pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        pass
    return True


def end_group(process, first):
    for sig, wait in ((first, GRACE), (signal.SIGKILL, 5)):
        try:
            os.killpg(process.pid, sig)
        except OSError:
            pass
        until = time.monotonic() + wait
        while time.monotonic() < until:
            if not alive(process):
                return
            time.sleep(0.05)


def main():
    if len(sys.argv) < 3:
        sys.exit("použitie: run_limited.py SEKUNDY príkaz [argumenty…]")
    limit = float(sys.argv[1])
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, stop)
    try:
        process = subprocess.Popen(sys.argv[2:], start_new_session=True)
    except OSError as error:
        print(f"FAIL  príkaz sa nedá spustiť: {error}", file=sys.stderr)
        return 127
    try:
        code = process.wait(limit)
    except subprocess.TimeoutExpired:
        # skript odovzdaný cez „zsh -c“ sa do hlásenia nevypisuje
        shown = " ".join(a for a in sys.argv[2:] if "\n" not in a)[:200]
        print(f"\nFAIL  prekročený časový limit {limit:g} s: {shown}", file=sys.stderr, flush=True)
        end_group(process, signal.SIGTERM)
        return 124
    except Stopped as stopped:
        signum = stopped.args[0]
        for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(sig, signal.SIG_IGN)
        end_group(process, signum)
        return 128 + signum
    return code if code >= 0 else 128 - code


if __name__ == "__main__":
    sys.exit(main())
