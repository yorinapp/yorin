/// The media tracking's settings: "Update trackers after watching", the Movies & TV logins (Trakt: a browser and a
/// pasted code; Simkl: a device code) and the entries to "Track your library". The Tracking settings page of the
/// tracking package (P9) embeds [MediaTrackingSettingsSections]; [openMediaTrackingSettings] opens it from the
/// tracking sheet (override [mediaTrackingSettingsLauncherProvider] to open that page instead).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../data/tracking/tracking_manager.dart' show trackerWebAuthProvider;
import '../../design/haptics.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../tracking/tracker_form_sheet.dart';
import '../tracking/tracking_widgets.dart' show TrackerCapsuleButton;
import '../settings/widgets/settings_controls.dart' show SettingsPickerRow;
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'anime_list_import_view.dart';
import 'media_tracking_providers.dart';
import 'simkl_client.dart';
import 'tracker_logins.dart';
import 'tracker_models.dart';
import 'tracker_widgets.dart';
import 'trakt_client.dart';
import 'tv_list_import.dart';
import '../../l10n/l10n.dart';

/// Opens the Tracking settings page: null opens this package's own [MediaTrackingSettingsPage].
final mediaTrackingSettingsLauncherProvider = Provider<void Function(BuildContext context)?>((ref) => null);

void openMediaTrackingSettings(BuildContext context) {
  final launcher = ProviderScope.containerOf(context).read(mediaTrackingSettingsLauncherProvider);
  if (launcher != null) {
    launcher(context);
    return;
  }
  pushSettingsPage(context, context.l10n.mediaTracking, const MediaTrackingSettingsPage());
}

/// This package's own Tracking page: the sections below.
class MediaTrackingSettingsPage extends StatelessWidget {
  const MediaTrackingSettingsPage({super.key});

  @override
  Widget build(BuildContext context) => SettingsPage(
        title: context.l10n.mediaTracking,
        children: const [MediaTrackingSettingsSections(), TrackYourLibrarySections()],
      );
}

/// "Update trackers after watching" and the Movies & TV logins (iOS `TVTrackingSection`).
class MediaTrackingSettingsSections extends ConsumerStatefulWidget {
  const MediaTrackingSettingsSections({super.key, this.showsUpdatePicker = true});

  /// Off where the page already has the picker (Settings › Tracking puts it in Sending, as iOS does).
  final bool showsUpdatePicker;

  @override
  ConsumerState<MediaTrackingSettingsSections> createState() => _MediaTrackingSettingsSectionsState();
}

class _MediaTrackingSettingsSectionsState extends ConsumerState<MediaTrackingSettingsSections> {
  MediaTracker? _loggingIn;
  String? _error;

  /// Trakt in the in-app sign-in sheet (iOS `logInToTrakt(with: webAuthenticationSession)`, redirect
  /// `tachiyomi://trakt-auth`); closing it cancels silently. Without the sheet (not iOS) the browser opens and the
  /// app's link handler finishes the login. Simkl opens its device-code sheet.
  Future<void> _logIn(MediaTracker tracker) async {
    if (tracker == MediaTracker.simkl) {
      await showTrackerFormSheet<void>(context, (_) => const SimklDeviceLoginSheet());
      return;
    }
    final sheet = ref.read(trackerWebAuthProvider);
    setState(() => _loggingIn = tracker);
    try {
      final client = await ref.read(traktClientProvider.future);
      final url = await client.startLogin(oob: false);
      if (sheet == null) {
        if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
          throw TrackerApiError(currentL10n().mediaCouldNotOpenBrowserTrakt);
        }
      } else {
        final callback = await sheet(url, TraktRequests.redirectScheme);
        if (callback != null) {
          await client.finishLoginFromRedirect(callback);
          didLogInToTvTracker(ref, MediaTracker.trakt);
        }
      }
      if (mounted) setState(() => _error = null);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loggingIn = null);
    }
  }

  Future<void> _confirmLogOut(MediaTracker tracker) async {
    final choice = await showActionSheet(
      context,
      title: context.l10n.mediaLogOutOf(tracker.title),
      message: context.l10n.mediaLogOutMessage,
      actions: [(context.l10n.mediaLogOut, true)],
    );
    if (choice == null) return;
    switch (tracker) {
      case MediaTracker.trakt:
        await (await ref.read(traktClientProvider.future)).logOut();
      case MediaTracker.simkl:
        await (await ref.read(simklClientProvider.future)).logOut();
      default:
        break;
    }
    ref.read(trackerLoginsProvider).clearExpired(tracker);
    ref.read(mediaTrackingManagerProvider)?.bump();
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(mediaTrackingManagerProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showsUpdatePicker) const MediaTrackUpdatePicker(),
        if (manager != null)
          SettingsGroup(
            hasLeading: false,
            header: context.l10n.mediaMoviesTvHeader,
            footer: context.l10n.mediaTvTrackersFooter,
            children: [
              for (final tracker in MediaTracker.tvTrackers)
                TvTrackerRow(
                  tracker: tracker,
                  loggingIn: _loggingIn == tracker,
                  onLogIn: () => _logIn(tracker),
                  onLogOut: () => _confirmLogOut(tracker),
                  onPasteCode: () => showTrackerFormSheet<void>(context, (_) => const TraktCodeLoginSheet()),
                ),
              if (_error != null) TrackerFormErrorRow(_error!),
            ],
          ),
      ],
    );
  }
}

