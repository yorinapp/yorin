#!/usr/bin/env python3
"""The Android in-place update, for real: installs the native app on an emulator, fills it with test data, installs the
Flutter build over it and compares what the app sees with expected.json.

  run.py --native NATIVE.apk --flutter FLUTTER-debug.apk [--serial emulator-5554] [--case update|killed|twice|downgrade ...]

Both APKs carry the same application id and signature (locally the debug key: build Flutter with
`flutter build apk --debug --flavor nightly -P yorin.inPlace=true`). Emulators only, and the id must not be installed
there already (`--replace` for a leftover of an earlier run). The app is removed at the end; `--keep` leaves it.
"""
import argparse, json, os, re, shutil, sqlite3, subprocess, sys, tarfile, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
SDK = os.environ.get("ANDROID_HOME") or os.path.expanduser("~/Library/Android/sdk")
newest = lambda d: os.path.join(SDK, d, sorted(os.listdir(os.path.join(SDK, d)), key=lambda v: [int(x) for x in re.findall(r"\d+", v)])[-1])
TOOLS, PLATFORM = newest("build-tools"), newest("platforms")


def sh(*cmd, ok=True, text=True, **kw):
    r = subprocess.run(cmd, capture_output=True, text=text, **kw)
    if ok and r.returncode:
        sys.exit(f"{' '.join(cmd[:6])} failed:\n{(r.stdout or '')[-1500:]}{(r.stderr or '')[-1500:]}")
    return r.stdout


class Device:
    def __init__(self, serial):
        self.base = [os.path.join(SDK, "platform-tools", "adb"), "-s", serial]

    def adb(self, *a, **kw):
        return sh(*self.base, *a, **kw)

    def shell(self, cmd, **kw):
        return self.adb("shell", cmd, **kw)

    def wait(self, what, check, seconds=60):
        end = time.time() + seconds
        while time.time() < end:
            if check():
                return
            time.sleep(0.5)
        sys.exit(f"timed out: {what}")


def badging(apk):
    out = sh(os.path.join(TOOLS, "aapt2"), "dump", "badging", apk)
    return re.search(r"package: name='([^']+)' versionCode='(\d+)'", out).groups()


def build_seeder(target, work):
    manifest = os.path.join(work, "AndroidManifest.xml")
    with open(os.path.join(HERE, "seeder", "AndroidManifest.xml")) as f, open(manifest, "w") as o:
        o.write(f.read().replace("@TARGET@", target))
    jar = os.path.join(PLATFORM, "android.jar")
    classes = os.path.join(work, "classes")
    sh("javac", "--release", "11", "-nowarn", "-cp", jar, "-d", classes, os.path.join(HERE, "seeder", "Seeder.java"))
    names = [os.path.join(d, f) for d, _, fs in os.walk(classes) for f in fs]
    sh(os.path.join(TOOLS, "d8"), "--min-api", "26", "--lib", jar, "--output", work, *names)
    raw, apk = os.path.join(work, "raw.apk"), os.path.join(work, "seeder.apk")
    sh(os.path.join(TOOLS, "aapt2"), "link", "-I", jar, "--manifest", manifest, "-A", os.path.join(HERE, "seeder", "assets"), "-o", raw)
    sh("zip", "-qj", raw, os.path.join(work, "classes.dex"))
    sh(os.path.join(TOOLS, "zipalign"), "-f", "4", raw, apk)
    key = os.path.expanduser("~/.android/debug.keystore")
    sh(os.path.join(TOOLS, "apksigner"), "sign", "--ks", key, "--ks-pass", "pass:android", apk)
    return apk


def launch(d, pkg):
    activity = d.shell(f"cmd package resolve-activity --brief -c android.intent.category.LAUNCHER {pkg}").split()[-1]
    d.shell(f"am start -n {activity}")


