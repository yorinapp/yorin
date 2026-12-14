# iOS extension runtime

The Java runtime behind Extensions on iPhone (beta), `docs/ios-on-device-extensions.md`: OpenJDK's mobile port
with the Zero interpreter (iOS allows no generated code), as static libraries the app links, plus the java.home
the app ships or downloads. Licence: GPLv2 with the Classpath Exception.

```
tools/ios-runtime/build.sh simulator <work dir>   # or device; through yorin-build-slot, ios lane; about an hour
```

- Sources are pinned: openjdk/mobile at `JDK_COMMIT`, libffi 3.5.2 and Gluon's support zip (CUPS headers only)
  by SHA-256. `openjdk-ios-zero.patch` makes two fixes the port needs on iOS: executable memory is never asked
  for, and the Apple-AArch64 W^X hooks the shared code calls exist (as no-ops) for Zero.
- `home/lib/modules` is a jimage made with a jlink from the same commit: the script builds a small host JDK (only
  java.base and jdk.jlink) once, packs the iOS classes into jmods for `ios-aarch64`, and jlinks them with 16
  locales. The jimage is left uncompressed: compressed, the interpreter spends 5-10x longer starting and loading
  classes; the download is gzip-compressed instead.
- The VM is built without JVMTI, JFR, management, services, CDS, DTrace, vm-structs and every collector but
  Serial, with `opt-size`.
- On iOS the VM takes `<executable dir>/lib` as java.home, so the app puts the `home/` output at `Yorin.app/lib`
  (or points it at the downloaded copy; see the plan).

## Measured on the Simulator (M-series Mac)

| | |
| --- | --- |
| Linked into an app, every JDK native kept, stripped | 3.2 MB (about 1.2 MB compressed) |
| java.home from `build.sh` (`lib/modules` + tzdb, cacerts, conf) | 33 MB; 10.7 MB gzip-compressed (the download) |
| Start, files cached (JNI_CreateJavaVM) | 0.1–0.45 s (was 1.2–1.5 s with loose class files) |
| First start, 20 s after the Simulator boots | 0.26–0.85 s VM, 1.1–2.0 s to the end of the test (was 6–18 s) |
| Same, with a zip-compressed jimage (15 MB) | 0.45–1.2 s VM, but parsing 1–1.5 s instead of 0.15 s |
| Parse 2,000 HTML items with regex | 140–190 ms |

`Check.java` confirms what extensions lean on: MD5/SHA-256, time zones, Japanese dates, Shift_JIS, EUC-KR, GBK,
java.util.logging and `sun.misc.Unsafe`. CDS is still off: the VM starts in a few hundred ms without it, and the
archive would add megabytes. Next: a real iPhone (cold start, memory under load) via `tools/ios-dev-device.sh`.

`probe-launch.c`, `Hello.java` and `Check.java` are the spike's test: link `probe-launch.c` against `out-<target>/static`, put
it next to `lib/` (= `home/`) and run it with `xcrun simctl spawn <udid> <dir>/launcher <dir>/app [Check]` (`SIMCTL_CHILD_LANG=en_US.UTF-8` for
readable non-ASCII output).
