import '../features/update_errors/update_errors_screen.dart' show openUpdateErrors;
import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/db/providers.dart';
import '../data/db/records.dart';
import '../data/backup/backup_providers.dart';
import '../data/settings/setting_keys.dart';
import '../data/settings/settings_providers.dart';
import '../data/tracking/tracking_manager.dart';
import '../features/account/account_controller.dart';
import '../features/account/sync/continuity.dart';
import '../design/widgets/detent_sheet.dart';
import '../features/backup/paperback_backup.dart';
import '../features/browse/local_import_sheet.dart';
import '../features/habits/habits_navigation.dart';
import '../features/media_tracking/media_tracking_providers.dart' show mediaTrackingManagerProvider, traktClientProvider;
import '../features/media_tracking/tracker_logins.dart' show trackerLoginsProvider;
import '../features/media_tracking/tracker_models.dart' show MediaTracker;
import '../features/novels/books/books_platform.dart' show importOpenedBook;
import '../features/novels/novels_routes.dart';
import '../features/reader/reader_args.dart';
import '../features/recents/recents_logic.dart';
import '../features/recents/recents_options.dart';
import '../features/sources/add_source_sheet.dart';
import 'routes.dart';
import 'services/deep_links.dart';
import 'shell_navigation.dart';
import 'services/external_link_center.dart';
import 'services/external_links.dart';
import 'social_features.dart';
import '../design/widgets/yorin_alert.dart';
import '../l10n/l10n.dart';

/// Opens what the deep-link and external-link centers hold (iOS `RootView.onReceive(DeepLinkCenter)` and
/// `onOpenURL`): a tab and the pages on it, or the sheet an opened URL asks for. Sits inside the shell, below the
/// router, so it can navigate and show sheets.
class LinkHandler extends ConsumerStatefulWidget {
  const LinkHandler({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LinkHandler> createState() => _LinkHandlerState();
}

class _LinkHandlerState extends ConsumerState<LinkHandler> {
  @override
  void initState() {
    super.initState();
    // A link may have arrived before the first frame (the URL that launched the app, a quick action).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Spotlight results and Handoff (iOS `onContinueUserActivity`), including the one that launched the app.
      unawaited(ref.read(continuityCenterProvider.notifier).start());
      final request = ref.read(deepLinkCenterProvider);
      if (request != null) _openDeepLink(request);
      final link = ref.read(externalLinkCenterProvider);
      if (link != null) _openExternal(link);
    });
  }

  void _openDeepLink(DeepLinkRequest request) {
    ref.read(deepLinkCenterProvider.notifier).consume();
    final link = request.link;
    if (link is UpdatesLink) {
      ref.read(settingsStoreProvider).value?.set(RecentsOptionKeys.viewType, RecentsViewType.updates.index);
    }
    final destination = link.destination(social: ref.read(socialLinkResolverProvider));
    final router = GoRouter.of(context);
    // iOS `paths[destination.tab] = path`: whatever was open on that tab gives way to the link's pages, which go on
    // that tab's stack (the tab bar stays, and the back swipe leads to the tab's root).
    router.go(_tabLocation(destination.tab));
    _onTab((tab) {
      tab?.popUntil((route) => route.isFirst);
      for (final page in destination.path) {
        _push(router, page, tab?.context ?? context);
      }
    });
  }

