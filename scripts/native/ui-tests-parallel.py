#!/usr/bin/env python3
"""The app's UI tests on several simulators at once (scripts/native/ui-tests.sh calls it).

The whole suite one test after another took about 35 minutes on an M2 Pro; nearly all
of it is each test starting the app afresh. Here the tests are dealt out one by one over
`workers` simulators by how long each usually takes (the middle of its last three runs,
kept as "Class/test" in ~/Library/Caches/casy-ui-test-times.json), each simulator with its own fake backend
(port 4318 + n, handed to its runner as CASY_BACKEND), the app built once. They are the
tests' own, "Casy Test 1" and up, made when missing and shut down afterwards. The
person's own simulator (iPhone 17) is shut down for the run and started again after,
to leave its memory to the test simulators.

Now and then the app never tells the test runner its animations are done, and XCTest
then waits 60 s before every step: one test once took 17 minutes, and still passed.
A watch on each runner's log closes the app when that happens twice in one test, so the
test fails at once; every failed test is then run once more, alone, and one that passes
the second time is reported as flaky rather than failed. UI_TESTS_STRICT=1 runs nothing
twice: any failure fails the run, as one after another always did.

The simulators are started one at a time, each fully up before the next, and on a Mac with
less than 32 GB only once the app is built: right after a restart, four cold starts at once
on top of the build took a 16 GB Mac's load past 900 and filled its swap (21 Nov 2026). A guard stops the whole
run, simulators and all, if the Mac still chokes (memory critical, or frozen).

On an M2 Pro with 16 GB: about 50 min one after another, 19 min on 2, 10 min on 4.
On an M3 Max with 36 GB (18 Dec 2026, before QuickWaits.swift): 11.2 min on 4, 8.7 and 8.6
on 6, 8.6 and 9.5 on 8, where other tests failed each time. With
QuickWaits: 6.4 to 6.6 on 6, and no real gain on 7. So 6; on 16 GB use 4.

Named classes (UI_TESTS=AppUITests/HomeUITests, several with commas or spaces) are dealt
out the same way, so one long class is spread over the simulators too.

  scripts/native/ui-tests.sh                       # every test, UI_TEST_WORKERS simulators (default 6)
  UI_TESTS=AppUITests/HomeUITests scripts/native/ui-tests.sh  # one class, its tests over the simulators
  UI_TESTS_STRICT=1 scripts/native/ui-tests.sh    # no second tries
  UI_TEST_WORKERS=1 scripts/native/ui-tests.sh     # one after another, as before
"""
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

ROOT = Path(subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip())
TESTS = ROOT / "ios/App/AppUITests"
TIMES = Path.home() / "Library/Caches/casy-ui-test-times.json"
# 390 x 844 points, the size every screen is drawn for.
MODEL = "iPhone 17e"
PERSONAL = "iPhone 17"
FIRST_PORT = 4318
# Memory enough to start the simulators while the app builds.
ROOMY = os.sysconf("SC_PHYS_PAGES") * os.sysconf("SC_PAGE_SIZE") >= 32 * 2**30
APP_ID = "app.casy"
STALL = "App animations complete notification not received"
STARTED = re.compile(r"Test Case '-\[AppUITests\.(\w+) (\w+)\]' started")
CASE = re.compile(r"Test Case '-\[AppUITests\.(\w+) (\w+)\]' (passed|failed) \(([\d.]+) seconds\)")


def run(*args, **kw):
    return subprocess.run(list(args), check=True, text=True, capture_output=True, **kw).stdout