def seed(d, pkg, native, seeder):
    d.adb("install", "-r", native)
    launch(d, pkg)
    # The app creates its databases on first launch; the seeder says so when one is missing.
    for _ in range(20):
        time.sleep(1.5)
        d.shell(f"am force-stop {pkg}") if _ else None
        d.adb("install", "-r", "-t", seeder)
        out = d.shell("am instrument -w app.yorin.updatetest/.Seeder", ok=False)
        if "seed=ok" in out:
            break
        if "never created" not in out:
            sys.exit(f"seeding failed:\n{out[-1500:]}")
        launch(d, pkg)
        time.sleep(3)
    else:
        sys.exit("the native app never created its databases")
    # The native app opens the data once more, so what is updated is an install it accepts.
    launch(d, pkg)
    time.sleep(6)
    if not d.shell(f"pidof {pkg}", ok=False).strip():
        sys.exit("the native app does not run on the test data")
    d.shell(f"am force-stop {pkg}")


def run_as(d, pkg, cmd):
    return d.shell(f"run-as {pkg} sh -c '{cmd}'", ok=False)


def update(d, pkg, flutter, kill=False):
    d.adb("install", "-r", flutter)
    run_as(d, pkg, "touch files/yorin-migration-dump.request; rm -f files/yorin-migration-dump.json")
    if kill:
        # Watched and killed from the app's own user on the device: from here it would come too late. The import's
        # work folder is there only while it runs.
        run_as(d, pkg, "rm -rf files/android-import")
        watch = subprocess.Popen(
            [*d.base, "shell", f"run-as {pkg} sh -c 'i=0; while [ ! -d files/android-import/snapshot ] && [ $i -lt 3000 ]; "
             f"do i=$((i+1)); sleep 0.01; done; kill -9 $(pidof {pkg}) && echo killed'"], stdout=subprocess.PIPE, text=True)
        time.sleep(0.5)
        launch(d, pkg)
        if "killed" not in watch.communicate(timeout=90)[0]:
            sys.exit("the app was not killed")
        left = run_as(d, pkg, "ls -d files/android-import files/*.sqlite* 2>/dev/null")
        if "android-import" not in left:
            sys.exit("the import had finished before the app was stopped")
        print("  killed while importing; left behind:", " ".join(left.split()))
    launch(d, pkg)
    return dump(d, pkg)


def dump(d, pkg):
    d.wait("the app's dump", lambda: run_as(d, pkg, "ls files/yorin-migration-dump.json 2>/dev/null").strip(), 90)
    time.sleep(1)
    return json.loads(run_as(d, pkg, "cat files/yorin-migration-dump.json"))


def record(d, pkg, out):
    """Saves the seeded native install as the golden fixture: its databases, settings and small files, without what the
    device's own services wrote or its Keystore encrypted."""
    with tempfile.TemporaryDirectory() as work:
        tar = os.path.join(work, "data.tar")
        with open(tar, "wb") as f:
            subprocess.run([*d.base, "exec-out", f"run-as {pkg} sh -c 'tar -cf - databases shared_prefs files 2>/dev/null'"], stdout=f, check=True)
        with tarfile.open(tar) as t:
            t.extractall(os.path.join(work, "data"), filter="data")
        data = os.path.join(work, "data")
        shutil.rmtree(out, ignore_errors=True)
        os.makedirs(os.path.join(out, "databases"))
        for name in sorted(os.listdir(os.path.join(data, "databases"))):
            source = os.path.join(data, "databases", name)
            if name.endswith((".db", ".sqlite")) and not name.startswith(("androidx.", "com.google", "google_", "exoplayer")):
                with sqlite3.connect(source) as c:
                    c.execute("PRAGMA wal_checkpoint(TRUNCATE)")
                    c.execute("PRAGMA journal_mode=DELETE")
                c.close()
                shutil.copy(source, os.path.join(out, "databases", name))
        print("  files:", *sorted(os.path.relpath(os.path.join(r, f), data) for r, _, fs in os.walk(data) for f in fs), sep="\n    ")
        for folder in ("shared_prefs", "files"):
            shutil.copytree(os.path.join(data, folder), os.path.join(out, folder))


