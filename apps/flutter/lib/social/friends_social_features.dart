/// The Friends build's social features behind the `SocialFeatures` seam: the Friends League, the Reading Arena,
/// Cards and suggestions (iOS `FriendsSocialFeatures.swift`). `main_friends.dart` installs it with
/// [friendsSocialOverrides].
library;

import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';

import '../app/services/deep_links.dart';
import '../app/services/external_link_center.dart';
import '../app/services/quick_actions.dart';
import '../app/social_features.dart';
import '../data/db/records.dart';
import '../features/library/library_logic.dart' show localSourceId;
import '../features/notifications/background_updates.dart';
import '../l10n/l10n.dart';
import 'core/cards.dart';
import 'core/friends_json.dart';
import 'core/read_upload.dart';
import 'core/suggestions.dart';
import 'platform/plugins/image_codec.dart';
import 'platform/plugins/image_picker.dart';
import 'state/card_store.dart';
import 'state/friends_store.dart';
import 'state/social_providers.dart';
import 'state/social_stores.dart';
import 'ui/arena_screen.dart';
import 'ui/cards_ui.dart';
import 'ui/library_ui.dart';
import 'ui/recaps_ui.dart';
import 'ui/suggestions_ui.dart';
import '../design/widgets/yorin_page_route.dart';

/// The provider overrides that switch the Friends features on: the seam, social links and the background job.
List<Override> friendsSocialOverrides() => [
      socialFeaturesProvider.overrideWith(FriendsSocialFeatures.new),
      socialLinkResolverProvider.overrideWith((ref) => FriendsSocialFeatures.resolveLink),
      socialImageCodecProvider.overrideWithValue(const ImagePackageCodec()),
      socialImagePickerProvider.overrideWith((ref) => PluginImagePicker()),
      backgroundJobsProvider.overrideWith((ref) => [
            (container) async => container.read(socialFeaturesProvider)?.backgroundRefresh(),
          ]),
    ];

class FriendsSocialFeatures implements SocialFeatures {
  FriendsSocialFeatures(this.ref);

  final Ref ref;

  /// The `AppLink` name of the Cards hub (quick action, notifications).
  static const cardsHubLink = 'cards';

  /// The `AppLink` name of the Arena.
  static const arenaLink = 'arena';

  FriendsStore get _store => ref.read(friendsStoreProvider.notifier);

  @override
  bool get isConfigured => ref.read(friendsServiceProvider) != null;

  // Lifecycle

  @override
  Future<void> appBecameActive() async {
    await _store.appBecameActive();
    await ref.read(suggestionsProvider.notifier).load();
    ref.read(cardStoreProvider.notifier).resumeWatching();
  }

  @override
  Future<void> backgroundRefresh() => _store.backgroundRefresh();

  @override
  int? backgroundRefreshHours() => _store.backgroundRefreshHours();

  @override
  void registerQuickActions(QuickActionsController controller) => controller.register(QuickActionExtra(
        type: 'quick-action.cards',
        title: 'Shiori Cards',
        symbol: 'rectangle.stack.fill',
        isAvailable: () => isConfigured,
        perform: () => ref.read(deepLinkCenterProvider.notifier).open(AppLink.social(cardsHubLink)),
      ));

  /// Arena alerts (overtake, social) only matter when the app is closed; the Arena shows the same news on screen.
  @override
  bool silencesNotification(String identifier) => ArenaNotifier.isArenaAlert(identifier);

  static AppLinkDestination? resolveLink(String name) => switch (name) {
        cardsHubLink => const AppLinkDestination(AppLinkTab.library, [AppPage(cardsHubLink)]),
        arenaLink => const AppLinkDestination(AppLinkTab.library, [AppPage(arenaLink)]),
        _ => null,
      };

  @override
  AppLinkDestination? linkDestination(String name) => resolveLink(name);

