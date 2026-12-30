import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/translation/device_model_store.dart';
import 'package:yorin/data/translation/translation_llama.dart';
import 'package:yorin/domain/translation/device_models.dart';
import 'package:yorin/data/translation/translation_ondevice.dart';
import 'package:yorin/data/translation/translation_settings.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/translation/translate_sheet.dart';
import 'package:yorin/features/translation/translation_key_screen.dart';
import 'package:yorin/features/translation/translation_keys_screen.dart';
import 'package:yorin/features/translation/translation_manga_screen.dart';
import 'package:yorin/features/translation/translation_ondevice_screen.dart';
import 'package:yorin/features/translation/translation_service.dart';
import 'package:yorin/features/translation/translation_settings_screen.dart';
import 'package:yorin/features/translation/translation_ui.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart';
import 'package:yorin/l10n/l10n.dart';

/// A store where [downloaded] models are on the device, recording deletes.
class _FakeModelStore extends DeviceModelStore {
  _FakeModelStore(this.downloadedIds) : super(directory: Future.value(Directory.systemTemp.createTempSync('models')));

  final Set<String> downloadedIds;
  final deleted = <String>[];

  @override
  ModelState stateOf(String id) => downloadedIds.contains(id) ? const ModelDownloaded() : const ModelNotDownloaded();

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
    downloadedIds.remove(id);
    notifyListeners();
  }
}

class _NoRuntime implements LocalModelRuntime {
  @override
  Future<String> chat(
    DeviceModel model,
    String path,
    List<(String, String)> turns, {
    required int maxTokens,
    bool Function()? isCancelled,
  }) async => '';
  @override
  Future<void> unload() async {}
}

class _FakeBackend implements OnDeviceBackend {
  final downloaded = <String>{'ja'};
  @override
  Future<bool> isDownloaded(String bcp) async => downloaded.contains(bcp);
  @override
  Future<bool> download(String bcp) async => downloaded.add(bcp);
  @override
  Future<bool> delete(String bcp) async => downloaded.remove(bcp);
  @override
  Future<String?> detect(String sample) async => null;
  @override
  Future<String> translate(String text, String sourceBcp, String targetBcp) async => text;
}

Future<SettingsStore> _pump(
  WidgetTester tester,
  Widget home, {
  Map<String, String> keys = const {'anthropic': '1234'},
  _FakeBackend? backend,
  DeviceModelStore? models,
}) async {
  tester.view.physicalSize = const Size(430, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = SettingsStore(MemorySettingsBackend());
  final palette = AppTheme.tachiyomi.palette(dark: false);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(store)),
        translationKeysShownProvider.overrideWith((ref) async => keys),
        translationCacheSizeProvider.overrideWith((ref) async => 84 * 1024 * 1024),
        onDeviceBackendProvider.overrideWithValue(backend ?? _FakeBackend()),
        if (models != null) deviceModelStoreProvider.overrideWithValue(models),
        if (models != null) localModelRuntimeProvider.overrideWithValue(_NoRuntime()),
      ],
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: false),
          localizationsDelegates: l10nDelegates,
          supportedLocales: l10nLocales,
          home: home,
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
  return store;
}

