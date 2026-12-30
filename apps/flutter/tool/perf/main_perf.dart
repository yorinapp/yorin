// A self-running performance harness for a real device (profile build), for when `flutter drive` cannot reach the
// phone. It runs the real app on a seeded in-memory library and in-memory settings (the installed app's own library,
// settings and caches are never opened), drives it from code with real frames, and writes FrameTiming statistics per
// scenario to Documents/perf.txt.
//
//   flutter build ios --profile -t tool/perf/main_perf.dart --dart-define-from-file=dart_defines.local.json \
//     --dart-define=YORIN_DEMO_SOURCE=true
//   xcrun devicectl device install app --device <id> build/ios/iphoneos/Runner.app
//   xcrun devicectl device process launch --device <id> <bundle id>
//   xcrun devicectl device copy from --device <id> --domain-type appDataContainer --domain-identifier <bundle id> \
//     --source Documents/perf.txt --destination perf.txt
//
// Scenarios: scrolling Library, Recents, a title page and a Browse listing; pushing and popping Settings pages and a
// title page the first and the second time; the long-strip reader on large generated pages.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'dart:developer' show Timeline;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:yorin/app/app.dart';
import 'package:yorin/app/bootstrap.dart';
import 'package:yorin/app/router.dart';
import 'package:yorin/app/routes.dart';
import 'package:yorin/data/db/migration_assets.dart';
import 'package:yorin/data/db/repositories/category_repository.dart';
import 'package:yorin/data/db/repositories/chapter_repository.dart';
import 'package:yorin/data/db/repositories/history_repository.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/haptics.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/onboarding/onboarding_state.dart';
import 'package:yorin/features/onboarding/whats_new/release_notes.dart' show ReleaseNotes;
import 'package:yorin/features/reader/page_loader.dart' show pageDiskCacheProvider;
import 'package:yorin/features/reader/reader_args.dart';
import 'package:yorin/features/settings/settings_keys.dart' show AppSettingKeys;
import 'package:yorin/features/settings/settings_screen.dart';
import 'package:yorin/features/settings/settings_sections.dart';
import 'package:yorin/sources/demo/demo_source.dart';
import 'package:yorin/sources/manga_source.dart';

const _seedSource = 7770003;

/// Which scenarios run, comma separated (`--dart-define=PERF_ONLY=reader,settings`); all when empty.
const _only = String.fromEnvironment('PERF_ONLY');

/// `--dart-define=PERF_PROFILE=true`: per-widget build and per-render-object layout self times for each phase (the
/// timing itself slows frames down, so frame numbers of such a run are not comparable).
const _profile = bool.fromEnvironment('PERF_PROFILE');

bool _runs(String group) => _only.isEmpty || _only.split(',').contains(group);

final _report = StringBuffer();

/// `--dart-define=PERF_NO_SEMANTICS=true`: the platform's request to turn semantics on is not passed on.
const _semanticsBlocked = bool.fromEnvironment('PERF_NO_SEMANTICS');

File? _out;

void _log(String line) {
  debugPrint('perf: $line');
  _report.writeln(line);
  // As it goes, so a run that stops part way still says how far it got.
  _out?.writeAsStringSync('$line\n', mode: FileMode.append);
}

