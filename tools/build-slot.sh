#!/usr/bin/env bash
# Build lanes for parallel Claude sessions on one machine.
#
# One lane per toolchain - android (Gradle, emulator), ios (Xcode, swift test, simulators), desktop (Cargo, Tauri,
# desktop-check), web (website pnpm) - one job per lane, so Android, iOS, desktop and web builds can run at the same
# time, but only when there is memory for them: a job starts when its lane has room (one job per lane, or as many as
# <common-dir>/yorin-lanes allows on this machine, lines like "android=3"), the machine is not under memory
# pressure and enough memory is available (android 5 GB, ios 5, desktop 3, web 1.5; builds that started in the last
# 90 s are counted as already using theirs). If nothing else is building, a job always starts. A job that has waited
# more than 10 minutes goes first. Locks are kernel file locks in the shared .git folder, released when a job ends or
# crashes.
#
#   build-slot.sh [android|ios|desktop|web] <command...>    lane optional: picked from the command
#   build-slot.sh status                                    lanes, running jobs, waiting jobs, memory
#   build-slot.sh status --json                             the same as JSON (read by the dev monitor)
#
# `big`/`small` (the older form) are accepted and mean "pick the lane". Use `bash -c '...'` for && or pipes.
# With a PC configured (tools/remote-build.sh), jobs in YORIN_REMOTE_LANES (default android) run there when it answers;
# YORIN_LOCAL=1 keeps a job here.
# Waits up to YORIN_SLOT_WAIT seconds (default 10800), then exits 75.
# Shared runs: a job asked for while the very same command (same folder, same arguments) is still waiting in line
# does not queue a second build. It rides along: the waiting one has not started, so it builds both changes, and
# the rider prints its output and exits with its code. A rider whose leader dies goes back in line.
# YORIN_SLOT_SHARE=0 turns this off for one job.
set -euo pipefail
dir="${YORIN_SLOT_DIR:-$(git rev-parse --path-format=absolute --git-common-dir)}"
# Free disk space first when it runs low (tools/disk-guard.sh, installed as <common-dir>/yorin-disk-guard).
[ -x "$dir/yorin-disk-guard" ] && { "$dir/yorin-disk-guard" || true; }
py=""
for c in python3 python; do
  if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import sys; sys.exit(sys.version_info[0] < 3)' 2>/dev/null; then py="$c"; break; fi
done
if [ -z "$py" ] && command -v py >/dev/null 2>&1; then py="py -3"; fi
if [ -z "$py" ]; then echo "build-slot: Python 3 not found" >&2; exit 127; fi
# On Windows, commands run through this Git Bash: "bash" alone would find WSL in System32, and Windows cannot start
# shell scripts such as ./gradlew by itself.
if command -v cygpath >/dev/null 2>&1; then export YORIN_BASH="$(cygpath -w "$BASH")"; fi
exec $py -c '
import json, os, re, subprocess, sys, time

