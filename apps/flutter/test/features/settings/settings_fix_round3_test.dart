import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart';
import 'package:yorin/features/habits/habit_widgets.dart';
import 'package:yorin/features/habits/insights_cards.dart';
import 'package:yorin/features/habits/reading_insights.dart';
import 'package:yorin/sources/demo/demo_source.dart';
import 'package:yorin/sources/local/local_source.dart';
import 'package:yorin/sources/manga_source.dart';

class _Installed implements MangaSource {
  _Installed(this.id);
  @override
  final int id;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a PlainBarItem stays off glass (Settings › Sources "+")', () {
    const item = PlainBarItem(child: SizedBox(width: 44, height: 44));
    expect(identical(glassBarItem(item), item), isTrue);
  });

  test('installed sources leave out the Local and demo sources (iOS app.sources)', () {
    final local = LocalMangaSource();
    final demo = DemoSource();
    final installed = _Installed(42);
    final container = ProviderContainer(
      overrides: [
        demoSourcesProvider.overrideWithValue([demo]),
        localSourcesProvider.overrideWithValue([local]),
        sourcesProvider.overrideWithValue([demo, local, installed]),
      ],
    );
    addTearDown(container.dispose);
    expect([for (final s in container.read(installedSourcesProvider)) s.id], [42]);
  });

  test('charts speak their busiest buckets, then the weekly total', () {
    final hours = [
      for (var h = 0; h < 24; h++) InsightBucket(value: h, chapters: h == 22 ? 14 : (h == 21 || h == 9 ? 9 : 0)),
    ];
    expect(
      ReadingInsightsCards.spokenBuckets(hours, (h) => '$h:00'),
      '22:00, 14 chapters; 9:00, 9 chapters; 21:00, 9 chapters',
    );
    final insights = ReadingInsights(
      weeks: [
        InsightWeek(start: DateTime(2026, 12, 1), chapters: 1),
        InsightWeek(start: DateTime(2026, 12, 8), chapters: 0),
      ],
    );
    expect(ReadingInsightsCards.spokenWeeks(insights), startsWith('1 chapter in total, 0 this week'));
  });

  testWidgets('redacted text keeps its size, hides from VoiceOver', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Redacted(child: Builder(builder: (context) => redactable(context, const Text('In library')))),
      ),
    );
    expect(find.byType(ExcludeSemantics), findsOneWidget);
    expect(find.byType(Opacity), findsOneWidget);
  });
}
