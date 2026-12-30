#!/usr/bin/env python3
"""The native iPhone app updated in place to the Flutter app, on a simulator, with everything checked afterwards.

  run.py --native Yorin.app --flutter Runner.app --udid <simulator> [--case update|killed|twice] [--out DIR] [--keep]

Both apps must be simulator debug builds. The native one is copied and given the Flutter build's bundle id, so no
installed app is touched; it fills itself with its own debug seeds (a library in categories, novels, reading habits
with the reading lock, whose PIN goes to the Keychain), and settings are written on top. What the native database holds
is then compared with what the Flutter app sees after it is installed over it.
"""
import argparse, json, os, plistlib, re, shutil, sqlite3, subprocess, sys, tempfile, time

SETTINGS = {
    "night_mode": 2,
    "pref_default_reading_mode_key": 4,
    "reader_tapping_inverted": "HORIZONTAL",
    "pinned_catalogues": ["7770003"],
}
COUNTS = {
    "favorites": "SELECT COUNT(*) FROM mangas WHERE favorite = 1",
    "chaptersRead": "SELECT COUNT(*) FROM chapters WHERE read = 1",
    "history": "SELECT COUNT(*) FROM history",
    "tracks": "SELECT COUNT(*) FROM manga_sync",
    "pins": "SELECT (SELECT COUNT(*) FROM mangas WHERE pinned_at > 0) + (SELECT COUNT(*) FROM media WHERE pinned_at > 0)"
    " + (SELECT COUNT(*) FROM novel WHERE pinned_at > 0)",
}
TABLES = ["mangas", "chapters", "categories", "mangas_categories", "media", "media_episode", "media_category", "novel",
          "novel_chapter", "manga_sync", "history"]
# What the three seeds below write beside the first two: a tracker entry, pinned titles, and Anime and Movies & TV
# with category sections. Each seed adds to the same database, so a later one may not undo an earlier one.
EXTRA_SEEDS = [
    (["-uitest-libtrack-seed"], "SELECT COUNT(*) FROM manga_sync"),
    (["-uitest-features", "anime-library"], "SELECT COUNT(*) FROM media"),
    (["-uitest-media"], "SELECT COUNT(*) FROM media_episode"),
]
FIXTURE_DOWNLOADS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "..", "..", "contracts",
                                 "fixtures", "migration", "ios", "Downloads")


def sh(*cmd, ok=True, timeout=900, env=None):
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env={**os.environ, **(env or {})})
    if ok and r.returncode:
        sys.exit(f"{' '.join(cmd[:6])} failed:\n{r.stdout[-1500:]}{r.stderr[-1500:]}")
    return r.stdout.strip()


def section(path, name):
    """(file offset, bytes) of a `__TEXT` section."""
    m = re.search(rf"sectname {name}\n\s+segname __TEXT\n\s+addr \S+\n\s+size (\S+)\n\s+offset (\d+)", sh("otool", "-l", path))
    if not m:
        sys.exit(f"{path} has no {name}: not a simulator debug build?")
    with open(path, "rb") as f:
        f.seek(int(m[2]))
        return int(m[2]), f.read(int(m[1], 16))


def share_keychain(native, flutter):
    """Gives the native copy the Flutter build's application-identifier, which decides whose Keychain items it sees.
    The simulator reads it from the executable, not from the signature. In a real update both apps have the same."""
    for name, filler in (("__entitlements", b"\n"), ("__ents_der", b"\0")):
        offset, old = section(native, name)
        _, new = section(flutter, name)
        if len(new) > len(old):
            sys.exit(f"the Flutter build's {name} does not fit in the native app")
        with open(native, "r+b") as f:
            f.seek(offset)
            f.write(new + filler * (len(old) - len(new)))