def devices():
    return json.loads(run("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"]


def find(name):
    for list_ in devices().values():
        for d in list_:
            if d["name"] == name:
                return d
    return None


def simulators(count):
    """The test simulators, "Casy Test 1"…: the tests' own, each made once on the newest iOS,
    so no simulator a person uses or deletes is needed (iPhone 17e was gone, 21 Dec 2026)."""
    found = []
    for n in range(1, count + 1):
        name = f"Casy Test {n}"
        d = find(name)
        if d:
            udid = d["udid"]
        else:
            print(f"ui-tests: making the simulator {name} (once)")
            udid = run("xcrun", "simctl", "create", name, MODEL).strip()
        found.append(udid)
    return found


CLASS = re.compile(r"final class (\w+UITests)\s*:\s*XCTestCase")


def classes():
    names = []
    for f in sorted(TESTS.glob("*UITests.swift")):
        for m in CLASS.finditer(f.read_text()):
            if m.group(1) not in ("ParityUITests", "AppStoreUITests"):
                names.append(m.group(1))
    return names


def methods(cls):
    """A class's test methods, as "Class/test": the text from its declaration to the next class's."""
    for f in sorted(TESTS.glob("*UITests.swift")):
        text = f.read_text()
        found = [m for m in CLASS.finditer(text)]
        for i, m in enumerate(found):
            if m.group(1) == cls:
                body = text[m.end():found[i + 1].start() if i + 1 < len(found) else len(text)]
                return [f"{cls}/{t}" for t in re.findall(r"func (test\w+)\s*\(", body)]
    sys.exit(f"ui-tests: no class {cls} in {TESTS}")


def units():
    """What to deal out: every test, or the named classes' tests."""
    asked = [a.removeprefix("AppUITests/") for a in re.split(r"[,\s]+", os.environ.get("UI_TESTS", "")) if a]
    out = []
    for a in asked or classes():
        out += [a] if "/" in a else methods(a)
    return out


def recorded():
    """Each test's last few times (an older file kept one number)."""
    try:
        raw = json.loads(TIMES.read_text())
    except (OSError, ValueError):
        return {}
    return {k: v if isinstance(v, list) else [v] for k, v in raw.items()}


def typical(runs):
    return sorted(runs)[len(runs) // 2]


def deal(names, workers):
    """The longest first, each to the simulator with the least so far. A test
    never seen is guessed at the average of the others."""
    times = {k: typical(v) for k, v in recorded().items()}
    known = [times[n] for n in names if n in times]
    guess = sum(known) / len(known) if known else 15
    loads = [[0.0, []] for _ in range(min(workers, len(names)))]
    for n in sorted(names, key=lambda n: -times.get(n, guess)):
        least = min(loads, key=lambda l: l[0])
        least[0] += times.get(n, guess)
        least[1].append(n)
    return [l[1] for l in loads if l[1]]


def booted(udid):
    for list_ in devices().values():
        for d in list_:
            if d["udid"] == udid:
                return d["state"] == "Booted"
    return False


def start(sims, stopping):
    """One at a time, each fully started (bootstatus -b boots and waits) before the next."""
    for n, udid in enumerate(sims):
        if stopping.is_set():
            return
        if not booted(udid):
            print(f"ui-tests: starting simulator {n + 1}")
            subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], capture_output=True)
        grant_calendars(udid)


def watch(path, udid, proc, stalls):
    """Closes the app when a test has waited out XCTest's idle check twice."""
    current, seen, pos = None, 0, 0
    while proc.poll() is None:
        time.sleep(5)
        try:
            with open(path, errors="replace") as f:
                f.seek(pos)
                chunk = f.read()
                pos = f.tell()
        except OSError:
            continue
        for line in chunk.splitlines():
            m = STARTED.search(line)
            if m:
                current, seen = f"{m.group(1)}.{m.group(2)}", 0
            elif STALL in line and current:
                seen += 1
                if seen == 2:
                    stalls.append(current)
                    subprocess.run(["xcrun", "simctl", "terminate", udid, APP_ID], capture_output=True)


def grant_calendars(udid):
    """The phone's calendars allowed for the app, as after someone said yes: the app's own
    labels test (#282) fills one, and iOS's question can't be relied on in a test."""
    subprocess.run(["xcrun", "simctl", "privacy", udid, "grant", "calendar", APP_ID], capture_output=True)


def guard(runners, choked):
    """Stops the run when the Mac chokes: macOS calls memory critical three readings running,
    or the guard's own 15 s check comes back over a minute late (the Mac froze). Not the
    load average: on macOS 27 it stayed in the hundreds with the CPU 90 % idle."""
    critical, last = 0, time.time()
    while True:
        time.sleep(15)
        level = int(run("sysctl", "-n", "kern.memorystatus_vm_pressure_level"))
        # The whole gap since the last reading, the reading itself included.
        late, last = time.time() - last - 15, time.time()
        critical = critical + 1 if level >= 4 else 0
        why = "memory critical" if critical == 3 else f"froze for {late:.0f} s" if late > 60 else None
        if why:
            choked.append(why)
            print(f"ui-tests: the Mac is choking ({why}): stopping the run", flush=True)
            for p, _ in runners:
                p.terminate()
            os.kill(os.getpid(), signal.SIGTERM)
            return


def xctest(udid, port, only, result, log):
    env = dict(os.environ, TEST_RUNNER_CASY_BACKEND=f"http://localhost:{port}",
               TEST_RUNNER_CASY_SHOTS=os.environ.get("CASY_SHOTS_DIR", ""))
    args = ["xcodebuild", "test-without-building", "-project", "ios/App/App.xcodeproj", "-scheme", "App",
            "-configuration", "Debug", "-destination", f"platform=iOS Simulator,id={udid}",
            "-parallel-testing-enabled", "NO", "CODE_SIGNING_ALLOWED=NO", "-resultBundlePath", str(result)]
    args += [f"-only-testing:AppUITests/{t}" for t in only]
    return subprocess.Popen(args, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)


