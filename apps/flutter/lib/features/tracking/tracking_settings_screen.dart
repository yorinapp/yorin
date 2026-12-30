/// Settings > Tracking, ported from iOS `TrackingSettingsView` (J2K's Tracking settings laid out as Aidoku's tracking
/// page): the sending and receiving switches, connected trackers with their account, "Track your library", trackers
/// you can log in to, Movies & TV, books and the trackers still to come.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/db/providers.dart' show libraryProvider;
import '../../data/db/repositories/manga_repository.dart' show LibraryManga;
import '../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../../data/tracking/tracker_id.dart';
import '../../data/tracking/tracker_models.dart';
import '../../data/tracking/tracking_manager.dart';
import '../../data/tracking/tracking_options.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/sf_symbol.dart';
import '../library/library_modes.dart' show modeProvider;
import '../media_tracking/media_tracking_providers.dart' show mediaTrackUpdateModeProvider, mediaTrackingManagerProvider;
import '../../l10n/l10n.dart';
import '../media_tracking/media_tracking_settings.dart';
import '../media_tracking/tracker_models.dart' show MediaTrackUpdateMode;
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'library_tracking/library_tracking_screen.dart' show openLibraryTracking;
import 'novel_site_login_sheet.dart';
import 'tracker_login_sheet.dart';
import 'tracking_widgets.dart';
import '../../design/widgets/yorin_alert.dart';

class TrackingSettingsScreen extends ConsumerStatefulWidget {
  const TrackingSettingsScreen({super.key, this.showsLibraryTracking = true});

  /// Off when shown in a sheet, where the app's pages can't be pushed (iOS `showsLibraryTracking`).
  final bool showsLibraryTracking;

  @override
  ConsumerState<TrackingSettingsScreen> createState() => _TrackingSettingsScreenState();
}

class _TrackingSettingsScreenState extends ConsumerState<TrackingSettingsScreen> {
  @override
  void initState() {
    super.initState();
    // iOS `.onChange(of: connected)`: right after a new login, offer "Track your library" once.
    ref.listenManual(trackingManagerProvider, (old, next) {
      if (!widget.showsLibraryTracking || old == null) return;
      for (final t in TrackerId.mangaTrackers) {
        if (t.offersLogin && next.isLoggedIn(t) && !old.isLoggedIn(t)) {
          unawaited(_offerLibraryTracking(t));
          return;
        }
      }
    });
  }