Future<void> main() async {
  YorinBinding.ensureInitialized();
  final clock = Stopwatch()..start();
  final platform = WidgetsBinding.instance.platformDispatcher;
  final startSemantics = platform.semanticsEnabled;
  final semanticsChanges = <String>[];
  final forward = platform.onSemanticsEnabledChanged;
  platform.onSemanticsEnabledChanged = () {
    semanticsChanges.add('${platform.semanticsEnabled} at ${clock.elapsedMilliseconds} ms');
    if (!_semanticsBlocked) forward?.call();
  };
  final docs = await getApplicationDocumentsDirectory();
  final out = File('${docs.path}/perf.txt');
  if (out.existsSync()) out.deleteSync();
  _out = out;
  final started = DateTime.now();
  _log('started $started');

  final db = YorinDatabase.openInMemory(await loadMigrationsFromAssets());
  final detailsId = await _seed(db);
  final reader = await _seedReader(db);
  final settings = SettingsStore(MemorySettingsBackend());
  await settings.set(AppSettingKeys.onboardingCompleted, true);
  await settings.set(AppSettingKeys.whatsNewLastSeen, ReleaseNotes.latest.id);
  await settings.set(SettingKeys.defaultReadingMode, 4);
  // ignore: invalid_use_of_visible_for_testing_member
  final result = await bootstrap(settingsStore: settings, database: db);
  final container = ProviderContainer(overrides: [
    ...result.overrides,
    launchFlagsProvider.overrideWithValue(const LaunchFlags(testing: true)),
    demoSourcesProvider.overrideWithValue([DemoSource(titleCount: 120, pageSize: 24), reader.source]),
    pageDiskCacheProvider.overrideWithValue(null),
  ]);
  runApp(UncontrolledProviderScope(container: container, child: const YorinApp()));
  SchedulerBinding.instance.addTimingsCallback(_collect);
  await _wait(6000);
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final dispatcher = WidgetsBinding.instance.platformDispatcher;
  final features = dispatcher.accessibilityFeatures;
  _log('semantics at start $startSemantics, changes $semanticsChanges, now ${dispatcher.semanticsEnabled} '
      '(binding ${SemanticsBinding.instance.semanticsEnabled}); accessibleNavigation ${features.accessibleNavigation} '
      'boldText ${features.boldText} reduceMotion ${features.reduceMotion} highContrast ${features.highContrast} '
      'invertColors ${features.invertColors} onOffSwitchLabels ${features.onOffSwitchLabels}');
  _log('view ${view.physicalSize.width}x${view.physicalSize.height} dpr ${view.devicePixelRatio} refresh ${view.display.refreshRate}');

  final router = container.read(routerProvider);
  try {
    if (_runs('scroll')) {
      router.go(Routes.library);
      await _wait(1500);
      await _scroll('scroll library');
      router.go(Routes.recents);
      await _wait(1500);
      await _scroll('scroll recents');
    }
    if (_runs('drag')) {
      router.go(Routes.library);
      await _wait(1500);
      await _dragVariants('drag library');
    }
    if (_runs('nav')) {
      router.go(Routes.library);
      await _wait(1000);
      final manga = MangaRepository(db).byId(detailsId)!;
      for (final pass in ['first', 'second']) {
        final below = _top(libraryNavigatorKey.currentState);
        await _phase('push title page ($pass)', () async {
          unawaited(router.push(Routes.manga(manga.source), extra: manga.sourceManga));
          await _wait(900);
        }, route: () => _newTop(libraryNavigatorKey.currentState, below));
        await _wait(800);
        if (pass == 'first') await _scroll('scroll title page');
        final page = _top(libraryNavigatorKey.currentState);
        await _phase('pop title page ($pass)', () async {
          router.pop();
          await _wait(900);
        }, route: () => page);
        await _wait(600);
      }
    }
    if (_runs('settings')) {
      router.go(Routes.settings);
      await _wait(1500);
      for (final section in [
        SettingsSection.appearance,
        SettingsSection.general,
        SettingsSection.library,
        SettingsSection.reader,
        SettingsSection.browse,
        SettingsSection.about,
      ]) {
        for (final pass in ['first', 'second']) {
          final element = _find((w) => w is SettingsScreen);
          if (element == null) {
            _log('settings screen not found');
            break;
          }
          final navigator = Navigator.of(element);
          final below = _top(navigator);
          await _phase('push settings ${section.name} ($pass)', () async {
            unawaited(openSettingsSection(element, element as WidgetRef, section));
            await _wait(900);
          }, route: () => _newTop(navigator, below));
          await _wait(500);
          final page = _top(navigator);
          await _phase('pop settings ${section.name} ($pass)', () async {
            navigator.pop();
            await _wait(900);
          }, route: () => page);
          await _wait(400);
        }
      }
      await _scroll('scroll settings');
    }
    if (_runs('browse')) {
      router.go(Routes.browse);
      await _wait(1500);
      await _phase('push browse listing', () async {
        unawaited(router.push(Routes.source(DemoSource.sourceId)));
        await _wait(900);
      });
      await _wait(2500);
      await _scroll('scroll browse listing');
      router.pop();
      await _wait(800);
    }
    if (_runs('reader')) {
      for (final chapter in [0, 1]) {
        final name = chapter == 0 ? 'webtoon 800x6000' : 'manga 1100x1600';
        final below = _top(rootNavigatorKey.currentState);
        await _phase('open reader ($name)', () async {
          unawaited(router.push(
            Routes.reader,
            extra: ReaderArgs(
              sourceId: reader.source.id,
              manga: reader.manga,
              chapters: reader.chapters,
              chapterIndex: chapter,
              mangaId: reader.mangaId,
            ),
          ));
          await _wait(1200);
        }, route: () => _newTop(rootNavigatorKey.currentState, below));
        await _wait(1500);
        await _scroll('reader $name slow', distance: 14000, speed: 1400);
        _imagesOnScreen();
        if (_runs('drag')) await _dragVariants('drag reader $name');
        await _scroll('reader $name fast', distance: 20000, speed: 4500, back: false);
        router.pop();
        await _wait(1200);
      }
    }
  } catch (error, stack) {
    _log('FAILED $error\n$stack');
  }
  _log('done in ${DateTime.now().difference(started).inSeconds}s');
  _out = null;
  await out.writeAsString(_report.toString());
  debugPrint('perf: written ${out.path}');
}