/// Trakt or Simkl logged in: forgets the expired mark (iOS `tv.onLoggedIn` → `clearExpiredLogin`) and refreshes.
void didLogInToTvTracker(WidgetRef ref, MediaTracker tracker) {
  ref.read(trackerLoginsProvider).clearExpired(tracker);
  ref.read(mediaTrackingManagerProvider)?.bump();
}

/// "Update trackers after watching": Always, Ask or Never.
class MediaTrackUpdatePicker extends ConsumerWidget {
  const MediaTrackUpdatePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(mediaTrackUpdateModeProvider);
    return SettingsGroup(
      hasLeading: false,
      footer: context.l10n.mediaUpdateModeFooter,
      children: [
        // A menu `Picker` (`MediaTrackingChips.swift:290`).
        SettingsPickerRow<MediaTrackUpdateMode>(
          title: context.l10n.mediaUpdateTrackersAfterWatching,
          value: mode,
          options: [for (final m in MediaTrackUpdateMode.values) (m, m.title)],
          onChanged: (picked) {
            final manager = ref.read(mediaTrackingManagerProvider);
            if (manager != null) manager.updateMode = picked;
          },
        ),
      ],
    );
  }
}

/// iOS `TVTrackingSection.row`: the 40-pt logo, the name, "Logged in as …", the orange expired label or "Not logged
/// in", and a capsule Log in (a spinner while logging in) or a red Log out; "Paste a code instead" under Trakt.
class TvTrackerRow extends ConsumerWidget implements SettingsSeparatorInset {
  const TvTrackerRow({
    super.key,
    required this.tracker,
    required this.loggingIn,
    required this.onLogIn,
    required this.onLogOut,
    required this.onPasteCode,
  });

  final MediaTracker tracker;
  final bool loggingIn;
  final VoidCallback onLogIn;
  final VoidCallback onLogOut;
  final VoidCallback onPasteCode;