  /// Right after a login, once per tracker, when the library has series (`library_tracking_offered`).
  Future<void> _offerLibraryTracking(TrackerId tracker) async {
    final store = ref.read(settingsStoreProvider).value;
    if (store == null) return;
    final offered = {...store.get(TrackingKeys.libraryTrackingOffered)};
    if (offered.contains('${tracker.id}')) return;
    final library = await ref.read(libraryProvider.future).catchError((_) => const <LibraryManga>[]);
    if (library.isEmpty) return;
    offered.add('${tracker.id}');
    await store.set(TrackingKeys.libraryTrackingOffered, offered.toList()..sort());
    if (!mounted) return;
    final track = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(context.l10n.trackingLinkLibraryTitle(tracker.title)),
        content: Text(context.l10n.trackingLinkLibraryMessage(tracker.title)),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(true), child: Text(context.l10n.trackingTrackYourLibrary)),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(context.l10n.trackingNotNow),
          ),
        ],
      ),
    );
    if (track == true && mounted) openLibraryTracking(context, tracker: tracker);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trackingManagerProvider);
    final manager = ref.read(trackingManagerProvider.notifier);
    final autoUpdate = ref.watch(autoUpdateTrackProvider);
    final marked = ref.watch(markedReadUpdateProvider);
    final refreshOnUpdate = ref.watch(refreshOnLibraryUpdateProvider);
    final mode = ref.watch(readSyncModeProvider);
    final updateMode = ref.watch(mediaTrackUpdateModeProvider);

    // iOS: the available trackers (AniList, MyAnimeList, Kitsu, MangaUpdates) connected or to log in to, then
    // Movies & TV, Books and the rest as "Coming soon" (`TrackerID.isAvailable`, whatever their login).
    final connected = [for (final t in TrackerId.mangaTrackers) if (t.offersLogin && state.isLoggedIn(t)) t];
    final disconnected = [for (final t in TrackerId.mangaTrackers) if (t.offersLogin && !state.isLoggedIn(t)) t];
    final comingSoon = [for (final t in TrackerId.mangaTrackers) if (!t.offersLogin) t];

    return SettingsPage(
      title: context.l10n.trackingTitle,
      children: [
        // iOS: the error is its own section, a red footnote `Label` with exclamationmark.triangle.fill.
        if (state.error != null)
          SettingsGroup(
            hasLeading: false,
            children: [_ErrorRow(state.error!)],
          ),
        SettingsGroup(
          header: context.l10n.trackingSending,
          hasLeading: false,
          children: [
            SettingsSwitchRow(
              title: context.l10n.trackingUpdateAfterReading,
              value: autoUpdate,
              onChanged: (v) => ref.read(autoUpdateTrackProvider.notifier).set(v),
            ),
            // Android's "Update progress when marked as read": Always, Ask or Never.
            SettingsPickerRow<MarkedReadUpdate>(
              title: context.l10n.trackingUpdateWhenMarking,
              value: marked,
              options: [
                (MarkedReadUpdate.always, context.l10n.coreReadSyncAlways),
                (MarkedReadUpdate.ask, context.l10n.coreReadSyncAsk),
                (MarkedReadUpdate.never, context.l10n.coreReadSyncNever),
              ],
              onChanged: (v) => ref.read(markedReadUpdateProvider.notifier).set(v),
            ),
            const _ScoreSyncToggle(),
            // iOS `MediaTrackUpdatePicker`, in Sending whatever the modes.
            SettingsPickerRow<MediaTrackUpdateMode>(
              title: context.l10n.trackingUpdateAfterWatching,
              value: updateMode,
              options: [for (final m in MediaTrackUpdateMode.values) (m, m.title)],
              onChanged: (m) {
                final manager = ref.read(mediaTrackingManagerProvider);
                if (manager != null) manager.updateMode = m;
              },
            ),
          ],
        ),
        SettingsGroup(
          header: context.l10n.trackingReceiving,
          hasLeading: false,
          footer: context.l10n.trackingReceivingFooter,
          children: [
            SettingsSwitchRow(
              title: context.l10n.trackingRefreshOnLibraryUpdate,
              value: refreshOnUpdate,
              onChanged: (v) => ref.read(refreshOnLibraryUpdateProvider.notifier).set(v),
            ),
            SettingsPickerRow<TrackerReadSyncMode>(
              title: context.l10n.trackingMarkReadFromTrackers,
              value: mode,
              options: [for (final m in TrackerReadSyncMode.values) (m, m.title)],
              onChanged: (m) => ref.read(readSyncModeProvider.notifier).set(m),
            ),
          ],
        ),
        if (connected.isNotEmpty) ...[
          SettingsGroup(
            header: context.l10n.trackingConnected,
            hasLeading: false,
            footer: context.l10n.trackingConnectedFooter,
            children: [for (final t in connected) _ConnectedCard(tracker: t, autoUpdate: autoUpdate)],
          ),
          if (widget.showsLibraryTracking)
            SettingsGroup(
              footer: context.l10n.trackingTrackLibraryFooter,
              children: [
                SettingsLabelRow(
                  title: context.l10n.trackingTrackYourLibrary,
                  leading: SfSymbol(
                    'link.badge.plus',
                    size: 17,
                    color: context.palette.readableAccent(context.palette.background),
                    fallback: CupertinoIcons.link,
                  ),
                  chevron: true,
                  onTap: () => openLibraryTracking(context),
                ),
              ],
            ),
        ],
        if (disconnected.isNotEmpty)
          SettingsGroup(
            header: connected.isEmpty ? context.l10n.trackingTrackers : context.l10n.trackingAvailable,
            hasLeading: false,
            footer: connected.isEmpty ? context.l10n.trackingTrackersFooter : null,
            children: [for (final t in disconnected) _DisconnectedRow(tracker: t, state: state, manager: manager)],
          ),
        // iOS `TVTrackingSection`, whatever the modes.
        const MediaTrackingSettingsSections(showsUpdatePicker: false),
        // iOS `HardcoverTrackingSection`: one compact row, logged in or not.
        SettingsGroup(
          header: context.l10n.trackingBooks,
          hasLeading: false,
          footer: context.l10n.trackingBooksFooter,
          children: [_HardcoverRow(state: state, manager: manager)],
        ),
        // iOS `NovelSiteTrackingSection`, shown only when Books and novels are on.
        if (ref.watch(modeProvider).flags.novels)
          SettingsGroup(
            header: context.l10n.trackingNovelSites,
            hasLeading: false,
            footer: context.l10n.trackingNovelSitesFooter,
            children: [for (final t in TrackerId.novelSiteTrackers) _NovelSiteRow(tracker: t, state: state, manager: manager)],
          ),
        if (comingSoon.isNotEmpty)
          SettingsGroup(
            header: context.l10n.trackingComingSoon,
            hasLeading: false,
            footer: context.l10n.trackingComingSoonFooter,
            children: [for (final t in comingSoon) _ComingSoonRow(tracker: t)],
          ),
        const SizedBox(height: Spacing.xl),
      ],
    );
  }
}