try:
    import fcntl
    def try_lock(f, offset=0):
        try:
            fcntl.flock(f.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            return True
        except OSError:
            return False
    def lock_wait(f):
        fcntl.flock(f.fileno(), fcntl.LOCK_EX)
except ImportError:
    import msvcrt
    def try_lock(f, offset=0):
        try:
            f.seek(offset)
            msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
            return True
        except OSError:
            return False
    def lock_wait(f):
        while not try_lock(f):
            time.sleep(0.2)

GB = 2 ** 30

def run_cmd(cmd):
    if os.name == "nt" and os.environ.get("YORIN_BASH"):
        return subprocess.call([os.environ["YORIN_BASH"], "-c", "exec \"$@\"", "build-slot"] + cmd)
    return subprocess.call(cmd)

def say(msg):
    try:
        print("build-slot: " + msg, file=sys.stderr, flush=True)
    except Exception:
        pass

NEED = {"android": 5.0, "ios": 5.0, "desktop": 3.0, "web": 1.5, "other": 3.0, "device": 2.5}
LANES = ["android", "ios", "desktop", "web"]
RAMP = 90          # seconds a new job is assumed not to have allocated its memory yet
RESERVE = 1.0      # GB kept free for the sessions themselves
FAIR = float(os.environ.get("YORIN_SLOT_FAIR", "600"))
REC_OFF = 2 ** 30  # byte locked in record files (Windows locks bytes; keep them readable)

d = sys.argv[1]
args = sys.argv[2:]
base = os.path.join(d, "yorin-slots")
for sub in ("running", "waiting"):
    os.makedirs(os.path.join(base, sub), exist_ok=True)

def caps():
    """Jobs allowed at once per lane on this machine: <common-dir>/yorin-lanes (lines like android=3), then
    YORIN_SLOT_CAP_<LANE>; default 1. The memory gate still decides whether each one starts."""
    out = {lane: 1 for lane in LANES + ["other", "device"]}
    try:
        for line in open(os.path.join(d, "yorin-lanes")):
            k, _, v = line.split("#")[0].strip().partition("=")
            if k.strip() in out and v.strip().isdigit():
                out[k.strip()] = max(1, int(v))
    except OSError:
        pass
    for lane in out:
        v = os.environ.get("YORIN_SLOT_CAP_" + lane.upper(), "")
        if v.isdigit():
            out[lane] = max(1, int(v))
    return out

def lane_lock(lane, n):
    return os.path.join(d, "yorin-lane-%s.lock" % lane if n == 0 else "yorin-lane-%s-%d.lock" % (lane, n))

def detect(cmd):
    s = " ".join(cmd)
    first = os.path.basename(cmd[0]) if cmd else ""
    if first == "emulator" or re.search(r"(^|[ /])emulator -avd", s): return "device"   # one emulator at a time
    if first == "adb": return "none"                                                 # quick, no lane
    if re.search(r"gradle|build-android|release-android|apps/android|\badb\b|emulator", s): return "android"
    if re.search(r"xcodebuild|build-ios|test-ios|gen-ios|swift (test|build)|simctl|leak-guard|apps/ios", s): return "ios"
    if re.search(r"cargo|desktop-|tauri|apps/desktop", s): return "desktop"
    if re.search(r"web-|pnpm|vitest|apps/web|npm", s): return "web"
    return "other"

def memory():
    """(available GB, under pressure?)"""
    if "YORIN_SLOT_FORCE_AVAIL" in os.environ:
        return float(os.environ["YORIN_SLOT_FORCE_AVAIL"]), os.environ.get("YORIN_SLOT_FORCE_PRESSURE") == "1"
    try:
        if sys.platform == "darwin":
            o = subprocess.run(["vm_stat"], capture_output=True, text=True).stdout
            ps = int(re.search(r"page size of (\d+)", o).group(1))
            pages = lambda k: int(re.search(k + r":\s+(\d+)", o).group(1))
            avail = sum(pages(k) for k in ("Pages free", "Pages inactive", "Pages speculative", "Pages purgeable")) * ps / GB
            lvl = subprocess.run(["sysctl", "-n", "kern.memorystatus_vm_pressure_level"], capture_output=True, text=True).stdout.strip()
            return avail, lvl not in ("", "1")
        if os.name == "nt":
            import ctypes
            class M(ctypes.Structure):
                _fields_ = [("l", ctypes.c_ulong), ("load", ctypes.c_ulong), ("tot", ctypes.c_ulonglong),
                            ("avail", ctypes.c_ulonglong), ("a", ctypes.c_ulonglong), ("b", ctypes.c_ulonglong),
                            ("c", ctypes.c_ulonglong), ("e", ctypes.c_ulonglong), ("f", ctypes.c_ulonglong)]
            m = M(); m.l = ctypes.sizeof(M)
            ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(m))
            return m.avail / GB, m.load >= 85
        info = dict(l.split(":", 1) for l in open("/proc/meminfo"))
        kb = lambda k: int(info[k].split()[0]) * 1024
        return kb("MemAvailable") / GB, kb("MemAvailable") < 0.15 * kb("MemTotal")
    except Exception:
        return 0.0, True   # unknown: only start when nothing else runs