def main():
    workers = max(1, int(os.environ.get("UI_TEST_WORKERS", "6")))
    work = Path(tempfile.mkdtemp(prefix="casy-ui-tests-"))
    todo = units()
    groups = deal(todo, workers)
    sims = simulators(len(groups))

    personal = find(PERSONAL)
    personal_was_on = bool(personal) and personal["state"] == "Booted"
    if personal_was_on:
        print(f"ui-tests: shutting down {PERSONAL} for the run")
        subprocess.run(["xcrun", "simctl", "shutdown", personal["udid"]], capture_output=True)

    servers, runners, stalls, retried, choked = [], [], [], {}, []
    starting = None
    stopping = threading.Event()
    started = time.time()
    # Stopped from outside (or by the guard), the finally below still tidies up.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
    threading.Thread(target=guard, args=(runners, choked), daemon=True).start()
    try:
        bundle = work / "fake-backend.mjs"
        run("npx", "esbuild", "scripts/native/fake-backend.ts", "--bundle", "--platform=node", "--format=esm",
            f"--outfile={bundle}", "--log-level=warning", cwd=ROOT)
        for i in range(len(groups)):
            env = dict(os.environ, PORT=str(FIRST_PORT + i), SLOW_ACTIONS="push-set")
            servers.append(subprocess.Popen(["node", str(bundle)], env=env, stdout=subprocess.DEVNULL,
                                            stderr=subprocess.DEVNULL))
        starting = threading.Thread(target=start, args=(sims, stopping))
        if ROOMY:
            starting.start()
        print("ui-tests: building once")
        subprocess.run(["xcodebuild", "build-for-testing", "-project", "ios/App/App.xcodeproj", "-scheme", "App",
                        "-configuration", "Debug", "-destination", f"platform=iOS Simulator,id={sims[0]}",
                        "CODE_SIGNING_ALLOWED=NO", "-quiet"], cwd=ROOT, check=True)

        if not ROOMY:
            starting.start()
        starting.join()

        for i, (group, udid) in enumerate(zip(groups, sims)):
            path = work / f"worker{i + 1}.log"
            log = open(path, "w")
            print(f"ui-tests: simulator {i + 1}: {', '.join(group)}")
            p = xctest(udid, FIRST_PORT + i, group, work / f"worker{i + 1}.xcresult", log)
            threading.Thread(target=watch, args=(path, udid, p, stalls), daemon=True).start()
            runners.append((p, log))
        for p, log in runners:
            p.wait()
            log.close()

        # Each failed test once more, alone on the first simulator.
        first_failed = [f"{c}.{t}" for i in range(len(groups))
                        for c, t, o, _ in CASE.findall((work / f"worker{i + 1}.log").read_text(errors="replace"))
                        if o == "failed"]
        strict = os.environ.get("UI_TESTS_STRICT") == "1"
        if strict and first_failed:
            print("ui-tests: strict (UI_TESTS_STRICT=1): no second tries")
        for n, name in enumerate([] if strict else first_failed):
            print(f"ui-tests: {name} failed; running it once more")
            path = work / f"retry{n + 1}.log"
            with open(path, "w") as log:
                xctest(sims[0], FIRST_PORT, [name.replace(".", "/")], work / f"retry{n + 1}.xcresult", log).wait()
            outcomes = [o for _, _, o, _ in CASE.findall(path.read_text(errors="replace"))]
            retried[name] = bool(outcomes) and all(o == "passed" for o in outcomes)
    finally:
        for s in servers:
            s.terminate()
        stopped = sys.exc_info()[0] is not None
        stopping.set()
        if starting and starting.is_alive():
            starting.join()
        for p, _ in runners:
            if p.poll() is None:
                p.terminate()
        if stopped:
            print("ui-tests: stopped")
        # Never left on: a person seeing six phones run wonders what is going on.
        for udid in sims:
            subprocess.run(["xcrun", "simctl", "shutdown", udid], capture_output=True)
        if personal_was_on:
            print(f"ui-tests: starting {PERSONAL} again")
            subprocess.run(["xcrun", "simctl", "boot", personal["udid"]], capture_output=True)

    # The results, and each test's time for dealing out the next run.
    passed, failed, flaky, took = 0, [], [], {}
    for i in range(len(groups)):
        text = (work / f"worker{i + 1}.log").read_text(errors="replace")
        for cls, test, outcome, seconds in CASE.findall(text):
            took[f"{cls}/{test}"] = float(seconds)
            name = f"{cls}.{test}"
            if outcome == "passed":
                passed += 1
            elif retried.get(name):
                passed += 1
                flaky.append(name)
            else:
                failed.append(name)
        for line in text.splitlines():
            if ": error: " in line and "AppUITests" in line:
                print("ui-tests:   " + line.split("AppUITests/")[-1])
    times = recorded()
    for test, seconds in took.items():
        times[test] = (times.get(test, []) + [round(seconds, 1)])[-3:]
    TIMES.write_text(json.dumps(times, indent=1))

    minutes = (time.time() - started) / 60
    print(f"ui-tests: {passed} passed, {len(failed)} failed, on {len(groups)} simulators in {minutes:.1f} min")
    for f in failed:
        print(f"ui-tests:   failed: {f}")
    for f in flaky:
        print(f"ui-tests:   flaky (failed, then passed alone): {f}")
    for s in sorted(set(stalls)):
        print(f"ui-tests:   stalled (the app never went idle; closed it): {s}")
    bad = [i + 1 for i, (p, _) in enumerate(runners) if p.returncode != 0]
    crashed = bad and not failed and not flaky
    if crashed:
        print(f"ui-tests: simulator {bad} ended badly; its log: {work}/worker{bad[0]}.log")
    print(f"ui-tests: logs and results in {work}")
    sys.exit(1 if failed or crashed else 0)


if __name__ == "__main__":
    main()
