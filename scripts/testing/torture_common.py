"""Spoločný základ pre torture_events.py a torture_server.py: voľby, dočasný priečinok, jadro, výpis výsledkov.

Výpis má rovnaký tvar ako torture_test.py (ok/FAIL meno, riadky [invariant], ZNÁME), aby ho torture_night.py vedel čítať."""
import argparse, atexit, os, random, shlex, shutil, signal, sys, tempfile, time, traceback

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import torture_test as T


def parser():
    ap = argparse.ArgumentParser()
    ap.add_argument("engine", nargs="?", default=".build/release/RsyncCommander")
    ap.add_argument("--seed", type=int, default=None)
    ap.add_argument("--seconds", type=float, default=50)
    ap.add_argument("--only", default=None)
    ap.add_argument("--cases", default=None)
    return ap


def suite(args, parameters, run_case, setup=None, teardown=None, script=None):
    """Prejde prípady jednej sady. `parameters(index)` vráti slovník s „name“, `run_case(c)` vráti T.Checker."""
    if not os.access(args.engine, os.X_OK):
        sys.exit("jadro neexistuje: " + args.engine)
    T.SEED = args.seed if args.seed is not None else random.SystemRandom().randrange(1, 10**6)
    T.WORK = os.path.realpath(tempfile.mkdtemp(prefix="rsct-tyranie-"))

    def clean():
        T.cleanup()
        if teardown:
            teardown()

    atexit.register(clean)

    def stop(*_):
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        signal.signal(signal.SIGINT, signal.SIG_IGN)
        T.STOP.set()
        raise KeyboardInterrupt

    for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(number, stop)
    os.makedirs(T.WORK + "/domov")
    T.ENGINE = T.WORK + "/RsyncCommander"
    shutil.copy2(os.path.abspath(args.engine), T.ENGINE)
    print(f"semienko {T.SEED}", flush=True)
    try:
        if setup:
            setup()
        if args.cases:
            queue = [int(x) for x in args.cases.split(",")]
        elif args.only:
            queue = [i for i in range(1000) if args.only in parameters(i)["name"]]
        else:
            queue = list(range(1000))
        start, done, failed, known, longest = time.time(), 0, 0, {}, 5.0
        for index in queue:
            if not args.only and not args.cases and time.time() - start > args.seconds - min(longest, 12):
                break
            c = parameters(index)
            began = time.time()
            try:
                k = run_case(c)
            except Exception as error:
                if T.STOP.is_set():
                    raise KeyboardInterrupt
                k = T.Checker(c)
                k.fail("test", f"výnimka v teste: {error!r}\n{traceback.format_exc()}")
                k.info = ""
            if k is None:
                continue
            longest = max(longest, time.time() - began)
            done += 1
            print(("FAIL " if k.failures else "ok   ") + c["name"] + "  " + getattr(k, "info", "") + " [%.1f s]" % (time.time() - began))
            for failure in k.failures:
                print("      " + failure)
            for text in k.known:
                print("      známe: " + text)
                known.setdefault(text, []).append(c["name"])
            if k.failures:
                failed += 1
                print("      zopakuj: python3 %s --seed %d --only %s %s" % (
                    shlex.quote(script or sys.argv[0]), T.SEED, c["name"].split("-")[0], shlex.quote(args.engine)))
            sys.stdout.flush()
    except KeyboardInterrupt:
        print("prerušené, upratujem", flush=True)
        sys.exit(130)
    for text, names in known.items():
        print(f"ZNÁME {len(names)}×: {text} (napr. --seed {T.SEED} --only {names[0].split('-')[0]})")
    print("spolu: semienko %d, prípadov %d, zlyhaní %d, %.0f s" % (T.SEED, done, failed, time.time() - start))
    sys.exit(1 if failed or not done else 0)