// Frame timings ---------------------------------------------------------------------------------------------------

List<ui.FrameTiming>? _current;

void _collect(List<ui.FrameTiming> timings) => _current?.addAll(timings);

Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

/// Runs [body] and reports the frames it drew.
Future<void> _phase(String name, Future<void> Function() body, {Route<dynamic>? Function()? route}) async {
  await _wait(300);
  final timings = _current = <ui.FrameTiming>[];
  final steps = <(int, double)>[];
  var tracking = route != null;
  Route<dynamic>? tracked;
  void frame(Duration stamp) {
    if (!tracking) return;
    tracked ??= route!();
    final animation = (tracked as ModalRoute<dynamic>?)?.animation;
    if (animation != null) steps.add((stamp.inMicroseconds, animation.value));
  }

  if (tracking) SchedulerBinding.instance.addPersistentFrameCallback(frame);
  if (_profile) {
    debugProfileBuildsEnabled = true;
    debugProfileLayoutsEnabled = true;
    debugProfilePaintsEnabled = true;
    FlutterTimeline.debugCollectionEnabled = true;
    FlutterTimeline.debugReset();
  }
  final watch = Stopwatch()..start();
  await body();
  watch.stop();
  tracking = false;
  AggregatedTimings? profiled;
  if (_profile) {
    profiled = FlutterTimeline.debugCollect();
    FlutterTimeline.debugCollectionEnabled = false;
    debugProfileBuildsEnabled = false;
    debugProfileLayoutsEnabled = false;
    debugProfilePaintsEnabled = false;
  }
  // FrameTimings arrive in batches (about once a second in profile builds).
  await _wait(1200);
  _current = null;
  _summary(name, timings, watch.elapsed);
  if (route != null) _transitionSteps(steps);
  if (profiled != null && timings.isNotEmpty) {
    final slowest = timings.reduce((a, b) => a.buildDuration >= b.buildDuration ? a : b);
    final from = slowest.timestampInMicroseconds(ui.FramePhase.buildStart);
    final to = slowest.timestampInMicroseconds(ui.FramePhase.buildFinish);
    _log('  slowest build frame ${slowest.buildDuration.inMicroseconds / 1000} ms:');
    _selfTimes(profiled, from: from.toDouble(), to: to.toDouble(), count: 25);
    _log('  whole phase:');
    _selfTimes(profiled, count: 10);
  }
}

