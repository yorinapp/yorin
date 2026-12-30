// Scroll benchmark: the Library, Recents, a title's page and Browse (the demo source's listing) on a seeded in-memory
// library, the app's own settings and database left alone. For each screen it scrolls the main list down and back
// with real frames and prints, per screen, the frame build and raster times (FrameTiming: average, p90, p99, worst,
// frames over the 120 Hz and 60 Hz budgets) and the widgets rebuilt most while scrolling.
//
//   flutter test integration_test/perf_scroll_test.dart -d "Yorin Test" --dart-define=YORIN_DEMO_SOURCE=true
//
// On the simulator only debug builds run, so build times are JIT times (compare runs, not absolute values); raster
// times are the engine's own and show the cost of blurs, layers and image decodes. Look for the `perf:` lines.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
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
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/onboarding/onboarding_state.dart';
import 'package:yorin/features/onboarding/whats_new/release_notes.dart' show ReleaseNotes;
import 'package:yorin/features/settings/settings_keys.dart' show AppSettingKeys;
import 'package:yorin/sources/demo/demo_source.dart';

const _seedSource = 7770003;

/// `--dart-define=PERF_SHOTS=true` parks each screen for a screenshot after its measurement.
const _shots = bool.fromEnvironment('PERF_SHOTS');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('scroll benchmark', (tester) async {
    final db = YorinDatabase.openInMemory(await loadMigrationsFromAssets());
    final detailsId = (await tester.runAsync(() => _seed(db)))!;
    final settings = SettingsStore(MemorySettingsBackend());
    await settings.set(AppSettingKeys.onboardingCompleted, true);
    await settings.set(AppSettingKeys.whatsNewLastSeen, ReleaseNotes.latest.id);
    final result = (await tester.runAsync(() => bootstrap(settingsStore: settings, database: db)))!;
    final container = ProviderContainer(overrides: [
      ...result.overrides,
      launchFlagsProvider.overrideWithValue(const LaunchFlags(testing: true)),
      demoSourcesProvider.overrideWithValue([DemoSource(titleCount: 120, pageSize: 24)]),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const YorinApp()));
    // The launch intro and the first loads.
    await _settle(tester, const Duration(seconds: 6));

    final router = container.read(routerProvider);
    final reports = <String>[];
    Future<void> run(String name, String location, {Object? extra, bool push = false}) async {
      if (push) {
        unawaited(router.push(location, extra: extra));
      } else {
        router.go(location);
      }
      await _settle(tester, const Duration(seconds: 3));
      reports.add(await _measure(tester, name));
    }

    await run('library', Routes.library);
    await run('recents', Routes.recents);
    final manga = MangaRepository(db).byId(detailsId)!;
    await run('title page', Routes.manga(manga.source), extra: manga.sourceManga, push: true);
    await run('browse', Routes.browse);
    await run('browse listing', Routes.source(DemoSource.sourceId), push: true);
    for (final line in reports) {
      debugPrint(line);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}

/// Pumps real frames for [time] (the app has animations and loads that never "settle" for `pumpAndSettle`).
Future<void> _settle(WidgetTester tester, Duration time) async {
  final end = DateTime.now().add(time);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Scrolls the largest vertical list on screen to its end (at most 6000 points) and back, with real frames, and
/// returns a `perf:` report.
Future<String> _measure(WidgetTester tester, String name) async {
  final scrollable = _mainScrollable(tester);
  if (scrollable == null) {
    final found = [
      for (final e in find.byType(Scrollable).evaluate())
        if ((e as StatefulElement).state case final ScrollableState s when s.position.hasContentDimensions)
          '${s.axisDirection.name} ${s.position.maxScrollExtent.round()}',
    ];
    return 'perf: $name: no scrollable list found (${found.join(', ')})';
  }
  final position = scrollable.position;
  final timings = <ui.FrameTiming>[];
  void collect(List<ui.FrameTiming> list) => timings.addAll(list);
  final rebuilds = <String, int>{};
  // The rebuilds that started a subtree (no ancestor rebuilt in the same frame), named with their owners: these are
  // the setState and provider calls that scrolling sets off.
  final roots = <String, int>{};
  final frame = <Element>{};
  var frameStamp = -1;
  final previous = debugOnRebuildDirtyWidget;
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    final type = element.widget.runtimeType.toString();
    rebuilds[type] = (rebuilds[type] ?? 0) + 1;
    final stamp = SchedulerBinding.instance.currentFrameTimeStamp.inMicroseconds;
    if (stamp != frameStamp) {
      frameStamp = stamp;
      frame.clear();
    }
    var root = true;
    final owners = <String>[];
    element.visitAncestorElements((ancestor) {
      if (frame.contains(ancestor)) {
        root = false;
        return false;
      }
      final name = ancestor.widget.runtimeType.toString();
      if (owners.length < 4 && !name.startsWith('_') && name != 'Builder') owners.add(name);
      return true;
    });
    frame.add(element);
    if (root) {
      final key = '$type<${owners.join('<')}';
      roots[key] = (roots[key] ?? 0) + 1;
    }
  };
  SchedulerBinding.instance.addTimingsCallback(collect);
  final target = (position.minScrollExtent + 6000).clamp(position.minScrollExtent, position.maxScrollExtent);
  for (final to in [target, position.minScrollExtent]) {
    final done = position.animateTo(to, duration: const Duration(milliseconds: 2500), curve: Curves.linear);
    var finished = false;
    unawaited(done.whenComplete(() => finished = true));
    while (!finished) {
      await tester.pump(const Duration(milliseconds: 8));
    }
  }
  // Parked a little way down, with the scroll-edge glass showing, for a screenshot taken from outside
  // (`xcrun simctl io <device> screenshot` on the `perf-shot:` line).
  if (_shots) {
    await position.animateTo(position.minScrollExtent + 400, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    debugPrint('perf-shot: $name');
    await _settle(tester, const Duration(seconds: 3));
    await position.animateTo(position.minScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }
  // FrameTimings arrive in batches.
  await _settle(tester, const Duration(milliseconds: 1500));
  SchedulerBinding.instance.removeTimingsCallback(collect);
  debugOnRebuildDirtyWidget = previous;

  if (timings.isEmpty) return 'perf: $name: no frames';
  String stats(String label, Iterable<Duration> values) {
    final ms = values.map((d) => d.inMicroseconds / 1000).toList()..sort();
    double at(double p) => ms[((ms.length - 1) * p).round()];
    final average = ms.reduce((a, b) => a + b) / ms.length;
    final over8 = ms.where((v) => v > 8.3).length;
    final over16 = ms.where((v) => v > 16.7).length;
    return '$label avg ${average.toStringAsFixed(1)} p90 ${at(0.9).toStringAsFixed(1)} '
        'p99 ${at(0.99).toStringAsFixed(1)} max ${ms.last.toStringAsFixed(1)} >8ms $over8 >16ms $over16';
  }

  final top = rebuilds.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final total = rebuilds.values.fold(0, (a, b) => a + b);
  return 'perf: $name: ${timings.length} frames, scrolled ${position.maxScrollExtent.round()}pt max\n'
      'perf:   ${stats('build ', timings.map((t) => t.buildDuration))}\n'
      'perf:   ${stats('raster', timings.map((t) => t.rasterDuration))}\n'
      'perf:   rebuilds $total: ${top.take(12).map((e) => '${e.key} ${e.value}').join(', ')}\n'
      'perf:   rebuild roots: ${(roots.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(8).map((e) => '${e.key} ${e.value}').join(' | ')}';
}

/// The vertical scrollable with the largest viewport that is on screen and can scroll.
ScrollableState? _mainScrollable(WidgetTester tester) {
  ScrollableState? best;
  var bestArea = 0.0;
  for (final element in find.byType(Scrollable).hitTestable().evaluate()) {
    final state = (element as StatefulElement).state as ScrollableState;
    if (state.axisDirection != AxisDirection.down && state.axisDirection != AxisDirection.up) continue;
    if (!state.position.hasContentDimensions || state.position.maxScrollExtent <= 0) continue;
    final box = element.renderObject as RenderBox?;
    final area = box == null ? 0.0 : box.size.width * box.size.height;
    if (area > bestArea) {
      bestArea = area;
      best = state;
    }
  }
  return best;
}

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
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final base = HSVColor.fromAHSV(1, hue * 360, 0.55, 0.85).toColor();
  final end = HSVColor.fromAHSV(1, hue * 360, 0.8, 0.35).toColor();
  canvas.drawRect(ui.Offset.zero & size, ui.Paint()..shader = ui.Gradient.linear(ui.Offset.zero, ui.Offset(size.width, size.height), [base, end]));
  for (var i = 0; i < 40; i++) {
    canvas.drawCircle(
      ui.Offset((i * 97) % size.width, (i * 173) % size.height),
      20.0 + i % 30,
      ui.Paint()..color = HSVColor.fromAHSV(0.5, (hue * 360 + i * 9) % 360, 0.6, 0.9).toColor(),
    );
  }
  final paragraph = (ui.ParagraphBuilder(ui.ParagraphStyle(maxLines: 3))
        ..pushStyle(ui.TextStyle(color: const ui.Color(0xFFFFFFFF), fontSize: 64))
        ..addText(title))
      .build()
    ..layout(const ui.ParagraphConstraints(width: 540));
  canvas.drawParagraph(paragraph, const ui.Offset(30, 600));
  final image = await recorder.endRecording().toImage(size.width.toInt(), size.height.toInt());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}
