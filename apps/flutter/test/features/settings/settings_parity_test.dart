import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/widgets/palette_extras.dart';
import 'package:yorin/features/settings/about_screen.dart';
import 'package:yorin/features/settings/contributors/contributors.dart';
import 'package:yorin/features/settings/contributors/contributors_screen.dart';
import 'package:yorin/features/settings/discord/discord_settings.dart';
import 'package:yorin/features/settings/settings_counts.dart';
import 'package:yorin/features/settings/settings_providers.dart';
import 'package:yorin/features/settings/settings_screen.dart';
import 'package:yorin/features/settings/settings_sections.dart';
import 'package:yorin/features/settings/watching_player_section.dart';
import 'package:yorin/features/settings/advanced_settings_screen.dart';
import 'package:yorin/features/settings/library_sections.dart';
import 'package:yorin/features/habits/reading_habits_settings.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart';
import 'package:yorin/player/player_settings.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart';

class _Harness extends ConsumerWidget {
  const _Harness(this.home);
  final Widget home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(themeSettingsProvider);
    final palette = settings.theme.palette(dark: false, amoled: false);
    return YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: home),
    );
  }
}

/// No network and no cache: the bundled list only, or [fetched] as the public file.
class _FakeSource extends ContributorsSource {
  const _FakeSource({this.bundledText, this.fetched});
  final String? bundledText;
  final String? fetched;

  @override
  Future<String?> cached() async => null;
  @override
  Future<String?> bundled() async => bundledText;
  @override
  Future<String?> fetch() async => fetched;
  @override
  Future<void> save(String text) async {}
}

const _people = '''
{"version": 1, "contributors": [
  {"id": "a", "name": "Ada", "handle": "@ada", "platform": "github", "url": "https://github.com/ada", "since": "2026-01-01",
   "contributions": [{"text": "Fixed the reader", "kind": "code"}]},
  {"id": "b", "name": "Least Magician", "handle": "u/least", "platform": "reddit", "url": "https://reddit.com/u/least",
   "since": "2026-12-15", "contributions": [{"text": "Suggested Discord Rich Presence", "kind": "idea", "feature": "discord-presence"}]}
]}''';

Future<SettingsStore> _pump(
  WidgetTester tester,
  Widget home, {
  List<Override> overrides = const [],
  ContributorsSource source = const _FakeSource(bundledText: _people),
}) async {
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = SettingsStore(MemorySettingsBackend());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(store)),
        contributorsSourceProvider.overrideWithValue(source),
        ...overrides,
      ],
      child: _Harness(home),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

Future<void> _revealSearch(WidgetTester tester) async {
  await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
  await tester.pumpAndSettle();
}

/// The Settings search field (`.searchable`'s glass capsule).
Finder get _search => find.byKey(const ValueKey('settings.search'));

