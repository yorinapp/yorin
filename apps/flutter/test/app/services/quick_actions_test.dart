import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/services/app_intents.dart';
import 'package:yorin/app/services/continue_reading.dart';
import 'package:yorin/app/services/deep_links.dart';
import 'package:yorin/app/services/quick_actions.dart';

class _Platform implements QuickActionsPlatform {
  List<QuickActionItem> items = [];
  @override
  Future<void> setItems(List<QuickActionItem> items) async => this.items = items;
  @override
  void listen(void Function(String type) onAction) {}
}

void main() {
  const target = ContinueReadingTarget(mangaId: 3, chapterId: 9, title: 'Frieren');
  late _Platform platform;
  late List<AppLink> opened;

  QuickActionsController controller({ContinueReadingTarget? continueTo = target}) {
    platform = _Platform();
    opened = [];
    return QuickActionsController(
      platform: platform,
      continueTarget: () async => continueTo,
      openLink: opened.add,
    );
  }

  test('built-in actions in order with the iOS types', () {
    expect([for (final a in QuickAction.values) a.type], ['quick-action.continue', 'quick-action.today', 'quick-action.library']);
    expect(QuickAction.fromType('quick-action.today'), QuickAction.today);
    expect(QuickAction.fromType('nope'), isNull);
  });

  test('refresh names the series on Continue reading only', () async {
    final c = controller();
    await c.refresh();
    expect(platform.items.map((i) => i.title), ['Continue reading', 'Today', 'Library']);
    expect(platform.items.map((i) => i.subtitle), ['Frieren', null, null]);
    expect(platform.items.map((i) => i.symbol), ['book', 'calendar', 'books.vertical']);
  });

  test('extras show while available and replace by type', () async {
    final c = controller();
    var available = true;
    c.register(QuickActionExtra(type: 'cards', title: 'Cards', symbol: 'rectangle', isAvailable: () => available, perform: () {}));
    c.register(QuickActionExtra(type: 'cards', title: 'Cards 2', symbol: 'rectangle', isAvailable: () => available, perform: () {}));
    expect(c.items().map((i) => i.title), ['Continue reading', 'Today', 'Library', 'Cards 2']);
    available = false;
    expect(c.items().length, 3);
  });

  test('perform opens the links; continue reading opens the reader or the library', () async {
    final c = controller();
    expect(c.perform('quick-action.today'), isTrue);
    expect(c.perform('quick-action.library'), isTrue);
    expect(c.perform('quick-action.continue'), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(opened, [AppLink.today, AppLink.library, AppLink.reader(mangaId: 3, chapterId: 9)]);

    final empty = controller(continueTo: null);
    empty.perform('quick-action.continue');
    await Future<void>.delayed(Duration.zero);
    expect(opened, [AppLink.library]);
  });

  test('unknown action is not handled; extras take their own type', () {
    final c = controller();
    var ran = false;
    c.register(QuickActionExtra(type: 'cards', title: 'Cards', symbol: 's', isAvailable: () => true, perform: () => ran = true));
    expect(c.perform('cards'), isTrue);
    expect(ran, isTrue);
    expect(c.perform('unknown'), isFalse);
  });

  group('AppIntentHandler', () {
    AppIntentHandler handler({ContinueReadingTarget? continueTo = target, bool full = true, bool running = false}) {
      opened = [];
      return AppIntentHandler(
        dependencies: AppIntentDependencies(
          continueTarget: () async => continueTo,
          chaptersTodaySpoken: full ? () async => 'You read 3 chapters today.' : null,
          whatsNewSpoken: full ? () async => 'No new chapters waiting from the last library update.' : null,
          startLibraryUpdate: full ? () async {} : null,
          libraryUpdateRunning: () => running,
        ),
        openLink: opened.add,
      );
    }

    test('continue reading', () async {
      expect(await handler().perform(AppIntentKind.continueReading), 'Opening Frieren.');
      expect(opened, [AppLink.reader(mangaId: 3, chapterId: 9)]);
      expect(await handler(continueTo: null).perform(AppIntentKind.continueReading), "There's nothing to continue. Start a series first.");
      expect(opened, isEmpty);
    });

    test('opening intents', () async {
      final h = handler();
      await h.perform(AppIntentKind.openToday);
      await h.perform(AppIntentKind.openRecap);
      expect(opened, [AppLink.today, AppLink.recaps]);
    });

    test('whats new and update library', () async {
      final h = handler();
      expect(await h.perform(AppIntentKind.whatsNew), startsWith('No new chapters'));
      expect(await h.perform(AppIntentKind.updateLibrary), 'Checking your library for new chapters.');
      expect(opened, [AppLink.updates, AppLink.updates]);
      expect(await handler(running: true).perform(AppIntentKind.updateLibrary), 'Your library is already updating.');
      expect(await handler(full: false).perform(AppIntentKind.updateLibrary), AppIntentHandler.notReady);
      expect(await handler(full: false).perform(AppIntentKind.chaptersToday), AppIntentHandler.notReady);
    });

    test('only chapters-today stays in the background', () {
      expect([for (final k in AppIntentKind.values) if (!k.opensApp) k], [AppIntentKind.chaptersToday]);
    });
  });
}