  /// Under the name: the row inset, the 40-pt logo and its 14-pt gap.
  @override
  double get separatorInset => Spacing.l + 40 + 14;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(mediaTrackingRevisionProvider);
    final palette = context.palette;
    final loggedIn = ref.watch(tvTrackerLoggedInProvider(tracker));
    final expired = !loggedIn && ref.watch(tvTrackerExpiredProvider(tracker));
    final name = switch (tracker) {
      MediaTracker.trakt => ref.watch(traktClientProvider).value?.username,
      MediaTracker.simkl => ref.watch(simklClientProvider).value?.username,
      _ => null,
    };
    final showsPasteCode = tracker == MediaTracker.trakt && !loggedIn && !loggingIn;
    // A List row with `.padding(.vertical, 4)` on top of the row's own insets; the VStack's 8-pt spacing above
    // "Paste a code instead".
    return Semantics(
      identifier: 'tv-tracker-${tracker.shortName}',
      container: true,
      child: Padding(
        padding: EdgeInsets.fromLTRB(Spacing.l, 18.5, Spacing.l, showsPasteCode ? 14 : 18.5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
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
                        Text(
                          name == null || name.isEmpty ? context.l10n.mediaLoggedIn : context.l10n.mediaLoggedInAs(name),
                          style: IosType.caption.copyWith(color: palette.secondaryText),
                        )
                      else if (expired)
                        Row(
                          children: [
                            const Icon(
                              CupertinoIcons.exclamationmark_circle_fill,
                              size: 12,
                              color: CupertinoColors.systemOrange,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              context.l10n.mediaLoginExpiredShort,
                              style: IosType.caption.copyWith(color: CupertinoColors.systemOrange),
                            ),
                          ],
                        )
                      else
                        Text(context.l10n.mediaNotLoggedIn, style: IosType.caption.copyWith(color: palette.secondaryText)),
                    ],
                  ),
                ),
                if (loggingIn)
                  const CupertinoActivityIndicator()
                else if (loggedIn)
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 32),
                    onPressed: onLogOut,
                    child: Text(context.l10n.mediaLogOut, style: IosType.subheadline.semibold.copyWith(color: CupertinoColors.systemRed)),
                  )
                else
                  TrackerCapsuleButton(context.l10n.mediaLogIn, onLogIn),
              ],
            ),
            if (showsPasteCode)
              CupertinoButton(
                padding: const EdgeInsets.only(top: 8),
                minimumSize: Size.zero,
                onPressed: onPasteCode,
                child: Text(context.l10n.mediaPasteCodeInstead, style: IosType.footnote.copyWith(color: palette.primary)),
              ),
          ],
        ),
      ),
    );
  }
}

/// iOS `TraktCodeLoginSheet`: opens Trakt's authorize page with the out-of-band redirect, then takes the code it shows.
class TraktCodeLoginSheet extends ConsumerStatefulWidget {
  const TraktCodeLoginSheet({super.key});

  @override
  ConsumerState<TraktCodeLoginSheet> createState() => _TraktCodeLoginSheetState();
}

class _TraktCodeLoginSheetState extends ConsumerState<TraktCodeLoginSheet> {
  final _code = TextEditingController();
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final client = await ref.read(traktClientProvider.future);
      await launchUrl(await client.startLogin(oob: true), mode: LaunchMode.externalApplication);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _submit() async {
    if (_working || _code.text.trim().isEmpty) return;
    setState(() => _working = true);
    try {
      final client = await ref.read(traktClientProvider.future);
      await client.finishLogin(code: _code.text);
      didLogInToTvTracker(ref, MediaTracker.trakt);
      Haptics.play(HapticEvent.success);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TrackerFormSheet(
      title: context.l10n.mediaLogInToTrakt,
      action: context.l10n.mediaLogIn,
      working: _working,
      onAction: _code.text.trim().isEmpty ? null : _submit,
      children: [
        SettingsGroup(
          hasLeading: false,
          footer: context.l10n.mediaTraktCodeFooter,
          children: [TrackerFormLinkRow(label: context.l10n.mediaOpenTraktForCode, icon: CupertinoIcons.compass, onTap: _open)],
        ),
        SettingsGroup(
          hasLeading: false,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 4),
              child: CupertinoTextField(
                key: const ValueKey('trakt-code'),
                controller: _code,
                placeholder: context.l10n.mediaCode,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.go,
                decoration: null,
                padding: const EdgeInsets.symmetric(vertical: 12),
                style: IosType.body.copyWith(color: palette.onSurface, fontFamily: 'Menlo'),
                placeholderStyle: IosType.body.copyWith(color: palette.secondaryText, fontFamily: 'Menlo'),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
              ),
            ),
            if (_error != null) TrackerFormErrorRow(_error!),
          ],
        ),
      ],
    );
  }
}

/// iOS `SimklDeviceLoginSheet`: Simkl's OAuth 2.0 device login. Shows the code, opens simkl.com/pin and polls until it
/// is approved; an expired code starts again with a fresh one, a declined one stops, other errors retry after 5 s.
class SimklDeviceLoginSheet extends ConsumerStatefulWidget {
  const SimklDeviceLoginSheet({super.key, this.retryDelay = const Duration(seconds: 5)});