/// How the route's animation moved frame by frame: vsyncs missed while it ran (from the last frame at its start
/// value to the first at its end value) and its first step.
void _transitionSteps(List<(int, double)> steps) {
  if (steps.length < 2) {
    _log('  transition: not seen (${steps.length} frames)');
    return;
  }
  final from = steps.first.$2 < 0.5 ? 0.0 : 1.0;
  final to = 1 - from;
  var start = 0;
  for (var i = 0; i < steps.length; i++) {
    if ((steps[i].$2 - from).abs() < 1e-6) start = i;
    if ((steps[i].$2 - from).abs() >= 1e-6) break;
  }
  var end = steps.length - 1;
  for (var i = start; i < steps.length; i++) {
    if ((steps[i].$2 - to).abs() < 1e-6) {
      end = i;
      break;
    }
  }
  var missed = 0;
  var worst = 0;
  for (var i = start + 1; i <= end; i++) {
    final gap = steps[i].$1 - steps[i - 1].$1;
    final lost = (gap / 8333).round() - 1;
    if (lost > 0) missed += lost;
    if (gap > worst) worst = gap;
  }
  final first = start + 1 < steps.length ? (steps[start + 1].$2 - from).abs() : 0;
  _log('  transition: ${end - start} frames over ${((steps[end].$1 - steps[start].$1) / 1000).round()} ms, missed vsyncs '
      '$missed, worst gap ${(worst / 1000).toStringAsFixed(1)} ms, first step ${(first * 100).toStringAsFixed(1)}%');
}

/// The route on top of [navigator] (without popping anything).
Route<dynamic>? _newTop(NavigatorState? navigator, Route<dynamic>? below) {
  final top = _top(navigator);
  return identical(top, below) ? null : top;
}

Route<dynamic>? _top(NavigatorState? navigator) {
  Route<dynamic>? top;
  navigator?.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}

/// The blocks with the most time of their own (their time minus the blocks nested in them), by name.
void _selfTimes(AggregatedTimings timings, {double? from, double? to, int count = 30}) {
  final blocks = [
    for (final b in timings.timedBlocks)
      if (from == null || (b.start >= from - 1000 && b.end <= to! + 1000)) b,
  ]..sort((a, b) => a.start != b.start ? a.start.compareTo(b.start) : b.end.compareTo(a.end));
  final self = <String, double>{};
  final counts = <String, int>{};
  final stack = <(TimedBlock, List<double>)>[];
  void close(double until) {
    while (stack.isNotEmpty && stack.last.$1.end <= until) {
      final (block, children) = stack.removeLast();
      final own = block.duration - children.fold(0.0, (a, b) => a + b);
      self[block.name] = (self[block.name] ?? 0) + own;
      counts[block.name] = (counts[block.name] ?? 0) + 1;
      if (stack.isNotEmpty) stack.last.$2.add(block.duration);
    }
  }

  for (final block in blocks) {
    close(block.start);
    stack.add((block, <double>[]));
  }
  close(double.infinity);
  final top = self.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final total = self.values.fold(0.0, (a, b) => a + b);
  _log('  profiled ${(total / 1000).toStringAsFixed(1)} ms in ${blocks.length} blocks; most self time:');
  for (final e in top.take(count)) {
    _log('    ${(e.value / 1000).toStringAsFixed(2)} ms  x${counts[e.key]}  ${e.key}');
  }
}

void _summary(String name, List<ui.FrameTiming> timings, Duration elapsed) {
  if (timings.isEmpty) {
    _log('$name: no frames');
    return;
  }
  String stats(String label, Iterable<Duration> values) {
    final ms = values.map((d) => d.inMicroseconds / 1000).toList()..sort();
    double at(double p) => ms[((ms.length - 1) * p).round()];
    final average = ms.reduce((a, b) => a + b) / ms.length;
    final over8 = ms.where((v) => v > 8.3).length;
    final over16 = ms.where((v) => v > 16.7).length;
    return '$label avg ${average.toStringAsFixed(1)} p90 ${at(0.9).toStringAsFixed(1)} p99 ${at(0.99).toStringAsFixed(1)} '
        'max ${ms.last.toStringAsFixed(1)} >8.3 $over8 >16.7 $over16';
  }

  // Missed vsyncs: the gap between frame starts beyond one 120 Hz interval.
  var missed = 0;
  for (var i = 1; i < timings.length; i++) {
    final gap = timings[i].timestampInMicroseconds(ui.FramePhase.vsyncStart) -
        timings[i - 1].timestampInMicroseconds(ui.FramePhase.vsyncStart);
    if (gap > 12500 && gap < 100000) missed += (gap / 8333).round() - 1;
  }
  final expected = elapsed.inMicroseconds / 8333;
  _log('$name: ${timings.length} frames in ${elapsed.inMilliseconds} ms (~${expected.round()} at 120 Hz), '
      'skipped vsyncs $missed');
  _log('  ${stats('build ', timings.map((t) => t.buildDuration))}');
  _log('  ${stats('raster', timings.map((t) => t.rasterDuration))}');
  _log('  ${stats('total ', timings.map((t) => t.totalSpan))}');
}