  @override
  List<RouteBase> routes() => [
        GoRoute(
          path: 'arena',
          pageBuilder: (context, state) => YorinPage(key: state.pageKey, child: const ArenaScreen()),
          routes: [
            GoRoute(
              path: 'recaps',
              pageBuilder: (context, state) => YorinPage(key: state.pageKey, child: const ArenaRecapsScreen()),
              routes: [
                GoRoute(
                  path: ':id',
                  pageBuilder: (context, state) => YorinPage(
                    key: state.pageKey,
                    child: ArenaRecapDetailScreen(id: int.tryParse(state.pathParameters['id'] ?? '') ?? 0),
                  ),
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          path: 'cards',
          pageBuilder: (context, state) => YorinPage(key: state.pageKey, child: const CardsHubScreen()),
          routes: [
            GoRoute(
              path: 'album',
              pageBuilder: (context, state) => YorinPage(key: state.pageKey, child: const CardsHubScreen(hub: false)),
            ),
            GoRoute(
              path: ':cardId',
              pageBuilder: (context, state) =>
                  YorinPage(key: state.pageKey, child: CardDetailScreen(cardId: state.pathParameters['cardId'] ?? '', ids: (state.extra as List<String>?) ?? const [])),
            ),
          ],
        ),
      ];

  // Library and settings

  @override
  SocialSectionInfo get leagueSection => SocialSectionInfo(
        title: currentL10n().socialArenaTitle,
        explanation: currentL10n().socialArenaSectionExplanation,
        icon: CupertinoIcons.rosette,
      );

  @override
  Widget leagueSectionIllustration({required bool large}) => ArenaSectionIllustration(large: large);

  @override
  Widget libraryLeagueCard() => const ArenaLibraryCard();

  @override
  Widget? libraryCardsRow({required bool enabled, required bool narrowed}) =>
      CardsLibraryStrip.shows(enabled: enabled, configured: isConfigured, narrowed: narrowed) ? const CardsLibraryStrip() : null;

  @override
  Widget libraryArenaButton() => const ArenaToolbarButton();

  @override
  Widget libraryCardsButton() => const CardsToolbarButton();

  @override
  Widget librarySettingsSection() => const LibraryHomeSettingsSection();

  @override
  List<Widget> settingsRows() => const [ArenaSettingsRow()];

  // Manga and captures

  @override
  List<SocialMenuAction> mangaMenu({MangaRecord? manga, required String sourceName, Map<String, String> coverHeaders = const {}}) {
    if (manga == null || manga.source == localSourceId || !ref.read(suggestionsProvider.notifier).isAvailable) return const [];
    return [
      SocialMenuAction(
        title: currentL10n().socialSuggestToFriend,
        icon: CupertinoIcons.paperplane,
        onSelected: (context) => showSuggestSheet(
          context,
          SuggestionDraft(
            sourceId: manga.source,
            sourceName: sourceName,
            mangaUrl: manga.url,
            title: manga.title,
            coverUrl: manga.thumbnailUrl,
            genre: manga.genre,
            localCoverUrl: manga.thumbnailUrl,
            coverHeaders: coverHeaders,
          ),
        ),
      ),
    ];
  }

  @override
  Widget decorateMangaDetails(Widget content) => SuggestionToast(child: content);

  @override
  SocialAction? get captureAction => isConfigured
      ? SocialAction(
          title: currentL10n().socialCardMake, shortTitle: currentL10n().socialCardMakeShort, icon: CupertinoIcons.rectangle_stack_badge_plus)
      : null;

  @override
  Future<void> openCaptureSheet(BuildContext context, {required Uint8List image, required ShotSeries series}) =>
      showCardMaker(context, image: image, series: cardContext(series));

  /// The card context for the series a capture came from.
  static CardSeriesContext cardContext(ShotSeries series) => CardSeriesContext(
        seriesTitle: series.title,
        sourceName: series.sourceName,
        chapterName: series.chapterName,
        chapterNumber: series.chapterNumber,
        genres: ReadUploadBuilder.genres(series.genre),
        seriesKey: FriendsHash.seriesKey(sourceId: series.sourceId, mangaUrl: series.mangaUrl),
      );
}