def total_gb():
    try:
        if os.name == "nt":
            import ctypes
            class K(ctypes.Structure):
                _fields_ = [("l", ctypes.c_ulong), ("load", ctypes.c_ulong), ("tot", ctypes.c_ulonglong)] + \
                           [("x%d" % i, ctypes.c_ulonglong) for i in range(6)]
            k = K(); k.l = ctypes.sizeof(K)
            ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(k))
            return k.tot / GB
        return os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES") / GB
    except Exception:
        return 0.0

def records(sub):
    """Live records in running/ or waiting/; removes those whose owner is gone."""
    out = []
    folder = os.path.join(base, sub)
    for name in os.listdir(folder):
        p = os.path.join(folder, name)
        try:
            f = open(p, "r+")
        except OSError:
            continue
        if try_lock(f, REC_OFF):      # nobody holds it: the owner died
            f.close()
            try: os.remove(p)
            except OSError: pass
            continue
        try:
            f.seek(0); out.append(json.loads(f.read() or "{}"))
        except (OSError, ValueError):
            pass
        f.close()
    return out

def legacy_busy():
    """A session on the old kit holding the old single lock counts as a running android/ios job."""
    f = open(os.path.join(d, "yorin-heavy-build.lock"), "a+")
    busy = not try_lock(f)
    f.close()
    return busy

def put(sub, info):
    p = os.path.join(base, sub, "%d" % os.getpid())
    f = open(p, "w+")
    f.write(json.dumps(info)); f.flush()
    try_lock(f, REC_OFF)
    return f, p

def drop(fp):
    f, p = fp
    f.close()
    try: os.remove(p)
    except OSError: pass

if args[:2] == ["status", "--json"]:
    avail, pressure = memory()
    print(json.dumps({"host": os.environ.get("COMPUTERNAME") or os.uname().nodename, "avail": round(avail, 1),
                      "total": round(total_gb(), 1), "pressure": pressure, "caps": caps(), "time": time.time(),
                      "running": records("running"), "waiting": records("waiting")}))
    sys.exit(0)

if args and args[0] == "status":
    avail, pressure = memory()
    print("memory: %.1f GB available%s" % (avail, ", under pressure" if pressure else ""))
    run = records("running")
    cap = caps()
    for lane in LANES + ["other", "device"]:
        jobs = [r for r in run if r.get("lane") == lane]
        print("%-8s %s%s" % (lane + ":", "(%d at once) " % cap[lane] if cap[lane] > 1 else "", "; ".join("%s (%ds, %s)" % (r["cmd"], time.time() - r["start"], r["where"]) for r in jobs) or "free"))
    if legacy_busy():
        print("old lock: busy (a session on the old kit is building)")
    for r in sorted(records("waiting"), key=lambda r: r["since"]):
        print("waiting  %s: %s (%ds, %s)" % (r["lane"], r["cmd"], time.time() - r["since"], r["where"]))
    sys.exit(0)

lane = None
if args and args[0] in LANES + ["other"]:
    lane, args = args[0], args[1:]
elif args and args[0] in ("big", "small", "auto"):
    args = args[1:]
if not args:
    sys.exit("usage: build-slot.sh [android|ios|desktop|web] <command...> | status")
auto = detect(args)
if auto in ("device", "none"):  # an emulator never holds a build lane; adb needs none
    lane = auto
lane = lane or auto
if lane == "none":
    sys.exit(run_cmd(args))
need = float(os.environ.get("YORIN_SLOT_NEED", NEED[lane]))
# Formatting-only Gradle runs (spotlessApply/spotlessCheck) are light: small memory need, and they do not queue behind
# older heavy jobs of other lanes.
_tasks = [x for x in args if x.startswith(":") or (x and not x.startswith("-") and "gradlew" not in x)]
light = lane == "android" and bool(_tasks) and all("spotless" in x.lower() for x in _tasks)
if light and "YORIN_SLOT_NEED" not in os.environ:
    need = 1.5
