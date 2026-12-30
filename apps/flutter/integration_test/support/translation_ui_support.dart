// Shared by the translation UI flows: boots the real app on an in-memory database and settings, a fake engine that
// "translates" from a dictionary (optionally slow or failing), and `shot`, which parks the app so the host can take a
// real screenshot of the device (`SHOT <name>` in the log; platform views such as the book reader's web view only
// show in a device screenshot).

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/app.dart';
import 'package:yorin/app/bootstrap.dart';
import 'package:yorin/data/db/migration_assets.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/domain/translation/batch.dart';
import 'package:yorin/features/onboarding/onboarding_state.dart';
import 'package:yorin/features/onboarding/whats_new/release_notes.dart' show ReleaseNotes;
import 'package:yorin/features/settings/settings_keys.dart' show AppSettingKeys;

class BootedApp {
  BootedApp(this.container, this.settings);
  final ProviderContainer container;
  final SettingsStore settings;
}

Future<BootedApp> bootApp(
  WidgetTester tester, {
  List<Override> overrides = const [],
  Future<void> Function(SettingsStore settings)? prepare,
}) async {
  final db = YorinDatabase.openInMemory(await loadMigrationsFromAssets());
  final settings = SettingsStore(MemorySettingsBackend());
  await settings.set(AppSettingKeys.onboardingCompleted, true);
  await settings.set(AppSettingKeys.whatsNewLastSeen, ReleaseNotes.latest.id);
  if (prepare != null) await prepare(settings);
  final result = (await tester.runAsync(() => bootstrap(settingsStore: settings, database: db)))!;
  final container = ProviderContainer(overrides: [
    ...result.overrides,
    launchFlagsProvider.overrideWithValue(const LaunchFlags(testing: true)),
    ...overrides,
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const YorinApp()));
  await pumpFor(tester, const Duration(seconds: 4));
  return BootedApp(container, settings);
}

/// Real frames for [time].
Future<void> pumpFor(WidgetTester tester, Duration time) async {
  final end = DateTime.now().add(time);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
  }
}

/// Pumps until [test] holds or [timeout] passes.
Future<bool> pumpUntil(WidgetTester tester, bool Function() test, {Duration timeout = const Duration(seconds: 60)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (test()) return true;
    await pumpFor(tester, const Duration(milliseconds: 200));
  }
  return test();
}

/// Tells the host to screenshot the device now, and keeps drawing while it does.
Future<void> shot(WidgetTester tester, String name) async {
  await pumpFor(tester, const Duration(milliseconds: 600));
  debugPrintSynchronously('SHOT $name');
  await pumpFor(tester, const Duration(milliseconds: 3500));
}

Future<void> tapText(WidgetTester tester, String text, {int index = 0}) async {
  final finder = find.text(text);
  expect(finder, findsWidgets, reason: 'no "$text" on screen');
  await tester.tap(finder.at(index));
  await pumpFor(tester, const Duration(milliseconds: 700));
}

/// "Translates" by looking text up in [dictionary] (by substring), else "[XX] text". [delay] makes every request slow;
/// [failAfter] makes requests after that many calls fail with a rate limit.
class DictEngine extends TranslationEngine {
  DictEngine({this.dictionary = const {}, this.delay = Duration.zero, this.failAfter, this.maxSegments = 50});

  final Map<String, String> dictionary;
  Duration delay;
  int? failAfter;
  final int maxSegments;
  int calls = 0;

  @override
  String get engineId => 'demo';
  @override
  String get model => '';
  @override
  TranslationBatchOptions get batchOptions =>
      TranslationBatchOptions(maxChars: 4000, maxSegments: maxSegments, contextLines: 0, separatorCost: 0);
  @override
  int get concurrency => 1;

  @override
  Future<List<String>> translate(TranslationRequest r) async {
    calls++;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    final limit = failAfter;
    if (limit != null && calls > limit) {
      throw const TranslationException(TranslationErrorKind.rateLimited, 'The service asked to slow down');
    }
    return [
      for (final t in r.texts)
        dictionary.entries.where((e) => t.contains(e.key)).map((e) => e.value).firstOrNull ?? '[XX] $t',
    ];
  }
}