/// What the screen shows: images drawn (with their decoded sizes) and spinners.
void _imagesOnScreen() {
  final images = <String>[];
  var spinners = 0;
  void visit(RenderObject object) {
    if (object is RenderImage && object.image != null) images.add('${object.image!.width}x${object.image!.height}');
    object.visitChildren(visit);
  }

  final view = WidgetsBinding.instance.renderViews.first;
  view.visitChildren(visit);
  void count(Element element) {
    if (element.widget.runtimeType.toString() == 'CupertinoActivityIndicator') spinners++;
    element.visitChildElements(count);
  }

  WidgetsBinding.instance.rootElement?.visitChildElements(count);
  final sizes = <String, int>{};
  for (final size in images) {
    sizes[size] = (sizes[size] ?? 0) + 1;
  }
  _log('  images: ${images.length} ${sizes.entries.map((e) => '${e.key} x${e.value}').join(', ')}; $spinners spinners');
}

/// A finger dragging up at a steady speed, its touches arriving on a timer that is not in step with the display (as
/// the touch hardware's are not), with resampling off and on: how even the scroll steps are frame to frame.
Future<void> _dragVariants(String name) async {
  final gestures = GestureBinding.instance;
  final was = (gestures.resamplingEnabled, gestures.samplingOffset);
  for (final (label, on, offset) in [
    ('off', false, Duration.zero),
    ('on -16ms', true, const Duration(milliseconds: -16)),
    ('on -12ms', true, const Duration(milliseconds: -12)),
    ('off again', false, Duration.zero),
  ]) {
    gestures
      ..resamplingEnabled = on
      ..samplingOffset = on ? offset : was.$2;
    await _drag('$name resampling $label');
    await _wait(800);
  }
  gestures
    ..resamplingEnabled = was.$1
    ..samplingOffset = was.$2;
}

var _pointer = 9000;