info = {"lane": lane, "need": need, "cmd": " ".join(args)[:90], "where": os.environ.get("YORIN_SLOT_WHERE") or os.path.basename(os.getcwd()), "cwd": os.getcwd(),
        "pid": os.getpid(), "from": os.environ.get("YORIN_SLOT_FROM", ""),
        "key": json.dumps([os.getcwd(), args] + [os.environ.get(k, "") for k in ("CARGO_TARGET_DIR", "DEVELOPER_DIR", "YORIN_LOCAL")])}

def remote_target(lane):
    """tools/remote-build.sh (installed as .git/yorin-remote-build) when this lane goes to the PC and it answers."""
    if os.environ.get("YORIN_LOCAL"):
        return None
    conf = {}
    path = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "yorin", "remote-build")
    try:
        for line in open(path):
            k, _, v = line.strip().partition("=")
            conf[k] = v.strip().strip(chr(34))
    except OSError:
        pass
    conf.update({k: v for k, v in os.environ.items() if k.startswith("YORIN_REMOTE_")})
    script = os.path.join(d, "yorin-remote-build")
    if not conf.get("YORIN_REMOTE_HOST") or lane not in (conf.get("YORIN_REMOTE_LANES") or "android").split():
        return None
    if not os.access(script, os.X_OK):
        return None
    okf = os.path.join(base, "remote-ok")
    try:
        when, ok = open(okf).read().split()
        if time.time() - float(when) < 60:
            return script if ok == "1" else None
    except (OSError, ValueError):
        pass
    runner = (conf.get("YORIN_REMOTE_SSH") or "ssh -o BatchMode=yes -o ConnectTimeout=4 " + conf["YORIN_REMOTE_HOST"]).split()
    try:
        ok = subprocess.run(runner + ["true"], capture_output=True, timeout=8).returncode == 0
    except (OSError, subprocess.SubprocessError):
        ok = False
    try:
        open(okf, "w").write("%f %d" % (time.time(), ok))
    except OSError:
        pass
    return script if ok else None

def remote_fits(lane, args):
    """Only builds go to the PC: device work (adb, emulator, installs, connected tests) and signed releases stay on
    this machine. The one release build that goes there is the unsigned nightly (-Pyorin.nightly.unsigned=true): it
    carries no key, tools/nightly/build.sh signs the APKs on the Mac."""
    s = " ".join(args)
    words = r"\badb\b|emulator|install|connected"
    if "-Pyorin.nightly.unsigned=true" not in s:
        words += "|release"
    if re.search(words, s, re.I):
        return False
    return lane != "device"  # Android branches without the Windows fix get it on the PC (remote-build.sh)

target = remote_target(lane) if remote_fits(lane, args) else None
if target:
    say("running on the PC (%s lane); YORIN_LOCAL=1 builds here" % lane)
    env = dict(os.environ)
    if lane == "android" and "assemble" in " ".join(args):  # the APKs come back, ready to install here
        env["YORIN_REMOTE_FETCH_TOP"] = "apps/android/app/build/outputs/apk"
    try:
        sys.exit(subprocess.call([target] + args, env=env))
    except KeyboardInterrupt:
        sys.exit(130)

share = os.environ.get("YORIN_SLOT_SHARE", "1") != "0"
done_dir = os.path.join(base, "done")
os.makedirs(done_dir, exist_ok=True)
for name in os.listdir(done_dir):  # results nobody will read any more
    try:
        fp = os.path.join(done_dir, name)
        if time.time() - os.path.getmtime(fp) > 3600: os.remove(fp)
    except OSError:
        pass

def leader_of(now_waiting):
    """An earlier job with the same key that is still waiting: its build will include this change too."""
    for w in sorted(now_waiting, key=lambda r: r["since"]):
        if w.get("key") == info["key"] and w["pid"] != os.getpid() and not w.get("rides") and w["since"] < since:
            return w
    return None