/// iOS `Label(error, systemImage: "exclamationmark.triangle.fill")` in footnote red, as a list row.
class _ErrorRow extends StatelessWidget {
  const _ErrorRow(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 14, color: CupertinoColors.systemRed),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(message, style: IosType.footnote.copyWith(color: CupertinoColors.systemRed))),
          ],
        ),
      );
}

/// A tracker still to come: its logo faded, the name in secondary text (iOS `TrackingSettingsView` "Coming soon").
class _ComingSoonRow extends StatelessWidget implements SettingsSeparatorInset {
  const _ComingSoonRow({required this.tracker});

  final TrackerId tracker;

  @override
  double get separatorInset => Spacing.l + 34 + 14;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      label: context.l10n.trackingComingSoonLabel(tracker.title),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 11),
        child: Row(
          children: [
            Opacity(
              opacity: 0.7,
              child: ColorFiltered(
                colorFilter: const ColorFilter.matrix(_saturation02),
                child: TrackerLogo(tracker: tracker, size: 34),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(tracker.title, style: IosType.body.copyWith(color: palette.secondaryText))),
          ],
        ),
      ),
    );
  }

  /// SwiftUI's `.saturation(0.2)` as a colour matrix (Rec. 709 luma weights).
  static const _saturation02 = <double>[
    0.3702, 0.5721, 0.0577, 0, 0, //
    0.1702, 0.7721, 0.0577, 0, 0, //
    0.1702, 0.5721, 0.2577, 0, 0, //
    0, 0, 0, 1, 0, //
  ];
}

/// iOS `HardcoverTrackingSection`: logo, name, "Logged in as …" (or not), and an inline Log out or Paste token.
class _HardcoverRow extends StatelessWidget implements SettingsSeparatorInset {
  const _HardcoverRow({required this.state, required this.manager});

  final TrackingState state;
  final TrackingManager manager;

  @override
  double get separatorInset => Spacing.l + 40 + 14;

  @override
  Widget build(BuildContext context) {
    const tracker = TrackerId.hardcover;
    if (!state.isLoggedIn(tracker)) {
      return _DisconnectedRow(tracker: tracker, state: state, manager: manager, action: context.l10n.trackingPasteToken);
    }
    final palette = context.palette;
    final account = state.accounts[tracker];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 18.5),
      child: Row(
        children: [
          const TrackerLogo(tracker: tracker, size: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tracker.title, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
                const SizedBox(height: 2),
                Text(
                  account == null || account.isEmpty ? context.l10n.trackingLoggedIn : context.l10n.trackingLoggedInAs(account),
                  style: IosType.caption.copyWith(color: palette.secondaryText),
                ),
              ],
            ),
          ),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 32),
            onPressed: () async {
              final ok = await confirmTracker(
                context,
                title: context.l10n.trackingLogOutOfHardcover,
                message: context.l10n.trackingLogOutHardcoverMessage,
                action: context.l10n.trackingLogOut,
              );
              if (ok) await manager.logOut(tracker);
            },
            child: Text(context.l10n.trackingLogOut, style: IosType.subheadline.semibold.copyWith(color: CupertinoColors.systemRed)),
          ),
        ],
      ),
    );
  }
}