Future<void> _drag(String name, {double speed = 900, int milliseconds = 1600}) async {
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  final scrollable = _mainScrollable();
  if (scrollable == null) {
    _log('$name: no scrollable');
    return;
  }
  final position = scrollable.position;
  final start = Offset(size.width / 2, size.height * 0.8);
  final pointer = ++_pointer;
  // Engine time (the clock of touch and frame time stamps), in microseconds.
  int now() => Timeline.now;
  final t0 = now();
  SchedulerBinding.instance.addPostFrameCallback((_) => _log(
      '  clock check: now - frame vsync = ${(now() - SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds) / 1000} ms'));
  SchedulerBinding.instance.scheduleFrame();
  Offset at(int t) => start - Offset(0, speed * (t - t0) / 1e6);
  final steps = <(int, double)>[];
  void frame(Duration _) => steps.add((SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds, position.pixels));
  var recording = true;
  void persistent(Duration stamp) {
    if (!recording) return;
    SchedulerBinding.instance.addPostFrameCallback(frame);
  }

  SchedulerBinding.instance.addPersistentFrameCallback(persistent);
  GestureBinding.instance.handlePointerEvent(PointerDownEvent(
    pointer: pointer,
    timeStamp: Duration(microseconds: t0),
    position: start,
    kind: PointerDeviceKind.touch,
  ));
  final done = Completer<void>();
  // A touch every 8.3 ms, stamped 3 ms before it is delivered (the hardware's own latency).
  Timer.periodic(const Duration(microseconds: 8333), (timer) {
    final t = now() - 3000;
    if (t - t0 > milliseconds * 1000) {
      timer.cancel();
      GestureBinding.instance.handlePointerEvent(PointerUpEvent(
        pointer: pointer,
        timeStamp: Duration(microseconds: t),
        position: at(t),
        kind: PointerDeviceKind.touch,
      ));
      done.complete();
      return;
    }
    GestureBinding.instance.handlePointerEvent(PointerMoveEvent(
      pointer: pointer,
      timeStamp: Duration(microseconds: t),
      position: at(t),
      delta: at(t) - at(t - 8333),
      kind: PointerDeviceKind.touch,
    ));
  });
  await _phase(name, () => done.future);
  recording = false;
  // Scroll steps between frames against the finger's steady speed, while the finger was down (past the first 150 ms,
  // when the drag starts).
  final usable = [
    for (final s in steps)
      if (s.$1 - t0 > 150000 && s.$1 - t0 < milliseconds * 1000) s,
  ];
  var uneven = 0;
  var zero = 0;
  final errors = <double>[];
  for (var i = 1; i < usable.length; i++) {
    final dt = usable[i].$1 - usable[i - 1].$1;
    final expected = speed * dt / 1e6;
    final moved = usable[i].$2 - usable[i - 1].$2;
    if (moved.abs() < 0.01) zero++;
    final error = (moved - expected).abs() / expected;
    errors.add(error);
    if (error > 0.3) uneven++;
  }
  errors.sort();
  final p90 = errors.isEmpty ? 0 : errors[((errors.length - 1) * 0.9).round()];
  _log('  steps ${usable.length}: uneven (>30% off the finger) $uneven, standing still $zero, p90 error '
      '${(p90 * 100).round()}%');
  // Let the fling run out and go back up.
  await _wait(1500);
  await position.animateTo(position.minScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
}

// Driving ---------------------------------------------------------------------------------------------------------

/// The first element (depth first) whose widget matches [test].
Element? _find(bool Function(Widget) test) {
  Element? found;
  void visit(Element element) {
    if (found != null) return;
    if (test(element.widget)) {
      found = element;
      return;
    }
    element.visitChildElements(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildElements(visit);
  return found;
}

/// The vertical scrollable under the middle of the screen with the largest viewport.
ScrollableState? _mainScrollable() {
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  final hit = HitTestResult();
  WidgetsBinding.instance.hitTestInView(hit, Offset(size.width / 2, size.height * 0.55), view.viewId);
  final targets = {for (final entry in hit.path) entry.target};
  ScrollableState? best;
  var bestArea = 0.0;
  void visit(Element element) {
    if (element is StatefulElement && element.state is ScrollableState) {
      final state = element.state as ScrollableState;
      final box = element.findRenderObject();
      if ((state.axisDirection == AxisDirection.down || state.axisDirection == AxisDirection.up) &&
          state.position.hasContentDimensions &&
          state.position.maxScrollExtent > 0 &&
          box is RenderBox &&
          targets.contains(box)) {
        final area = box.size.width * box.size.height;
        if (area > bestArea) {
          bestArea = area;
          best = state;
        }
      }
    }
    element.visitChildElements(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildElements(visit);
  return best;
}

/// Scrolls the main list [distance] points down at [speed] points a second, and back unless [back] is false.
Future<void> _scroll(String name, {double distance = 6000, double speed = 2400, bool back = true}) async {
  final scrollable = _mainScrollable();
  if (scrollable == null) {
    _log('$name: no scrollable list found');
    return;
  }
  final position = scrollable.position;
  await _phase(name, () async {
    final start = position.pixels;
    var target = math.min(start + distance, position.maxScrollExtent);
    // The reader's strip grows as pages arrive: keep going until the distance is covered.
    var travelled = 0.0;
    while (travelled < distance - 1) {
      target = math.min(position.pixels + distance - travelled, position.maxScrollExtent);
      final step = target - position.pixels;
      if (step < 1) break;
      await position.animateTo(target, duration: Duration(milliseconds: (step / speed * 1000).round()), curve: Curves.linear);
      travelled += step;
    }
    if (back) {
      final step = position.pixels - start;
      await position.animateTo(start, duration: Duration(milliseconds: (step / speed * 1000).round()), curve: Curves.linear);
    }
  });
  _log('  scrolled ${position.pixels.round()} of ${position.maxScrollExtent.round()}');
}

// Seeding ---------------------------------------------------------------------------------------------------------

/// 120 titles in four categories, each with a 600×900 cover on disk (as cached source covers are) and chapters; 80 of
/// them read recently (Recents); one with 400 chapters for the title page. Returns that title's id.
Future<int> _seed(YorinDatabase db) async {
  final dir = Directory('${(await getTemporaryDirectory()).path}/perf-covers')..createSync(recursive: true);
  final categories = CategoryRepository(db);
  final mangas = MangaRepository(db);
  final chapters = ChapterRepository(db);
  final history = HistoryRepository(db);
  final shelves = [for (final name in ['Reading', 'Plan to read', 'Completed', 'Webtoons']) categories.create(name)];
  final now = DateTime.now().millisecondsSinceEpoch;
  var detailsId = 0;
  for (var index = 0; index < 120; index++) {
    final file = File('${dir.path}/cover-$index.png');
    if (!file.existsSync()) await file.writeAsBytes(await _cover('Title $index', hue: (index % 12) / 12));
    final manga = mangas.networkToLocal(
      SourceManga(
        url: 'perf-seed/$index',
        title: 'Perf title $index with a longer name',
        author: 'Author $index',
        description: 'A seeded title for the performance harness. ' * 6,
        genres: const ['Action', 'Drama', 'Fantasy', 'Romance'],
        thumbnailUrl: Uri.file(file.path).toString(),
        initialized: true,
      ),
      _seedSource,
    );
    final id = manga.id!;
    final count = index == 0 ? 400 : 3 + index % 20;
    chapters.syncChapters([
      for (var c = 1; c <= count; c++)
        SourceChapter(
          url: 'perf-seed/$index/$c',
          name: 'Chapter $c',
          chapterNumber: c.toDouble(),
          dateUpload: now - (count - c) * 86400000,
          scanlator: 'Group ${c % 3}',
        ),
    ], manga);
    if (index < 80) {
      final stored = chapters.chaptersOf(id)..sort((a, b) => b.sourceOrder.compareTo(a.sourceOrder));
      final read = stored.take(3).toList();
      chapters.setRead([for (final c in read) c.id!], true);
      for (var r = 0; r < read.length; r++) {
        history.recordRead(read[r].id!, at: now - (index * 3 + r) * 3600000);
      }
    }
    mangas.setFavorite(id, true, categories: [shelves[index % shelves.length].id!]);
    if (index == 0) detailsId = id;
  }
  return detailsId;
}

Future<Uint8List> _cover(String title, {required double hue}) async {
  const size = ui.Size(600, 900);
  final image = await _drawPage(size, hue: hue, label: title);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}

/// A busy picture (gradient, circles, lines and text) so compressed files are as heavy to decode as real pages.
Future<ui.Image> _drawPage(ui.Size size, {required double hue, required String label}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final base = HSVColor.fromAHSV(1, hue * 360, 0.35, 0.95).toColor();
  final end = HSVColor.fromAHSV(1, (hue * 360 + 60) % 360, 0.7, 0.45).toColor();
  canvas.drawRect(ui.Offset.zero & size, ui.Paint()..shader = ui.Gradient.linear(ui.Offset.zero, ui.Offset(size.width, size.height), [base, end]));
  final random = math.Random((hue * 1000).round() + size.height.round());
  final count = (size.width * size.height / 6000).round();
  for (var i = 0; i < count; i++) {
    final paint = ui.Paint()
      ..color = HSVColor.fromAHSV(0.6, random.nextDouble() * 360, 0.6, random.nextDouble()).toColor()
      ..strokeWidth = 1 + random.nextDouble() * 3
      ..style = i.isEven ? ui.PaintingStyle.fill : ui.PaintingStyle.stroke;
    final at = ui.Offset(random.nextDouble() * size.width, random.nextDouble() * size.height);
    if (i % 3 == 0) {
      canvas.drawLine(at, at + ui.Offset(random.nextDouble() * 200 - 100, random.nextDouble() * 200 - 100), paint);
    } else {
      canvas.drawCircle(at, 4 + random.nextDouble() * 40, paint);
    }
  }
  for (var y = 80.0; y < size.height; y += 600) {
    final paragraph = (ui.ParagraphBuilder(ui.ParagraphStyle(maxLines: 3))
          ..pushStyle(ui.TextStyle(color: const ui.Color(0xFFFFFFFF), fontSize: 56))
          ..addText('$label · $y'))
        .build()
      ..layout(ui.ParagraphConstraints(width: size.width - 60));
    canvas.drawParagraph(paragraph, ui.Offset(30, y));
  }
  return recorder.endRecording().toImage(size.width.toInt(), size.height.toInt());
}

/// A source whose pages are large JPEG files in the temp directory, served as `file:` URLs.
class _PerfSource implements MangaSource {
  _PerfSource(this._pages);

  final Map<String, List<String>> _pages;

  @override
  int get id => 7770200;
  @override
  String get name => 'Perf';
  @override
  String get lang => 'en';
  @override
  SourceKind get kind => SourceKind.demo;
  @override
  bool get supportsLatest => false;
  @override
  Map<String, String> get headers => const {};
  @override
  Future<MangasPage> popular(int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<MangasPage> latest(int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<MangasPage> search(String query, int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<SourceManga> details(SourceManga manga) async => manga;
  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) async => [
        for (final url in _pages.keys) SourceChapter(url: url, name: url, chapterNumber: 1),
      ];
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) async => [
        for (final (i, file) in _pages[chapter.url]!.indexed) ReaderPage(index: i, url: '${chapter.url}/$i', imageUrl: file),
      ];
  @override
  Future<String> imageUrl(ReaderPage page) async => page.imageUrl!;
}

typedef _ReaderSeed = ({_PerfSource source, SourceManga manga, List<SourceChapter> chapters, int mangaId});

/// Two chapters: 30 tall strip pages (800 wide, 6000 and 3000 high) and 30 manga pages (1100×1600), each page its own
/// file (so each is fetched and decoded on its own, as real pages are).
Future<_ReaderSeed> _seedReader(YorinDatabase db) async {
  final dir = Directory('${(await getTemporaryDirectory()).path}/perf-pages')..createSync(recursive: true);
  Future<List<String>> chapter(String name, List<ui.Size> sizes) async {
    final files = <String>[];
    for (final (i, size) in sizes.indexed) {
      final file = File('${dir.path}/$name-$i.jpg');
      if (!file.existsSync()) {
        // Four distinct pictures per size, copied, so seeding stays quick.
        final template = File('${dir.path}/$name-template-${i % 4}-${size.width.round()}x${size.height.round()}.jpg');
        if (!template.existsSync()) {
          final image = await _drawPage(size, hue: (i % 4) / 4, label: '$name ${i % 4}');
          final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
          final width = image.width;
          final height = image.height;
          image.dispose();
          final jpeg = await Isolate.run(() => img.encodeJpg(
                img.Image.fromBytes(width: width, height: height, bytes: rgba.buffer, numChannels: 4),
                quality: 85,
              ));
          await template.writeAsBytes(jpeg);
        }
        await template.copy(file.path);
      }
      files.add(Uri.file(file.path).toString());
    }
    return files;
  }

  final webtoon = await chapter('strip', [for (var i = 0; i < 30; i++) ui.Size(800, i.isEven ? 6000 : 3000)]);
  final manga = await chapter('manga', [for (var i = 0; i < 30; i++) const ui.Size(1100, 1600)]);
  final source = _PerfSource({'perf/strip': webtoon, 'perf/manga': manga});
  const sourceManga = SourceManga(url: 'perf/reader', title: 'Perf reader title', initialized: true);
  final record = MangaRepository(db).networkToLocal(sourceManga, source.id);
  final chapters = [
    const SourceChapter(url: 'perf/strip', name: 'Strip chapter', chapterNumber: 2),
    const SourceChapter(url: 'perf/manga', name: 'Manga chapter', chapterNumber: 1),
  ];
  ChapterRepository(db).syncChapters(chapters, record);
  return (source: source, manga: sourceManga, chapters: chapters, mangaId: record.id!);
}