def ride(leader):
    """Wait for the leader to finish and take its result; None when it died without one."""
    say("the same build is already waiting in line (%s): sharing its result" % leader["where"])
    res = os.path.join(done_dir, "%d.json" % leader["pid"])
    while True:
        if os.path.exists(res):
            try:
                r = json.load(open(res))
            except (OSError, ValueError):
                time.sleep(1); continue
            try:
                sys.stdout.write(open(r["out"], errors="replace").read()); sys.stdout.flush()
            except OSError:
                pass
            return r["code"]
        alive = any(x["pid"] == leader["pid"] for x in records("waiting") + records("running"))
        if not alive and not os.path.exists(res):
            say("the shared build ended without a result; back in line")
            return None
        time.sleep(2)

def run_shared(cmd):
    """Run the command; when riders wait on it, also keep its output for them."""
    riders = [w for w in records("waiting") if w.get("rides") == os.getpid()]
    if not riders:
        return run_cmd(cmd), None
    out = os.path.join(done_dir, "%d.log" % os.getpid())
    full = [os.environ["YORIN_BASH"], "-c", "exec \"$@\"", "build-slot"] + cmd if os.environ.get("YORIN_BASH") else cmd
    with open(out, "wb") as log:
        proc = subprocess.Popen(full, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        for chunk in iter(lambda: proc.stdout.readline(), b""):
            sys.stdout.buffer.write(chunk); sys.stdout.buffer.flush()
            log.write(chunk)
        code = proc.wait()
    return code, out

deadline = time.time() + float(os.environ.get("YORIN_SLOT_WAIT", "10800"))
since = time.time()
waiting = None
said = ""
while True:
    reason = ""
    lane_f = None
    if share:
        admit = open(os.path.join(d, "yorin-slot-admit.lock"), "a+")
        lock_wait(admit)
        lead = leader_of(records("waiting"))
        if lead:
            if waiting: drop(waiting)
            waiting = put("waiting", dict(info, since=since, rides=lead["pid"]))
        admit.close()
        if lead:
            code = ride(lead)
            drop(waiting); waiting = None
            if code is not None:
                sys.exit(code)
            since = time.time()  # back in line, behind those already waiting
            continue
    for n in range(caps()[lane]):
        f = open(lane_lock(lane, n), "a+")
        if try_lock(f):
            lane_f = f
            break
        f.close()
    if lane_f:
        admit = open(os.path.join(d, "yorin-slot-admit.lock"), "a+")
        lock_wait(admit)
        run = records("running")
        others = len(run) + (1 if legacy_busy() else 0)
        now = time.time()
        if others == 0:
            ok = True
        else:
            avail, pressure = memory()
            ramping = sum(r["need"] for r in run if now - r["start"] < RAMP)
            free = avail - ramping - RESERVE
            older = [] if light else [w for w in records("waiting") if w["pid"] != os.getpid() and now - w["since"] > FAIR and w["since"] < since]
            ok = not pressure and free >= need and not older
            reason = ("memory pressure" if pressure else
                      "%.1f GB free, needs %.1f" % (max(free, 0), need) if free < need else
                      "a job waiting longer goes first")
        if ok:
            rec = put("running", dict(info, start=now))
            admit.close()
            if waiting: drop(waiting)
            if said: say("starting in the %s lane" % lane)
            try:
                code, out = run_shared(args) if share else (run_cmd(args), None)
            except KeyboardInterrupt:
                code, out = 130, None
            if out:
                res = os.path.join(done_dir, "%d.json" % os.getpid())
                open(res + ".tmp", "w").write(json.dumps({"code": code, "out": out}))
                os.replace(res + ".tmp", res)
            drop(rec)
            lane_f.close()
            sys.exit(code)
        admit.close()
    else:
        reason = "the %s lane is busy" % lane
    if lane_f:
        lane_f.close()
    if waiting is None:
        waiting = put("waiting", dict(info, since=since))
    if re.sub(r"[0-9.]+ GB", "", reason) != re.sub(r"[0-9.]+ GB", "", said):  # not again for every memory change
        say("waiting (%s)..." % reason)
        said = reason
    if time.time() > deadline:
        say("no start after waiting, giving up")
        drop(waiting)
        sys.exit(75)
    time.sleep(2)
' "$dir" "$@"