def executable(app):
    return os.path.join(app, plistlib.load(open(os.path.join(app, "Info.plist"), "rb"))["CFBundleExecutable"])


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--native", required=True)
    ap.add_argument("--flutter", required=True)
    ap.add_argument("--udid", required=True)
    ap.add_argument("--case", action="append", choices=["update", "killed", "twice"])
    ap.add_argument("--out")
    ap.add_argument("--replace", action="store_true")
    ap.add_argument("--save-native", help="folder to save the native database in (journal mode DELETE) before the update")
    ap.add_argument("--keep", action="store_true")
    o = ap.parse_args()
    bundle = plistlib.load(open(os.path.join(o.flutter, "Info.plist"), "rb"))["CFBundleIdentifier"]
    if not bundle.endswith((".fdev", ".takeovertest")):
        sys.exit(f"{bundle}: build the Flutter app with its dev id or the test id app.yorin.ios.takeovertest")
    sim = lambda *a, **kw: sh("xcrun", "simctl", *a, **kw)
    if sim("get_app_container", o.udid, bundle, "data", ok=False) and not o.replace:
        sys.exit(f"{bundle} is already installed; use --replace if it is a leftover of this test")

    sim("boot", o.udid, ok=False)  # a simulator that is shut down refuses installs
    sim("bootstatus", o.udid, timeout=400)
    with tempfile.TemporaryDirectory() as work:
        native = os.path.join(work, "Native.app")
        sh("cp", "-Rc", o.native, native)
        for folder in ("PlugIns", "Watch"):
            shutil.rmtree(os.path.join(native, folder), ignore_errors=True)
        info = os.path.join(native, "Info.plist")
        plist = plistlib.load(open(info, "rb"))
        plist["CFBundleIdentifier"] = bundle
        plistlib.dump(plist, open(info, "wb"))
        share_keychain(executable(native), executable(o.flutter))
        sh("codesign", "-f", "-s", "-", native)

        failed = False
        for case in o.case or ["update", "killed", "twice"]:
            start = time.time()
            print(f"{case}:", flush=True)
            sim("uninstall", o.udid, bundle, ok=False)
            sim("install", o.udid, native)
            data = sim("get_app_container", o.udid, bundle, "data")
            support = os.path.join(data, "Library", "Application Support")
            db = os.path.join(support, "tachiyomi.sqlite")

            def count(sql):
                try:
                    with sqlite3.connect(f"file:{db}?mode=ro", uri=True) as c:
                        return c.execute(sql).fetchone()[0]
                except sqlite3.Error:
                    return 0

            def wait(what, check, seconds=400):
                end = time.time() + seconds
                while time.time() < end:
                    if check():
                        return
                    time.sleep(0.5)
                if o.out:  # a slow machine or a hang: the picture and the app's own log tell
                    os.makedirs(o.out, exist_ok=True)
                    sim("io", o.udid, "screenshot", os.path.join(o.out, "ios-timeout.png"), ok=False)
                    log = sim("spawn", o.udid, "log", "show", "--last", "20m", "--style", "compact", "--predicate", 'process == "Runner"', ok=False)
                    open(os.path.join(o.out, "ios-timeout.log"), "w").write(log)
                sys.exit(f"timed out waiting for {what}")

            for arguments, check in (
                (["-uitest-libnav-seed", "-uitest-novels", "-uitest-novels-seed"], lambda: count("SELECT COUNT(*) FROM mangas WHERE favorite = 1") >= 34 and count("SELECT COUNT(*) FROM novel") > 0),
                (["-uitest-habits-seed", "lock"], lambda: count("SELECT COUNT(*) FROM mangas WHERE title = 'Starfall Academy'") > 0),
            ):
                sim("launch", o.udid, bundle, "-onboarding_completed", "YES", *arguments)
                wait("the native app's seed", check)
                time.sleep(4)
                sim("terminate", o.udid, bundle, ok=False)
            domain = os.path.join(data, "Library", "Preferences", bundle)
            sim("spawn", o.udid, "defaults", "write", domain, "media_mode", "-string", "manga")
            for arguments, query in EXTRA_SEEDS:
                sim("launch", o.udid, bundle, "-onboarding_completed", "YES", *arguments)
                try:
                    wait(f"the seed {' '.join(arguments)}", lambda: count(query) > 0, 120)
                except SystemExit as e:
                    print(f"  seed {' '.join(arguments)} wrote nothing ({e})", flush=True)
                time.sleep(4)
                sim("terminate", o.udid, bundle, ok=False)
            # Pinned titles (`v113-library-pins`): the features seed writes nothing on top of the others, so two manga,
            # a media title and a novel are pinned by hand, and Anime's categories get sections.
            with sqlite3.connect(db) as c:
                for table, ids in (("mangas", 2), ("media", 1), ("novel", 1)):
                    c.execute(f"UPDATE {table} SET pinned_at = 1767000000000 + _id WHERE _id IN (SELECT _id FROM {table} ORDER BY _id LIMIT {ids})")
            c.close()
            # Two chapter downloads, as the native app lays them out (DownloadPaths).
            shutil.copytree(FIXTURE_DOWNLOADS, os.path.join(support, "Downloads"), dirs_exist_ok=True)
            for key, value in {**SETTINGS, "onboarding_completed": True}.items():
                kind = ["-bool", "YES"] if value is True else ["-int", str(value)] if isinstance(value, int) else ["-array", *value] if isinstance(value, list) else ["-string", value]
                sim("spawn", o.udid, "defaults", "write", domain, key, *kind)
            # A question the native app left open (notifications) would sit over the new app and keep its screen from
            # starting; a real update closes the old app first.
            sim("shutdown", o.udid)
            sim("boot", o.udid)
            sim("bootstatus", o.udid, timeout=400)
            time.sleep(20)
            before = {k: count(sql) for k, sql in COUNTS.items()}
            tables = {t: count(f"SELECT COUNT(*) FROM {t}") for t in TABLES}
            with sqlite3.connect(f"file:{db}?mode=ro", uri=True) as c:
                names = [r[0] for r in c.execute("SELECT name FROM categories")]
            if o.save_native and case == "update":
                os.makedirs(o.save_native, exist_ok=True)
                target = os.path.join(o.save_native, "tachiyomi.sqlite")
                if os.path.exists(target):
                    os.remove(target)
                with sqlite3.connect(db) as source, sqlite3.connect(target) as copy:
                    source.execute("PRAGMA wal_checkpoint(TRUNCATE)")
                    source.backup(copy)
                    copy.execute("PRAGMA journal_mode=DELETE")
            print("  native has", before, tables, flush=True)

            sim("install", o.udid, o.flutter)
            data = sim("get_app_container", o.udid, bundle, "data")
            support = os.path.join(data, "Library", "Application Support")
            db = os.path.join(support, "tachiyomi.sqlite")
            result = os.path.join(data, "Documents", "yorin-migration-dump.json")

            def run():
                if os.path.exists(result):
                    os.remove(result)
                # Dart does not see the environment `simctl launch` passes, so the app is asked with a file.
                open(os.path.join(os.path.dirname(result), "yorin-migration-dump.request"), "w").close()
                sim("launch", o.udid, bundle)
                wait("the app's dump", lambda: os.path.exists(result) and os.path.getsize(result) > 0, 900)
                time.sleep(1)
                return json.load(open(result))

            if case == "killed":
                pid = sim("launch", o.udid, bundle).split()[-1]
                backup = os.path.join(support, "pre-flutter-migration")
                end = time.time() + 60
                while not os.path.exists(backup) and time.time() < end:
                    time.sleep(0.005)
                subprocess.run(["kill", "-9", pid])
                print("  killed as the backup began; left:", os.listdir(backup) if os.path.exists(backup) else "nothing")
            got = run()
            if case == "twice":
                sim("terminate", o.udid, bundle, ok=False)
                got = run()

            bad = []
            eq = lambda name, a, b: a == b or bad.append(f"{name}: expected {b!r}, got {a!r}")
            for k, v in before.items():
                eq(k, got["library"].get(k), v)
            for k, v in tables.items():
                eq(f"table {k}", got["tables"].get(k), v)
            for n in names:
                if n not in got["library"]["categories"]:
                    bad.append(f"category missing: {n}")
            for k, v in SETTINGS.items():
                eq(f"setting {k}", got["settings"].get(f"yorin.{k}"), v)
            eq("reading lock PIN (length)", got["secureStorage"].get("habits_lock_pin"), 4)
            found = {(d["source"], d["manga"], c["name"]) for d in got["downloads"] for c in d["chapters"]}
            for chapter in ("Chapter 1", "Chapter 2"):
                if ("Demo Source (EN)", "Reading 1", chapter) not in found:
                    bad.append(f"download missing: {chapter}")
            if before["pins"] == 0:
                bad.append("nothing was pinned: pins were not tested")
            if before["favorites"] == 0:
                bad.append("the native app had no library: nothing was tested")
            issues = got["settings"].get("yorin.migration_issues")
            if issues and issues != "[]":
                bad.append(f"reported as not moved: {issues}")
            if o.out:
                os.makedirs(o.out, exist_ok=True)
                json.dump(got, open(os.path.join(o.out, f"ios-{case}.json"), "w"), indent=1, ensure_ascii=False)
                time.sleep(8)  # the first screen after the update, for the picture
                sim("io", o.udid, "screenshot", os.path.join(o.out, f"ios-{case}.png"), ok=False)
            print("\n".join(f"  FAIL {b}" for b in bad) or "  ok", f"({time.time() - start:.0f}s)", flush=True)
            failed |= bool(bad)
    if not o.keep:
        sim("uninstall", o.udid, bundle, ok=False)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