void main() {
  group('Settings root (iOS SettingsView)', () {
    testWidgets('the account card keeps a gap under the search field (maintainer report #8)', (tester) async {
      await _pump(tester, const SettingsScreen());
      await _revealSearch(tester);
      final field = tester.getRect(_search);
      final card = tester.getRect(find.ancestor(of: find.text('Yorin account'), matching: find.byType(SettingsCard)).first);
      // iOS 26 `.searchable` in the drawer: a 44-pt flat grey capsule (tertiarySystemFill, so it stands apart from
      // the white card), 10.5 pt above the first card (measured on the iPhone).
      expect(field.height, 44);
      expect(card.top - field.bottom, closeTo(10.5, 0.01));
      final fill = tester.widget<DecoratedBox>(
        find.ancestor(of: find.byType(CupertinoTextField), matching: find.byType(DecoratedBox)).first,
      );
      expect((fill.decoration as ShapeDecoration).color!.toARGB32(), CupertinoColors.tertiarySystemFill.color.toARGB32());
      final text = tester.widget<CupertinoTextField>(find.descendant(of: _search, matching: find.byType(CupertinoTextField)));
      expect(text.style?.fontSize, 17);
      expect(text.placeholderStyle?.fontSize, 17);
    });

    testWidgets('focusing the search hides the large title and puts the field at the top', (tester) async {
      await _pump(tester, const SettingsScreen());
      await _revealSearch(tester);
      expect(find.text('Settings'), findsWidgets);
      await tester.tap(_search);
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsNothing);
      expect(tester.getTopLeft(_search).dy, 0);
      final focus = tester.widget<CupertinoTextField>(find.descendant(of: _search, matching: find.byType(CupertinoTextField)));
      expect(focus.focusNode!.hasFocus, isTrue, reason: 'the field keeps its focus as it moves into the bar');
    });

    testWidgets('no results are centred, with curly quotes', (tester) async {
      await _pump(tester, const SettingsScreen());
      await _revealSearch(tester);
      await tester.enterText(_search, 'zzz');
      await tester.pumpAndSettle();
      final title = find.text('No Results for \u201Czzz\u201D');
      expect(title, findsOneWidget);
      final y = tester.getCenter(title).dy;
      expect(y, greaterThan(800), reason: 'centred on the 2600-pt screen, not at the top');
    });

    testWidgets("the search field's Cancel clears the query and brings the full list back", (tester) async {
      await _pump(tester, const SettingsScreen());
      await _revealSearch(tester);
      final semantics = tester.ensureSemantics();
      await tester.tap(_search);
      await tester.enterText(_search, 'pure black');
      await tester.pumpAndSettle();
      expect(find.text('Pure black dark mode'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Pure black dark mode'), findsNothing);
      expect(find.text('Incognito mode'), findsOneWidget);
      expect(find.bySemanticsLabel('Cancel'), findsNothing);
      semantics.dispose();
    });

    testWidgets('without the Discord Social SDK the Discord row and its search terms are hidden', (tester) async {
      expect(SettingsSection.shownGroups(discordAvailable: false)[2], [
        SettingsSection.tracking,
        SettingsSection.sync,
        SettingsSection.backup,
      ]);
      expect(searchSettings('rich presence'), isEmpty);
      await _pump(tester, const SettingsScreen());
      expect(find.text('Tracking'), findsOneWidget);
      expect(find.text('Discord'), findsNothing);
    });

    testWidgets('Discord sits between Tracking and Sync and opens its page', (tester) async {
      expect(SettingsSection.shownGroups(discordAvailable: true)[2], [
        SettingsSection.tracking,
        SettingsSection.discord,
        SettingsSection.sync,
        SettingsSection.backup,
      ]);
      expect(searchSettings('rich presence', discordAvailable: true).single.section, SettingsSection.discord);
      await _pump(
        tester,
        const SettingsScreen(),
        overrides: [discordLinkProvider.overrideWithValue(const DiscordSignedOut())],
      );
      final tracking = tester.getTopLeft(find.text('Tracking')).dy;
      final discord = tester.getTopLeft(find.text('Discord')).dy;
      final sync = tester.getTopLeft(find.text('Sync')).dy;
      expect(tracking < discord && discord < sync, isTrue);
      await tester.tap(find.text('Discord'));
      await tester.pumpAndSettle();
      expect(find.byType(DiscordSettingsScreen), findsOneWidget);
    });

    testWidgets('Download manager shows the queue count, and Reading habits its value', (tester) async {
      await _pump(tester, const SettingsScreen(), overrides: [settingsDownloadQueueCountProvider.overrideWithValue(3)]);
      expect(find.text('3'), findsOneWidget);
      // Habits are off by default: "Off", as iOS `HabitsSettingsRowLabel`.
      final habits = tester.getTopLeft(find.text('Reading habits')).dy;
      expect((tester.getTopLeft(find.text('Off')).dy - habits).abs(), lessThan(4));
    });
  });

  group('Settings › Discord', () {
    testWidgets('a build without the Social SDK says so, and shows nothing else', (tester) async {
      await _pump(tester, const DiscordSettingsScreen());
      expect(find.text('Not in this build'), findsOneWidget);
      expect(
        find.text('This build of Yorin was made without the Discord Social SDK, so Discord status is off.'),
        findsOneWidget,
      );
      expect(find.text('Show on Discord'), findsNothing);
      expect(find.text('Privacy'), findsNothing);
    });

    testWidgets('linked: Disconnect, the switches, and the credit under Share', (tester) async {
      final store = await _pump(
        tester,
        const DiscordSettingsScreen(),
        overrides: [discordLinkProvider.overrideWithValue(const DiscordLinked('ada'))],
      );
      expect(find.text('Connected as ada'), findsOneWidget);
      expect(find.text('Disconnect'), findsOneWidget);
      for (final title in ['Show on Discord', 'Show titles', 'Show covers', 'View on AniList button', 'Hide 18+ titles', 'Anime and video', 'Manga', 'Books']) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      final credit = find.text('Suggested by Least Magician', findRichText: true);
      expect(credit, findsOneWidget);
      // The footer's VStack (spacing 6): the credit 6 pt under the footer text, not over its last line.
      final footer = tester.getRect(find.text('Reading stops showing when you leave Yorin. Paused video clears after 10 minutes.'));
      expect(tester.getTopLeft(credit).dy - footer.bottom, closeTo(6, 0.01));
      // Off by default: the privacy switches wait for "Show on Discord".
      expect(store.get(DiscordKeys.enabled), isFalse);
      await tester.tap(find.byType(SettingsSwitch).first);
      await tester.pumpAndSettle();
      expect(store.get(DiscordKeys.enabled), isTrue);
    });

    testWidgets('signed out: Connect Discord, and Show on Discord stays off', (tester) async {
      await _pump(tester, const DiscordSettingsScreen(), overrides: [discordLinkProvider.overrideWithValue(const DiscordSignedOut())]);
      expect(find.text('Connect Discord'), findsOneWidget);
      expect(find.text('Connect Discord first.'), findsOneWidget);
      final first = tester.widget<SettingsSwitch>(find.byType(SettingsSwitch).first);
      expect(first.onChanged, isNull);
    });

    testWidgets('failed: the message in footnote, red, on the theme card colour', (tester) async {
      await _pump(tester, const DiscordSettingsScreen(), overrides: [discordLinkProvider.overrideWithValue(const DiscordFailed('Boom'))]);
      final message = tester.widget<Text>(find.text('Boom'));
      expect(message.style?.fontSize, 13);
      final card = find.ancestor(of: find.text('Boom'), matching: find.byType(SettingsCard)).first;
      final context = tester.element(card);
      final colored = tester.widget<ColoredBox>(find.descendant(of: card, matching: find.byType(ColoredBox)).first);
      // `.themedRows()` on the Account section too.
      expect(colored.color, context.palette.card(dark: false));
    });
  });

  group('Settings rows (round 3)', () {
    testWidgets('a row is one labelled button, with the iOS identifiers', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, const SettingsScreen());
      expect(tester.getSemantics(find.text('General')), isSemantics(label: 'General', isButton: true, hasTapAction: true));
      expect(tester.getSemantics(find.text('Sources')).getSemanticsData().identifier, 'settings.sources.row');
      expect(tester.getSemantics(find.text('Modes')).getSemanticsData().identifier, 'settings.modes.row');
      expect(tester.getSemantics(find.text('Reading habits')).getSemanticsData().identifier, 'settings.habits.row');
      expect(tester.getSemantics(find.text('Yorin account')).getSemanticsData().identifier, 'settings.account.row');
      semantics.dispose();
    });

    testWidgets('a switch row is one control: label, subtitle and the switch', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, const SettingsScreen());
      final node = tester.getSemantics(find.text('Incognito mode'));
      expect(
        node,
        isSemantics(
          label: 'Incognito mode\nPauses reading history',
          hasToggledState: true,
          isToggled: false,
          hasTapAction: true,
        ),
      );
      expect(tester.getSemantics(find.byType(SettingsSwitch).first), same(node));
      semantics.dispose();
    });

    testWidgets("Help is tinted like About's links", (tester) async {
      await _pump(tester, const SettingsScreen());
      final help = tester.widget<SettingsLinkRow>(find.ancestor(of: find.text('Help'), matching: find.byType(SettingsLinkRow)));
      expect(help.tinted, isTrue);
      expect(help.symbol, 'questionmark');
    });

    test('contributor rows start their separator at the text (16 + 40 + 12)', () {
      const row = ContributorRow(
        person: Contributor(id: 'a', name: 'Ada', handle: '@ada', platform: ContributorPlatform.github, contributions: []),
      );
      expect(row.separatorInset, 68);
    });
  });

  group('Settings › About › Contributors', () {
    test('the bundled copy matches contracts/contributors.json', () {
      expect(File('assets/contributors.json').readAsStringSync(), File('../../contracts/contributors.json').readAsStringSync());
    });

    test('contracts/fixtures/contributors/cases.json', () {
      final fixture = jsonDecode(File('../../contracts/fixtures/contributors/cases.json').readAsStringSync()) as Map;
      for (final raw in fixture['cases'] as List) {
        final c = raw as Map;
        final parsed = Contributors.parse(jsonEncode(c['input']));
        if (c['expect'] == null) {
          expect(parsed, isNull, reason: c['name'] as String);
          continue;
        }
        final groups = Contributors.group(parsed!);
        final expected = c['expect'] as Map;
        expect([for (final p in groups.code) p.id], expected['code'], reason: c['name'] as String);
        expect([for (final p in groups.ideas) p.id], expected['ideas'], reason: c['name'] as String);
        for (final entry in ((c['credit'] as Map?) ?? const {}).entries) {
          expect(Contributors.credit(entry.key as String, parsed)?.id, entry.value, reason: '${c['name']}: ${entry.key}');
        }
        for (final entry in ((expected['platforms'] as Map?) ?? const {}).entries) {
          expect(parsed.firstWhere((x) => x.id == entry.key).platform.name, entry.value);
        }
        for (final entry in ((expected['urls'] as Map?) ?? const {}).entries) {
          expect(parsed.firstWhere((x) => x.id == entry.key).url?.toString(), entry.value);
        }
        for (final entry in ((expected['avatars'] as Map?) ?? const {}).entries) {
          expect(parsed.firstWhere((x) => x.id == entry.key).avatar?.toString(), entry.value);
        }
      }
    });

    testWidgets('About lists Contributors after Source code; the page groups Code and Ideas', (tester) async {
      await _pump(tester, const AboutScreen());
      final source = tester.getTopLeft(find.text('Source code')).dy;
      final contributors = tester.getTopLeft(find.text('Contributors')).dy;
      expect(contributors, greaterThan(source));
      expect(find.text('Report a nightly bug'), findsNothing);
      await tester.tap(find.text('Contributors'));
      await tester.pumpAndSettle();
      expect(find.text('Code'), findsOneWidget);
      expect(find.text('Ideas and reports'), findsOneWidget);
      expect(find.text('@ada · GitHub'), findsOneWidget);
      expect(find.text('Suggested Discord Rich Presence'), findsOneWidget);
      expect(find.text('Want to be listed? Send a pull request on GitHub, or an idea on Discord or Reddit.'), findsOneWidget);
    });

    testWidgets('a Nightly build shows its label and the bug report link', (tester) async {
      await _pump(
        tester,
        const AboutScreen(),
        overrides: [appInfoProvider.overrideWithValue(const AppInfo(version: '0.23.0', nightlyLabel: '0.23.0-nightly.20261209', isNightly: true))],
      );
      expect(find.text('Nightly 0.23.0-nightly.20261209'), findsOneWidget);
      expect(find.text('Report a nightly bug'), findsOneWidget);
    });

    testWidgets('the core team row comes first and opens the source', (tester) async {
      await _pump(tester, const ContributorsScreen(), source: const _FakeSource(bundledText: _people, fetched: null));
      expect(find.text('Core team'), findsOneWidget);
      expect(find.text('Yorin core team'), findsOneWidget);
      expect(find.text('The main app, the server and the website'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Yorin core team')).dy, lessThan(tester.getTopLeft(find.text('Ada')).dy));
    });

    testWidgets('a fetched list replaces the bundled one', (tester) async {
      const fetched = '{"version": 1, "contributors": [{"id": "z", "name": "Zed", "platform": "discord", "contributions": []}]}';
      await _pump(
        tester,
        const ContributorsScreen(),
        source: const _FakeSource(bundledText: _people, fetched: fetched),
      );
      expect(find.text('Zed'), findsOneWidget);
      expect(find.text('Ada'), findsNothing);
    });
  });

  group('Settings › Watching', () {
    testWidgets('the iOS sections in order, with the storage size and the add-ons On/Off', (tester) async {
      await _pump(
        tester,
        const WatchingSettingsPage(),
        overrides: [watchingSummaryProvider.overrideWithValue((downloadedBytes: 0, torrents: true, torbox: false))],
      );
      final headers = ['Player', 'Playback flow', 'Audio and subtitles', 'Offline', 'Quality and data', 'Stremio add-ons', 'Discover'];
      final tops = <double>[];
      for (final header in headers) {
        await tester.scrollUntilVisible(find.text(header), 200, scrollable: find.byType(Scrollable).first);
        tops.add(tester.getTopLeft(find.text(header)).dy + (tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels));
      }
      expect(tops, [...tops]..sort());
      expect(find.text('Streaming setup'), findsNothing);
      expect(find.text('On'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('Edit Discover'), findsOneWidget);
    });
  });

  group('Settings fixes (round 1, settings area)', () {
    testWidgets('Watching › Player ends with the Player engine picker and a footer for the engine', (tester) async {
      final store = await _pump(
        tester,
        const WatchingSettingsPage(),
        overrides: [watchingSummaryProvider.overrideWithValue((downloadedBytes: 0, torrents: true, torbox: false))],
      );
      expect(find.text('Player engine'), findsOneWidget);
      expect(find.text('Automatic'), findsOneWidget);
      expect(find.text(PlayerEnginePreference.automatic.footer), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Player engine')).dy > tester.getTopLeft(find.text('Volume boost up to 200%')).dy,
        isTrue,
      );
      await store.set(PlayerSettingKeys.engine, PlayerEnginePreference.mpv.rawValue);
      await tester.pumpAndSettle();
      expect(find.text('Always mpv'), findsOneWidget);
      expect(find.text('Everything plays with mpv. Picture in Picture and AirPlay video need AVPlayer.'), findsOneWidget);
    });

    testWidgets('Advanced has no Data and storage page on any platform', (tester) async {
      await _pump(tester, const AdvancedSettingsScreen());
      expect(find.text('Data and storage'), findsNothing);
      expect(find.text('Clear cover cache'), findsOneWidget);
      expect(find.text('Clear database'), findsOneWidget);
    });

    testWidgets('Library sections: the standard bar, settings switches, and the drawings fade to grey when off', (tester) async {
      await _pump(tester, const LibrarySectionsScreen());
      expect(find.byType(CupertinoSwitch), findsNothing);
      // The plain build: no league row.
      expect(find.byType(SettingsSwitch), findsNWidgets(LibrarySection.values.length - 1));
      expect(find.text('Reading Arena'), findsNothing);
      final off = find.ancestor(of: find.text('Caught up'), matching: find.byType(Row)).first;
      final filter = tester.widget<ColorFiltered>(find.descendant(of: off, matching: find.byType(ColorFiltered)));
      // Saturation 0: every row of the matrix is the same luminance.
      expect(filter.colorFilter, isNot(const ColorFilter.mode(Color(0x00000000), BlendMode.dst)));
      expect(find.bySemanticsLabel('Preview'), findsOneWidget);
    });

    testWidgets('Reading habits info: a sheet with an inline bar title', (tester) async {
      await _pump(tester, const ReadingHabitsInfoSheet());
      expect(find.descendant(of: find.byType(YorinNavigationBar), matching: find.text('How reading habits work')), findsOneWidget);
      // Not an iPhone here (the test platform): the device noun follows the platform.
      expect(find.textContaining('The PIN stays on this device'), findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);
    });

    test('settings search matches the raw query, as iOS', () {
      expect(searchSettings('Pure black').map((m) => m.term), ['Pure black dark mode']);
      expect(searchSettings('Pure black dark mode '), isEmpty);
    });
  });
}