/// iOS `NovelSiteTrackingSection.row`: logo, name, "Logged in", "Not logged in" or the expired warning, and a Log in or
/// Log out button; the login is the site's own page in a sheet.
class _NovelSiteRow extends StatelessWidget implements SettingsSeparatorInset {
  const _NovelSiteRow({required this.tracker, required this.state, required this.manager});

  final TrackerId tracker;
  final TrackingState state;
  final TrackingManager manager;

  @override
  double get separatorInset => Spacing.l + 40 + 14;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final loggedIn = state.isLoggedIn(tracker);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 18.5),
      child: Row(
        key: ValueKey('novelsite-row-${tracker.id}'),
        children: [
          TrackerLogo(tracker: tracker, size: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tracker.title, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
                const SizedBox(height: 2),
                if (loggedIn)
                  Text(context.l10n.trackingLoggedIn, style: IosType.caption.copyWith(color: palette.secondaryText))
                else if (state.expired.contains(tracker))
                  Row(
                    children: [
                      const Icon(CupertinoIcons.exclamationmark_circle_fill, size: 12, color: CupertinoColors.systemOrange),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          context.l10n.trackingLoginExpiredShort,
                          style: IosType.caption.copyWith(color: CupertinoColors.systemOrange),
                        ),
                      ),
                    ],
                  )
                else
                  Text(context.l10n.trackingNotLoggedIn, style: IosType.caption.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
          if (loggedIn)
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 32),
              onPressed: () async {
                final ok = await confirmTracker(
                  context,
                  title: context.l10n.trackingLogOutOf(tracker.title),
                  message: context.l10n.trackingNovelSitesLogOutMessage,
                  action: context.l10n.trackingLogOut,
                );
                if (ok) await manager.logOut(tracker);
              },
              child: Text(context.l10n.trackingLogOut, style: IosType.subheadline.semibold.copyWith(color: CupertinoColors.systemRed)),
            )
          else
            TrackerCapsuleButton(context.l10n.trackingLogIn, () => showNovelSiteLogin(context, tracker)),
        ],
      ),
    );
  }
}

class _ConnectedCard extends ConsumerWidget {
  const _ConnectedCard({required this.tracker, required this.autoUpdate});

  final TrackerId tracker;
  final bool autoUpdate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(trackingManagerProvider);
    final manager = ref.read(trackingManagerProvider.notifier);
    final account = state.accounts[tracker];
    final format = manager.client(tracker).scoreFormatLabel;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TrackerLogo(tracker: tracker, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tracker.title, style: IosType.headline.copyWith(color: palette.onSurface)),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(color: CupertinoColors.systemGreen, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            _accountText(context.l10n, account),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: IosType.caption.copyWith(color: palette.secondaryText),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(CupertinoIcons.checkmark_circle_fill, color: CupertinoColors.systemGreen, size: 22),
            ],
          ),
          const SizedBox(height: Spacing.m),
          Container(height: 0.5, color: palette.separator),
          if (format != null || tracker == TrackerId.aniList) _line(context, context.l10n.trackingScoreFormat, format ?? '100 point'),
          _line(context, context.l10n.trackingSync, autoUpdate ? context.l10n.trackingAfterEachChapter : context.l10n.trackingManual),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 32),
            alignment: Alignment.centerLeft,
            onPressed: () async {
              final ok = await confirmTracker(
                context,
                title: context.l10n.trackingLogOutOf(tracker.title),
                message: context.l10n.trackingLogOutMessage,
                action: context.l10n.trackingLogOut,
              );
              if (ok) await manager.logOut(tracker);
            },
            child: Text(context.l10n.trackingLogOut, style: IosType.subheadline.semibold.copyWith(color: CupertinoColors.systemRed)),
          ),
        ],
      ),
    );
  }

  /// iOS `accountText`: AniList shows its user id ("Logged in · user 123"), the others their name.
  String _accountText(L10n l10n, String? account) {
    if (account == null || account.isEmpty) return l10n.trackingLoggedIn;
    if (tracker == TrackerId.aniList) return l10n.trackingLoggedInDot(account);
    return l10n.trackingLoggedInAs(account);
  }

  Widget _line(BuildContext context, String title, String value) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s),
      child: Row(
        children: [
          Expanded(child: Text(title, style: IosType.subheadline.copyWith(color: palette.onSurface))),
          Text(value, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
        ],
      ),
    );
  }
}

