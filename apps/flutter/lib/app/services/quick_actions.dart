import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import 'continue_reading.dart';
import 'deep_links.dart';

/// The built-in quick actions (long-press the app icon), in the order the menu lists them (iOS `QuickAction`).
enum QuickAction {
  continueReading('quick-action.continue', 'book'),
  today('quick-action.today', 'calendar'),
  library('quick-action.library', 'books.vertical');

  const QuickAction(this.type, this.symbol);

  /// The shortcut's type string; the same on every platform and as on iOS.
  final String type;

  /// The shortcut's name in the device's language, read when the items are set.
  String get title => switch (this) {
        continueReading => currentL10n().coreQuickContinueReading,
        today => currentL10n().coreQuickToday,
        library => currentL10n().coreTabLibrary,
      };

  /// The SF Symbol on iOS; Android maps it to a drawable by name.
  final String symbol;

  static QuickAction? fromType(String type) {
    for (final action in values) {
      if (action.type == type) return action;
    }
    return null;
  }
}

/// One entry the platform shows.
@immutable
class QuickActionItem {
  const QuickActionItem({required this.type, required this.title, required this.symbol, this.subtitle});
  final String type;
  final String title;
  final String? subtitle;
  final String symbol;

  @override
  bool operator ==(Object other) =>
      other is QuickActionItem &&
      other.type == type &&
      other.title == title &&
      other.subtitle == subtitle &&
      other.symbol == symbol;

  @override
  int get hashCode => Object.hash(type, title, subtitle, symbol);
}

/// An action a feature adds, shown while [isAvailable] says so (iOS `QuickActions.Extra`). The Friends build adds
/// its Cards action this way.
class QuickActionExtra {
  const QuickActionExtra({
    required this.type,
    required this.title,
    required this.symbol,
    required this.isAvailable,
    required this.perform,
  });
  final String type;
  final String title;
  final String symbol;
  final bool Function() isAvailable;
  final void Function() perform;
}

/// The platform side: the `quick_actions` plugin (iOS UIApplicationShortcutItem, Android launcher shortcuts).
/// [QuickActionsController] is written against this so it tests without a plugin; the implementation is in
/// `plugin_quick_actions.dart.pending` until the dependency lands (see the build report).
abstract interface class QuickActionsPlatform {
  /// Sets the items the icon shows.
  Future<void> setItems(List<QuickActionItem> items);

  /// Starts listening for a tapped item (type string), also the one that launched the app.
  void listen(void Function(String type) onAction);
}

/// Does nothing: platforms without icon shortcuts (desktop, TV).
class NoQuickActionsPlatform implements QuickActionsPlatform {
  const NoQuickActionsPlatform();
  @override
  Future<void> setItems(List<QuickActionItem> items) async {}
  @override
  void listen(void Function(String type) onAction) {}
}

final quickActionsPlatformProvider = Provider<QuickActionsPlatform>((ref) => const NoQuickActionsPlatform());

/// Continue reading, Today and Library, refreshed whenever the app leaves the foreground so "Continue reading"
/// names the series it will open (iOS `QuickActions`).
class QuickActionsController {
  QuickActionsController({
    required this.platform,
    required this.continueTarget,
    required this.openLink,
    this.registerExtras,
  });

  final QuickActionsPlatform platform;
  final Future<ContinueReadingTarget?> Function() continueTarget;
  final void Function(AppLink link) openLink;

  /// Called before a refresh or a tap so features can register their extras (`registerQuickActions()`).
  final void Function(QuickActionsController controller)? registerExtras;

  final List<QuickActionExtra> _extras = [];

  List<QuickActionExtra> get extras => List.unmodifiable(_extras);

  void register(QuickActionExtra extra) {
    _extras.removeWhere((e) => e.type == extra.type);
    _extras.add(extra);
  }

  /// Hooks the platform's tap events up; call once at launch.
  void start() => platform.listen(perform);

  /// Rebuilds the icon's actions from the reading history.
  Future<void> refresh() async {
    registerExtras?.call(this);
    final target = await continueTarget();
    await platform.setItems(items(continueTitle: target?.title));
  }

  List<QuickActionItem> items({String? continueTitle}) => [
        for (final action in QuickAction.values)
          QuickActionItem(
            type: action.type,
            title: action.title,
            symbol: action.symbol,
            subtitle: action == QuickAction.continueReading ? continueTitle : null,
          ),
        for (final extra in _extras)
          if (extra.isAvailable()) QuickActionItem(type: extra.type, title: extra.title, symbol: extra.symbol),
      ];

  /// Opens what the action names; false for an action this build does not know.
  bool perform(String type) {
    registerExtras?.call(this);
    for (final extra in _extras) {
      if (extra.type == type) {
        extra.perform();
        return true;
      }
    }
    final action = QuickAction.fromType(type);
    if (action == null) return false;
    switch (action) {
      case QuickAction.continueReading:
        _openContinueReading();
      case QuickAction.today:
        openLink(AppLink.today);
      case QuickAction.library:
        openLink(AppLink.library);
    }
    return true;
  }

  /// The reader on the chapter to continue, or the library when there is none.
  Future<void> _openContinueReading() async {
    final target = await continueTarget();
    openLink(
      target == null ? AppLink.library : AppLink.reader(mangaId: target.mangaId, chapterId: target.chapterId),
    );
  }
}

final quickActionsControllerProvider = Provider<QuickActionsController>((ref) {
  return QuickActionsController(
    platform: ref.watch(quickActionsPlatformProvider),
    continueTarget: () => ref.read(continueReadingTargetProvider)(),
    openLink: ref.read(deepLinkCenterProvider.notifier).open,
  );
});