def compare(got):
    want = json.load(open(os.path.join(HERE, "expected.json")))
    bad = []

    def eq(name, a, b):
        if a != b:
            bad.append(f"{name}: expected {b!r}, got {a!r}")

    for k, v in want["library"].items():
        eq(f"library.{k}", got["library"].get(k), v)
    for c in want["categories"]:
        if c not in got["library"]["categories"]:
            bad.append(f"category missing: {c}")
    for k, v in want["tables"].items():
        eq(f"table {k}", got["tables"].get(k), v)
    eq("pins", got["library"].get("pins"), want["pins"])
    for k, v in want["settings"].items():
        value = got["settings"].get(f"yorin.{k}")
        eq(f"setting {k}", sorted(value) if isinstance(value, list) else value, v)
    for k in want["rawSettings"]:
        if not got["settings"].get(k):
            bad.append(f"list missing: {k}")
    for k, v in want["secrets"].items():
        eq(f"secret {k} (length)", got["secureStorage"].get(k), v)
    for f in want["files"]:
        if f not in got["supportFiles"]:
            bad.append(f"file missing: {f}")
    eq("saved novel chapters", sum(1 for f in got["supportFiles"] if f.startswith("novel-downloads/") and f.endswith(".html")), want["novelDownloads"])
    eq("custom covers", sum(1 for f in got["supportFiles"] if f.startswith("custom_covers/") and f.endswith(".jpg")), want["customCovers"])
    issues = got["settings"].get("yorin.migration_issues")
    if issues and issues != "[]":
        bad.append(f"reported as not moved: {issues}")
    return bad


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--native", required=True)
    ap.add_argument("--flutter", required=True)
    ap.add_argument("--serial", default="emulator-5554")
    ap.add_argument("--case", action="append", choices=["update", "killed", "twice", "downgrade"])
    ap.add_argument("--out", help="folder for the dump and a screenshot")
    ap.add_argument("--record", help="only seed the native app and save it as a fixture in this folder")
    ap.add_argument("--replace", action="store_true")
    ap.add_argument("--keep", action="store_true")
    o = ap.parse_args()
    if not o.serial.startswith("emulator-"):
        sys.exit("emulators only: this removes the app and its data")
    (pkg, old), (new_pkg, new) = badging(o.native), badging(o.flutter)
    if pkg != new_pkg or int(new) <= int(old):
        sys.exit(f"not an update: {pkg} {old} -> {new_pkg} {new}")
    d = Device(o.serial)
    if f"package:{pkg}\n" in d.shell(f"pm list packages {pkg}") and not o.replace:
        sys.exit(f"{pkg} is already installed on {o.serial}; use --replace if it is a leftover of this test")
    failed = False
    with tempfile.TemporaryDirectory() as work:
        seeder = build_seeder(pkg, work)
        for case in o.case or ["update", "killed", "twice", "downgrade"]:
            start = time.time()
            print(f"{case}:")
            d.adb("uninstall", pkg, ok=False)
            seed(d, pkg, o.native, seeder)
            if o.record:
                # The Flutter debug build lets its files be read; it changes nothing before its first start.
                d.adb("install", "-r", o.flutter)
                record(d, pkg, o.record)
                break
            got = update(d, pkg, o.flutter, kill=case == "killed")
            bad = compare(got)
            if case == "twice":
                d.shell(f"am force-stop {pkg}")
                run_as(d, pkg, "rm -f files/yorin-migration-dump.json")
                launch(d, pkg)
                bad += [f"second start: {b}" for b in compare(dump(d, pkg))]
            if case == "downgrade":
                out = subprocess.run([*d.base, "install", "-r", o.native], capture_output=True, text=True)
                if "DOWNGRADE" not in out.stdout + out.stderr:
                    bad.append(f"Android did not refuse the older app: {out.stdout}{out.stderr}")
            if o.out:
                time.sleep(12)  # the first screen after the import, for the picture
                os.makedirs(o.out, exist_ok=True)
                json.dump(got, open(os.path.join(o.out, f"{case}.json"), "w"), indent=1, ensure_ascii=False)
                png = subprocess.run([*d.base, "exec-out", "screencap", "-p"], capture_output=True).stdout
                open(os.path.join(o.out, f"{case}.png"), "wb").write(png)
            print("\n".join(f"  FAIL {b}" for b in bad) or "  ok", f"({time.time() - start:.0f}s)")
            failed |= bool(bad)
    d.adb("uninstall", "app.yorin.updatetest", ok=False)
    if not o.keep:
        d.adb("uninstall", pkg, ok=False)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
