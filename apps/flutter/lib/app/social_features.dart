/// The seam between the app and its social features (the Friends League, the Reading Arena, Cards and suggestions),
/// as iOS `SocialFeatures.swift`. Shared screens never name a social type: they read [socialFeaturesProvider],
/// which is null in the plain build, so its screens, menus and lifecycle look as if social never existed. Only
/// `main_friends.dart` overrides it; `main.dart` and everything it imports stay free of `lib/social/`.
library;

import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/db/records.dart';
import 'services/deep_links.dart';
import 'services/quick_actions.dart';

/// This build's social features; null in the plain build.
final socialFeaturesProvider = Provider<SocialFeatures?>((ref) => null);

/// Whether this build has social features at all (iOS `Social.isEnabled`).
final socialEnabledProvider = Provider<bool>((ref) => ref.watch(socialFeaturesProvider) != null);

abstract interface class SocialFeatures {
  /// Signed in and set up (a backend is configured), so actions like "Make a card" show.
  bool get isConfigured;

  // Lifecycle

  /// The app came to the foreground, or the reader closed a chapter: upload reads, refresh.
  Future<void> appBecameActive();

  /// A background refresh: alerts for friends passing you, reactions and comments.
  Future<void> backgroundRefresh();

  /// Hours between background refreshes social wants, or null for none.
  int? backgroundRefreshHours();

  /// Adds social's home screen quick actions.
  void registerQuickActions(QuickActionsController controller);

  /// A delivered notification that stays silent while the app is open.
  bool silencesNotification(String identifier);

  /// Where a social `AppLink` (`AppLink.social(name)`) opens, or null for a name it doesn't know.
  AppLinkDestination? linkDestination(String name);

  /// Pages social links push, nested under the Library tab (`/library/<path>`).
  List<RouteBase> routes();

  // Library and settings

  /// How the league library section describes itself in Settings > Library.
  SocialSectionInfo get leagueSection;

  /// The league section's small drawing in the sections editor.
  Widget leagueSectionIllustration({required bool large});

  /// The league section on the library's overview.
  Widget libraryLeagueCard();

  /// The row of cards under the library's overview, when it shows.
  Widget? libraryCardsRow({required bool enabled, required bool narrowed});

  /// The library toolbar's Arena button.
  Widget libraryArenaButton();

  /// The library toolbar's cards button, shown while [isConfigured] and switched on.
  Widget libraryCardsButton();

  /// Settings > Library: social's switches.
  Widget librarySettingsSection();

  /// The main settings list: rows that open social pages.
  List<Widget> settingsRows();

  // Manga and captures

  /// Items for the manga details menu.
  List<SocialMenuAction> mangaMenu({
    MangaRecord? manga,
    required String sourceName,
    Map<String, String> coverHeaders = const {},
  });

  /// Wraps the manga details page (toasts social actions leave).
  Widget decorateMangaDetails(Widget content);

  /// The action that turns a capture into something social ("Make a card"), while available.
  SocialAction? get captureAction;

  /// The sheet [captureAction] opens for [image] of [series].
  Future<void> openCaptureSheet(BuildContext context, {required Uint8List image, required ShotSeries series});
}

/// A menu item a social feature adds to a shared menu.
class SocialMenuAction {
  const SocialMenuAction({required this.title, required this.icon, required this.onSelected});
  final String title;
  final IconData icon;
  final void Function(BuildContext context) onSelected;
}

/// A button a social feature adds to a shared screen.
class SocialAction {
  const SocialAction({required this.title, required this.shortTitle, required this.icon});
  final String title;

  /// For tight rows, such as the long capture's buttons.
  final String shortTitle;
  final IconData icon;
}

/// A library section's title, explanation and icon for the sections editor.
class SocialSectionInfo {
  const SocialSectionInfo({required this.title, required this.explanation, required this.icon});
  final String title;
  final String explanation;
  final IconData icon;
}

/// The series a screenshot came from, for social actions on captures.
class ShotSeries {
  const ShotSeries({
    required this.sourceId,
    required this.mangaUrl,
    required this.title,
    required this.sourceName,
    required this.chapterName,
    this.chapterNumber,
    this.genre,
  });

  final int sourceId;
  final String mangaUrl;
  final String title;
  final String sourceName;
  final String chapterName;

  /// Null when the chapter has no number.
  final double? chapterNumber;

  /// The manga's raw genre string.
  final String? genre;

  @override
  bool operator ==(Object other) =>
      other is ShotSeries &&
      other.sourceId == sourceId &&
      other.mangaUrl == mangaUrl &&
      other.title == title &&
      other.sourceName == sourceName &&
      other.chapterName == chapterName &&
      other.chapterNumber == chapterNumber &&
      other.genre == genre;

  @override
  int get hashCode => Object.hash(sourceId, mangaUrl, title, sourceName, chapterName, chapterNumber, genre);
}
