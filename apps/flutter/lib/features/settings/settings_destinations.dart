/// Settings pages other features own, reached from the Settings lists by name (iOS `SettingsView.Page`). The
/// pages that exist today are wired here; the rest (stats, habits, friends, sync, book sources) open a placeholder
/// until their feature overrides [settingsPagesProvider] (see the report's wiring).
library;

import 'settings_split.dart' show pushOnSettingsDetail;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/widgets/placeholder_screen.dart';
import '../account/account_settings_screen.dart';
import '../downloads/downloads_screen.dart';
import '../downloads/media_downloads_screen.dart';
import '../media_providers/ui/torbox_settings_screen.dart';
import '../media_providers/ui/torrent_settings_screen.dart';
import '../sources/source_health_screen.dart';
import '../sources/sources_settings_screen.dart';
import '../tracking/tracking_settings_screen.dart';
import '../recents/library_update/library_update_views.dart';
import '../servers/tv_transfer_screen.dart';
import 'customize_browse_screen.dart';
import 'smart_categories_screen.dart';
import 'title_pages_screen.dart';
import 'watching_settings_screen.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// A page another feature owns.
enum SettingsDestination {
  downloadManager,
  videoDownloads,
  stats,
  watching,
  sendToTv,
  account,
  friends,
  torrentStreaming,
  torbox,
  sources,
  bookSources,
  tracking,
  habits,
  sync,
  smartCategories,
  sourceHealth,
  libraryUpdatePreview,
  titlePages,
  customizeBrowse;

  /// The page's title.
  String titleIn(L10n l10n) => switch (this) {
    downloadManager => l10n.settingsDownloadManager,
    videoDownloads => l10n.settingsVideoDownloads,
    stats => l10n.settingsStatistics,
    watching => l10n.settingsWatching,
    sendToTv => l10n.settingsSendToTv,
    account => l10n.settingsYorinAccount,
    friends => l10n.settingsFriends,
    torrentStreaming => l10n.settingsTorrentStreaming,
    torbox => 'TorBox',
    sources => l10n.settingsSources,
    bookSources => l10n.settingsBookSources,
    tracking => l10n.settingsSectionTracking,
    habits => l10n.settingsSectionHabits,
    sync => l10n.settingsSectionSync,
    smartCategories => l10n.settingsCategories,
    sourceHealth => l10n.settingsSourceHealth,
    libraryUpdatePreview => l10n.settingsWhatGetsUpdated,
    titlePages => l10n.settingsTitlePagesTitle,
    customizeBrowse => l10n.settingsCustomizeBrowse,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());
}

typedef SettingsPageBuilder = Widget Function(BuildContext context);

/// The builders of the pages by name; override to add or replace one:
/// `settingsPagesProvider.overrideWith((ref) => {...defaultSettingsPages, SettingsDestination.habits: (_) => const ReadingHabitsSettingsScreen()})`.
final settingsPagesProvider = Provider<Map<SettingsDestination, SettingsPageBuilder>>((ref) => defaultSettingsPages);

/// What is built today.
final Map<SettingsDestination, SettingsPageBuilder> defaultSettingsPages = {
  SettingsDestination.watching: (_) => const WatchingSettingsScreen(),
  SettingsDestination.sendToTv: (_) => const SendToTvScreen(),
  SettingsDestination.smartCategories: (_) => const SmartCategoriesScreen(),
  SettingsDestination.titlePages: (_) => const TitlePagesSettingsScreen(),
  SettingsDestination.customizeBrowse: (_) => const CustomizeBrowseScreen(),
  SettingsDestination.downloadManager: (_) => const DownloadsScreen(),
  SettingsDestination.videoDownloads: (_) => const MediaDownloadsScreen(),
  SettingsDestination.account: (_) => const AccountSettingsScreen(),
  SettingsDestination.torrentStreaming: (_) => const TorrentSettingsScreen(),
  SettingsDestination.torbox: (_) => const TorBoxSettingsScreen(),
  SettingsDestination.tracking: (_) => const TrackingSettingsScreen(),
  SettingsDestination.sourceHealth: (_) => const SourceHealthScreen(),
  SettingsDestination.libraryUpdatePreview: (_) => const LibraryUpdatePreviewScreen(),
  SettingsDestination.sources: (context) => SourcesSettingsScreen(
    onOpenAccount: () => Navigator.of(context).push(
      YorinPageRoute<void>(title: context.l10n.settingsYorinAccount, builder: (_) => const AccountSettingsScreen()),
    ),
  ),
};

/// The page for [destination]: the registered one, else a placeholder naming it.
Widget buildSettingsPage(BuildContext context, WidgetRef ref, SettingsDestination destination) {
  final builder = ref.read(settingsPagesProvider)[destination];
  return builder == null ? PlaceholderScreen(title: destination.titleIn(context.l10n)) : builder(context);
}

/// Pushes [destination] onto the Settings tab's stack.
Future<void> openSettingsDestination(BuildContext context, WidgetRef ref, SettingsDestination destination) {
  final title = destination.titleIn(context.l10n);
  final route = YorinPageRoute<void>(title: title, builder: (route) => buildSettingsPage(route, ref, destination));
  // On a tablet the list's taps fill the split's right pane instead.
  return pushOnSettingsDetail(context, title, route) ?? Navigator.of(context).push(route);
}