void main() {
  testWidgets('Settings › Translation: target and engine, what to translate, engines and storage', (tester) async {
    final store = await _pump(tester, const TranslationSettingsScreen());
    for (final text in [
      'Translate into',
      'Online',
      'Free, with Google. Only the text you translate is sent.',
      'What to translate',
      'Subtitles',
      'Books',
      'Manga & comics',
      'Engines',
      'My AI keys',
      '1 added',
      'Storage',
      'Clear translations',
      'Nothing is translated until you ask, from the player, a book or a page.',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    await tester.tap(find.text('My AI key'));
    await tester.pump();
    expect(store.get(TranslationKeys.mode), 'key');
    expect(find.text('Uses your own key. Billed by your provider.'), findsOneWidget);
    await tester.tap(find.text('Manga & comics'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(find.byType(TranslationMangaScreen), findsOneWidget);
  });

  testWidgets('My AI keys: the added key first, the others with Add', (tester) async {
    await _pump(tester, const TranslationKeysScreen());
    expect(find.text('Added'), findsWidgets);
    expect(find.text('Claude'), findsOneWidget);
    expect(find.text('Add a key'), findsOneWidget);
    expect(find.text('Gemini'), findsOneWidget);
    expect(find.text('Google · has a free tier'), findsOneWidget);
    expect(find.text('Add'), findsWidgets);
    // Claude is above the Add section.
    expect(tester.getTopLeft(find.text('Claude')).dy, lessThan(tester.getTopLeft(find.text('Add a key')).dy));
  });

  testWidgets('Manga & comics: font tiles, size, capitals, colours and reading write their settings', (tester) async {
    final store = await _pump(tester, const TranslationMangaScreen());
    for (final text in ['Comic', 'Clean', 'Narrow', 'Serif', 'Size', 'Capitals', 'Colours', 'Accuracy', 'Best', 'Faster']) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(find.text('Like the original'), findsNWidgets(2));
    expect(find.text('Match the page'), findsOneWidget);
    await tester.tap(find.text('Serif'));
    await tester.pump();
    expect(store.get(TranslationKeys.mangaFont), 'serif');
    await tester.tap(find.text('Faster'));
    await tester.pump();
    expect(store.get(TranslationKeys.mangaOcr), 'fast');
    // Skip text it isn't sure about: off letters everything.
    await tester.tap(find.byType(SettingsSwitch).first);
    await tester.pump();
    expect(store.get(TranslationKeys.mangaMinConfidence), 0);
  });

  testWidgets('the reader sheet has a Lettering row and This page / Whole chapter', (tester) async {
    TranslateChoice? choice;
    await _pump(
      tester,
      Builder(
        builder: (context) => CupertinoButton(
          onPressed: () async => choice = await showTranslateSheet(context, title: 'Translate', manga: true),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(find.text('Lettering'), findsOneWidget);
    expect(find.text('Comic · like the original · page colours'), findsOneWidget);
    expect(find.text('This page'), findsOneWidget);
    await tester.tap(find.text('Whole chapter'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(choice?.chapter, isTrue);
  });

  testWidgets('On device: downloaded languages first with a check, Download for the others', (tester) async {
    final backend = _FakeBackend();
    await _pump(tester, const TranslationOnDeviceScreen(), backend: backend);
    expect(find.text('Japanese'), findsOneWidget);
    expect(find.textContaining('Downloaded'), findsWidgets);
    expect(tester.getTopLeft(find.text('Japanese')).dy, lessThan(tester.getTopLeft(find.text('Arabic')).dy));
    expect(find.text('Download'), findsWidgets);
    expect(onDeviceLanguages.where((l) => l.code == 'sr-Latn'), isEmpty, reason: 'one row per model');
  });

  testWidgets('My AI keys: the logo credit is the list footer, under the Add section', (tester) async {
    await _pump(tester, const TranslationKeysScreen());
    final credit = find.byKey(const ValueKey('translation.keys.credit'));
    expect(credit, findsOneWidget);
    expect(find.text('Provider logos from Simple Icons, CC0; trademarks belong to their owners.'), findsOneWidget);
    expect(tester.getTopLeft(credit).dy, greaterThan(tester.getTopLeft(find.text('Gemini')).dy));
  });

  testWidgets('On device: a downloaded AI model has a delete button that asks first, naming the space freed', (tester) async {
    final model = deviceModels.first;
    final store = _FakeModelStore({model.id});
    await _pump(
      tester,
      CupertinoPageScaffold(
        child: ListView(children: [DeviceModelsGroup(support: const DeviceModelSupport(available: true, memoryMB: 64 * 1024, physical: true))]),
      ),
      models: store,
    );
    final delete = find.byKey(ValueKey('translation.model.${model.id}.delete'));
    expect(delete, findsOneWidget);
    // Only downloaded models get one.
    expect(find.byIcon(CupertinoIcons.trash), findsOneWidget);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Delete this model?'), findsOneWidget);
    expect(find.textContaining('This frees ${translationSizeText(model.bytes)}'), findsOneWidget);
    // Cancel keeps it.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.deleted, isEmpty);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete ${model.name}'));
    await tester.pumpAndSettle();
    expect(store.deleted, [model.id]);
    expect(find.byKey(ValueKey('translation.model.${model.id}.delete')), findsNothing);
  });
}
