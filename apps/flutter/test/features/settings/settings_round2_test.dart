import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/sf_symbol.dart';
import 'package:yorin/features/settings/settings_format.dart';
import 'package:yorin/features/settings/settings_sections.dart' hide SettingsPage;
import 'package:yorin/features/settings/title_page_layout.dart';
import 'package:yorin/features/settings/widgets/settings_controls.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart';
import 'package:yorin/features/settings/widgets/settings_page.dart';
import 'package:yorin/features/sources/source_health_screen.dart';
import 'package:yorin/features/sources/sources_catalog.dart' show SourcesTab;
import 'package:yorin/features/sources/sources_settings_screen.dart' show sourcesTabTextTint, sourcesTabTint, sourcesTabSymbol;

Widget _app(Widget home, {bool dark = false}) {
  final palette = AppTheme.tachiyomi.palette(dark: dark);
  return YorinTheme(
    palette: palette,
    dark: dark,
    child: CupertinoApp(
      theme: CupertinoThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      home: home,
    ),
  );
}

void main() {
  testWidgets('a switch row with no handler greys its title and subtitle (SwiftUI .disabled)', (tester) async {
    await tester.pumpWidget(_app(const CupertinoPageScaffold(
      child: Column(
        children: [
          SettingsSwitchRow(title: 'Off row', subtitle: 'Sub', value: false, onChanged: null),
          SettingsSwitchRow(title: 'On row', value: false, onChanged: _noop),
        ],
      ),
    )));
    final off = tester.widget<Text>(find.text('Off row'));
    final sub = tester.widget<Text>(find.text('Sub'));
    final on = tester.widget<Text>(find.text('On row'));
    const grey = Color(0x4C3C3C43);
    expect(_argb(off.style!.color!), _argb(CupertinoColors.tertiaryLabel.color));
    expect(_argb(sub.style!.color!), _argb(CupertinoColors.tertiaryLabel.color));
    expect(_argb(on.style!.color!), isNot(_argb(grey)));
  });

  testWidgets('a stepper row shows its value before the stepper (LabeledContent)', (tester) async {
    var value = 2;
    await tester.pumpWidget(_app(CupertinoPageScaffold(
      child: StatefulBuilder(
        builder: (context, setState) => SettingsStepperRow(
          title: 'Keep ahead',
          detail: '$value unread',
          value: value,
          min: 1,
          max: 10,
          onChanged: (v) => setState(() => value = v),
        ),
      ),
    )));
    expect(find.text('2 unread'), findsOneWidget);
  });

  testWidgets('system colours: the page and cards use the system grouped colours whatever the theme', (tester) async {
    late BuildContext row;
    await tester.pumpWidget(_app(SettingsPage(
      title: 'Send to TV',
      systemColors: true,
      children: [
        SettingsGroup(children: [Builder(builder: (context) {
          row = context;
          return const SizedBox(height: 10);
        })]),
      ],
    )));
    expect(_argb(settingsCardColor(row)), _argb(CupertinoColors.secondarySystemGroupedBackground.color));
    final scaffold = tester.widget<CupertinoPageScaffold>(find.byType(CupertinoPageScaffold));
    expect(_argb(scaffold.backgroundColor!), _argb(CupertinoColors.systemGroupedBackground.color));
  });

  testWidgets('SF Symbols fall back to the Cupertino icon where the host cannot draw them', (tester) async {
    SfSymbols.render = (name, size, weight, scale) async => null;
    await tester.pumpWidget(_app(const Center(
      child: SfSymbol('books.vertical.fill', size: 16, fallback: CupertinoIcons.book),
    )));
    await tester.pump();
    expect(find.byIcon(CupertinoIcons.book), findsOneWidget);
  });

  test('settings sections carry the native SF Symbols', () {
    expect(SettingsSection.library.symbol, 'books.vertical.fill');
    expect(SettingsSection.browse.symbol, 'safari.fill');
    expect(SettingsSection.sync.symbol, 'arrow.triangle.2.circlepath.icloud.fill');
    expect(SettingsSection.backup.symbol, 'externaldrive.fill');
    expect(SettingsSection.advanced.symbol, 'wrench.and.screwdriver.fill');
    final torrent = PageSearchEntry.all.firstWhere((e) => e.title == 'Torrent streaming');
    expect(torrent.symbol, 'point.3.connected.trianglepath.dotted');
    final cache = PageSearchEntry.all.firstWhere((e) => e.title == 'Torrent cache');
    expect(cache.symbol, 'internaldrive.fill');
    expect(TitleAction.share.symbol, 'square.and.arrow.up');
  });

  test('a failed backup gives the date and the time', () {
    final date = DateTime(2026, 12, 15, 15, 4);
    expect(formattedDateTime(date), 'Dec 15, 2026 at 3:04 PM');
    expect(formattedDateTime(date, use24Hour: true), 'Dec 15, 2026 at 15:04');
    expect(formattedDateTime(DateTime(2026, 1, 2, 0, 30)), 'Jan 2, 2026 at 12:30 AM');
  });

  test('source health footer follows the daily check setting', () {
    expect(
      SourceHealthScreen.footerText(checksOn: true),
      "Each source is checked once a day by fetching one of its series' chapter lists.",
    );
    expect(SourceHealthScreen.footerText(checksOn: false), 'Daily checks are off (Settings → Library).');
    final now = DateTime(2026, 12, 16, 12);
    expect(
      SourceHealthScreen.footerText(checksOn: false, lastCheck: now.subtract(const Duration(hours: 2)), now: now),
      'Daily checks are off (Settings → Library). Last check 2 hours ago.',
    );
  });

  testWidgets('source type tints are the dynamic system pink and purple', (tester) async {
    late BuildContext light;
    late BuildContext dark;
    await tester.pumpWidget(_app(Builder(builder: (context) {
      light = context;
      return const SizedBox();
    })));
    expect(_argb(sourcesTabTint(light, SourcesTab.anime)), _argb(CupertinoColors.systemPink.color));
    expect(_argb(sourcesTabTint(light, SourcesTab.moviesTV)), _argb(CupertinoColors.systemPurple.color));
    expect(sourcesTabTint(light, SourcesTab.novels), YorinColors.novelsAccent);
    expect(sourcesTabTextTint(light, SourcesTab.novels), YorinColors.novelsAccentTextLight);
    await tester.pumpWidget(_app(Builder(builder: (context) {
      dark = context;
      return const SizedBox();
    }), dark: true));
    expect(_argb(sourcesTabTint(dark, SourcesTab.anime)), _argb(CupertinoColors.systemPink.darkColor));
    expect(_argb(sourcesTabTint(dark, SourcesTab.moviesTV)), _argb(CupertinoColors.systemPurple.darkColor));
    expect(sourcesTabSymbol(SourcesTab.novels), 'book.closed.fill');
  });
}

void _noop(bool _) {}

int _argb(Color color) => color.toARGB32();