  final Duration retryDelay;

  @override
  ConsumerState<SimklDeviceLoginSheet> createState() => _SimklDeviceLoginSheetState();
}

class _SimklDeviceLoginSheetState extends ConsumerState<SimklDeviceLoginSheet> {
  SimklDeviceCode? _pin;
  String? _error;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }

  /// Requests a code and polls it every `interval` seconds (5 more after each `slow_down`); restarts when the code
  /// expires, stops when the user declines.
  Future<void> _run() async {
    while (!_closed) {
      try {
        final client = await ref.read(simklClientProvider.future);
        final pin = await client.requestDeviceCode();
        if (_closed) return;
        setState(() {
          _pin = pin;
          _error = null;
        });
        var interval = pin.interval < 1 ? 1 : pin.interval;
        final deadline = DateTime.now().add(Duration(seconds: pin.expiresIn));
        var expired = false;
        while (!_closed && !expired && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(Duration(seconds: interval));
          if (_closed) return;
          switch (await client.pollDeviceCode(pin.deviceCode)) {
            case SimklToken():
              if (_closed) return;
              didLogInToTvTracker(ref, MediaTracker.simkl);
              Haptics.play(HapticEvent.success);
              if (mounted) Navigator.of(context).pop();
              return;
            case SimklPending():
              break;
            case SimklSlowDown():
              interval += 5;
            case SimklExpired():
              expired = true;
            case SimklDenied():
              if (_closed) return;
              setState(() {
                _pin = null;
                _error = context.l10n.mediaSimklDeclined;
              });
              return;
          }
        }
      } on Object catch (e) {
        if (_closed) return;
        setState(() {
          _pin = null;
          _error = '$e';
        });
        await Future<void>.delayed(widget.retryDelay);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final pin = _pin;
    final error = _error;
    final List<Widget> content;
    if (pin != null) {
      content = [
        Text(context.l10n.mediaApproveOnSimkl, style: IosType.headline.copyWith(color: palette.onSurface)),
        const SizedBox(height: 20),
        Semantics(
          identifier: 'simkl-pin',
          // `.textSelection(.enabled)`.
          child: SelectableRegion(
            selectionControls: cupertinoTextSelectionHandleControls,
            contextMenuBuilder: (context, state) => CupertinoAdaptiveTextSelectionToolbar.buttonItems(
              buttonItems: state.contextMenuButtonItems,
              anchors: state.contextMenuAnchors,
            ),
            child: Text(
              pin.userCode,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 40, fontWeight: FontWeight.w700, fontFamily: 'Menlo', color: palette.onSurface),
            ),
          ),
        ),
        const SizedBox(height: 20),
        TrackerCapsuleButton(
          context.l10n.mediaOpenSimklPin,
          () => launchUrl(Uri.parse(pin.verificationUrl), mode: LaunchMode.externalApplication),
        ),
        const SizedBox(height: 20),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CupertinoActivityIndicator(),
            const SizedBox(width: 8),
            Text(context.l10n.mediaWaitingForSimkl, style: IosType.footnote.copyWith(color: palette.secondaryText)),
          ],
        ),
      ];
    } else if (error != null) {
      content = [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 17, color: CupertinoColors.systemRed),
            const SizedBox(width: 6),
            Flexible(child: Text(error, style: IosType.body.copyWith(color: CupertinoColors.systemRed))),
          ],
        ),
      ];
    } else {
      content = const [CupertinoActivityIndicator()];
    }
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.mediaLogInToSimkl),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        automaticallyImplyLeading: false,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
      ),
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: content),
          ),
        ),
      ),
    );
  }
}

/// The "Track your library" entries for anime and Movies & TV (the manga half is the tracking package's).
class TrackYourLibrarySections extends StatelessWidget {
  const TrackYourLibrarySections({super.key});

  @override
  Widget build(BuildContext context) => const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [AnimeListImportSections(), TvListImportSections()],
      );
}