class _DisconnectedRow extends StatelessWidget implements SettingsSeparatorInset {
  const _DisconnectedRow({required this.tracker, required this.state, required this.manager, this.action});

  final TrackerId tracker;
  final TrackingState state;
  final TrackingManager manager;
  final String? action;

  /// Under the name: the row inset, the 40-pt logo and its 14-pt gap.
  @override
  double get separatorInset => Spacing.l + 40 + 14;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final expired = state.expired.contains(tracker);
    final waiting = state.loggingIn == tracker;
    // In the in-app sheet (iOS) the row only spins, as native's ProgressView; in the browser it says where to go.
    final inBrowser = waiting && !manager.signsInInApp;
    // iOS: a List row (card colour) with `.padding(.vertical, 4)` on top of the row's own insets: 77 pt with the
    // 40-pt logo.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 18.5),
      child: Row(
        children: [
          TrackerLogo(tracker: tracker, size: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tracker.title, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
                const SizedBox(height: 2),
                if (expired)
                  Row(
                    children: [
                      const Icon(CupertinoIcons.exclamationmark_circle_fill, size: 12, color: CupertinoColors.systemOrange),
                      const SizedBox(width: 4),
                      Text(
                        tracker == TrackerId.hardcover ? context.l10n.trackingTokenExpired : context.l10n.trackingLoginExpiredShort,
                        style: IosType.caption.copyWith(color: CupertinoColors.systemOrange),
                      ),
                    ],
                  )
                else
                  Text(
                    inBrowser ? context.l10n.trackingFinishInBrowser : context.l10n.trackingNotLoggedIn,
                    style: IosType.caption.copyWith(color: palette.secondaryText),
                  ),
              ],
            ),
          ),
          if (waiting)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CupertinoActivityIndicator(),
                if (inBrowser) TrackerTextButton(context.l10n.commonCancel, manager.cancelBrowserLogin),
              ],
            )
          else
            TrackerCapsuleButton(action ?? context.l10n.trackingLogIn, () {
              if (tracker.loginKind == TrackerLoginKind.oauth) {
                manager.startBrowserLogin(tracker);
              } else {
                showTrackerLogin(context, tracker);
              }
            }),
        ],
      ),
    );
  }
}

/// iOS `ScoreSyncToggle`: "Sync my score with trackers", on unless turned off (`tracker_sync_personal_score`, the
/// plain preference the media tracking manager reads).
class _ScoreSyncToggle extends StatefulWidget {
  const _ScoreSyncToggle();

  static const prefKey = 'tracker_sync_personal_score';

  @override
  State<_ScoreSyncToggle> createState() => _ScoreSyncToggleState();
}

class _ScoreSyncToggleState extends State<_ScoreSyncToggle> {
  SharedPreferences? _prefs;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) setState(() => _prefs = prefs);
    });
  }

  @override
  Widget build(BuildContext context) => SettingsSwitchRow(
        title: context.l10n.trackingSyncMyScore,
        value: _prefs?.getBool(_ScoreSyncToggle.prefKey) ?? true,
        onChanged: _prefs == null
            ? null
            : (on) async {
                await _prefs!.setBool(_ScoreSyncToggle.prefKey, on);
                if (mounted) setState(() {});
              },
      );
}