  /// Runs [work] once the tab just selected is built, with its navigator.
  void _onTab(void Function(NavigatorState? tab) work) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) work(ShellNavigation.activeBranchNavigator?.call());
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  String _tabLocation(AppLinkTab tab) => switch (tab) {
    AppLinkTab.library => Routes.library,
    AppLinkTab.recents => Routes.recents,
    AppLinkTab.browse => Routes.browse,
    AppLinkTab.search => Routes.search,
    AppLinkTab.settings => Routes.settings,
  };

  /// One page of a link's path: Source Health, a manga, the reader, recaps and reading days, and the Friends build's
  /// pages (`/library/<name>`).
  void _push(GoRouter router, AppPage page, BuildContext tab) {
    switch (page.name) {
      case 'recaps':
        openRecaps(tab);
      case 'reading-day':
        final day = page.params['day'];
        if (day is DateTime) openReadingDay(tab, day);
      case 'update-errors':
        openUpdateErrors(tab);
      case 'source-health':
        router.go('${Routes.browse}/health');
      case 'manga':
        final manga = _manga(page.params['id']);
        if (manga != null) router.push(Routes.manga(manga.source), extra: manga.sourceManga);
      case 'reader':
        final args = _readerArgs(page.params['mangaId'], page.params['chapterId']);
        if (args != null) router.push(Routes.reader, extra: args);
      default:
        if (ref.read(socialFeaturesProvider)?.linkDestination(page.name) != null) {
          router.push('${Routes.library}/${page.name}');
        }
    }
  }

  MangaRecord? _manga(Object? id) => id is int ? ref.read(mangaRepositoryProvider).byId(id) : null;

  ReaderArgs? _readerArgs(Object? mangaId, Object? chapterId) {
    final manga = _manga(mangaId);
    if (manga == null || mangaId is! int || chapterId is! int) return null;
    final chapters = visibleChapters(
      ref.read(chapterRepositoryProvider).chaptersOf(mangaId),
      manga,
      keeping: chapterId,
    );
    final index = chapters.indexWhere((c) => c.id == chapterId);
    if (index < 0) return null;
    return ReaderArgs(
      sourceId: manga.source,
      manga: manga.sourceManga,
      chapters: [for (final c in chapters) c.sourceChapter],
      chapterIndex: index,
      mangaId: mangaId,
      // A handed-off chapter resumes at the other device's page, once (iOS `ContinuityCenter.takeResumePage`).
      startPage: ref.read(continuityCenterProvider.notifier).takeResumePage(chapterId),
    );
  }

  void _openExternal(ExternalLink link) {
    ref.read(externalLinkCenterProvider.notifier).consume();
    switch (link) {
      case AddRepoLink(:final repoUrl):
        showAddSourceSheet(context, link: repoUrl);
      case SearchLink(:final query):
        // Native's DeepLinkScreen: a search of every source for the text.
        GoRouter.of(context).go(Uri(path: Routes.search, queryParameters: {'q': query}).toString());
      case AppSettingsLink():
        GoRouter.of(context).go(Routes.settings);
      case OpenAppLink(:final link):
        final target = AppLink.parse(link, social: ref.read(socialLinkResolverProvider));
        if (target != null) ref.read(deepLinkCenterProvider.notifier).open(target);
      case DeviceLoginLink(:final code):
        // Signed in: the approval page opens (`AccountLinks`). Signed out: ignored, as iOS `accountLinks()` does
        // (`guard app.account.isSignedIn else { return }`).
        final url = Uri(scheme: defaultUrlScheme, host: 'login', queryParameters: {'code': code});
        ref.read(accountControllerProvider.notifier).handleUrl(url);
      case AuthCallbackLink():
        // The sign-in page's own listener (`webAuthenticatorProvider`) takes the callback.
        break;
      case TrackerCallbackLink(:final service, :final uri):
        if (service == 'trakt-auth') {
          unawaited(_finishTrakt(uri));
        } else {
          unawaited(ref.read(trackingManagerProvider.notifier).handleCallback(service, uri));
        }
      case ImportArchiveLink(:final path):
        // iOS `LocalImportSheet.onOpenURL`: the local source's import sheet.
        unawaited(showDetentSheet<void>(context, builder: (_) => LocalImportSheet(paths: [path], finished: (_) {})));
      case RestoreBackupLink(:final path):
        unawaited(_restoreBackup(path));
      case ImportBookLink(:final path):
        unawaited(_importBook(path));
    }
  }

  Future<void> _finishTrakt(Uri uri) async {
    try {
      final trakt = await ref.read(traktClientProvider.future);
      await trakt.finishLoginFromRedirect(uri);
      ref.read(trackerLoginsProvider).clearExpired(MediaTracker.trakt);
      ref.read(mediaTrackingManagerProvider)?.bump();
    } catch (error) {
      if (mounted) await _alert(context.l10n.coreLinkTraktLoginFailed, '$error');
    }
  }

  /// A book opened from outside (Files, "Open in Yorin"): copied into the library, then its page.
  Future<void> _importBook(String path) async {
    try {
      final imported = await importOpenedBook(ref, path);
      if (mounted) pushNovelPage(context, NovelRoutes.details(imported.novelId));
    } catch (error) {
      if (mounted) await _alert(context.l10n.coreLinkBookOpenFailed, '$error');
    }
  }

  /// A backup opened from outside (Android's "Open backup files"): asks, then restores it.
  Future<void> _restoreBackup(String path) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(dialog.l10n.coreLinkRestoreTitle),
        content: Text(dialog.l10n.coreLinkRestoreMessage(path.split('/').last)),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(dialog, false), child: Text(dialog.l10n.commonCancel)),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(dialog.l10n.coreRestore),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final bytes = await File(path).readAsBytes();
      if (PaperbackBackup.isPaperback(bytes)) {
        if (mounted) await _alert(context.l10n.coreLinkPaperbackTitle, context.l10n.coreLinkPaperbackMessage);
        return;
      }
      final store = ref.read(settingsStoreProvider).value;
      final outcome = await ref.read(backupServiceProvider).restoreFile(
        bytes,
        includeNovels: store?.get(SettingKeys.restoreIncludeNovels) ?? true,
      );
      final r = outcome.result;
      if (!mounted) return;
      final l10n = context.l10n;
      final parts = [
        if (r.mangaRestored > 0) l10n.coreImportCountManga(r.mangaRestored),
        if (r.mediaRestored > 0) l10n.coreLinkCountShows(r.mediaRestored),
        if (r.novelsRestored > 0) l10n.coreImportCountNovels(r.novelsRestored),
      ];
      await _alert(
        l10n.coreOnboardingBackupRestored,
        [
          parts.isEmpty ? l10n.coreLinkNothingNew : l10n.coreLinkRestored(parts.join(l10n.coreListSeparator)),
          ...r.errors.take(3),
        ].join('\n'),
      );
    } catch (error) {
      if (mounted) await _alert(context.l10n.coreLinkRestoreFailed, '$error');
    }
  }

  Future<void> _alert(String title, String message) => showCupertinoDialog<void>(
    context: context,
    builder: (dialog) => YorinAlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonOk))],
    ),
  );

  /// iOS `ContinuityNavigation`'s "Couldn't continue" alert.
  Future<void> _showContinuityError(String message) async {
    await showCupertinoDialog<void>(
      context: context,
      builder: (context) => YorinAlertDialog(
        title: Text(context.l10n.coreLinkContinueFailed),
        content: Text(message),
        actions: [
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(context), child: Text(context.l10n.commonOk)),
        ],
      ),
    );
    if (mounted) ref.read(continuityCenterProvider.notifier).dismissMessage();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(deepLinkCenterProvider, (_, request) {
      if (request != null) _openDeepLink(request);
    });
    ref.listen(externalLinkCenterProvider, (_, link) {
      if (link != null) _openExternal(link);
    });
    ref.listen(continuityCenterProvider, (_, message) {
      if (message != null) unawaited(_showContinuityError(message));
    });
    return widget.child;
  }
}
