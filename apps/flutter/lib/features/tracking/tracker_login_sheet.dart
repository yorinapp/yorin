/// The in-app login form: username and password (Kitsu, MangaUpdates, as J2K's `TrackLoginDialog`), a pasted API
/// token (Hardcover) or a server address and account (Komga, Kavita, Suwayomi). The password goes only to the
/// tracker; Kitsu keeps a token, MangaUpdates a session, the others what the form holds, in the secure store.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/tracking/clients/hardcover.dart';
import '../../data/tracking/tracker_client.dart';
import '../../data/tracking/tracker_id.dart';
import '../../data/tracking/tracker_models.dart';
import '../../data/tracking/tracking_manager.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/haptics.dart';
import '../../l10n/l10n.dart';
import '../settings/widgets/settings_group.dart';
import 'tracker_form_sheet.dart';
import 'tracking_widgets.dart';
import '../../design/widgets/bottom_inset.dart';

Future<void> showTrackerLogin(BuildContext context, TrackerId tracker) => tracker == TrackerId.hardcover
    ? showTrackerFormSheet<void>(context, (_) => const HardcoverTokenSheet())
    // iOS `.formSheetSizing()`: a full-height page sheet (a form sheet on iPad), as the Hardcover one.
    : showTrackerFormSheet<void>(
        context,
        (sheet) => ColoredBox(
          color: sheet.palette.background,
          child: DefaultTextStyle(
            style: IosType.body.copyWith(color: sheet.palette.onSurface),
            child: SafeArea(top: false, child: TrackerLoginSheet(tracker: tracker)),
          ),
        ),
      );

/// iOS `HardcoverTokenSheet`: "Get your token" opens Hardcover's key form with the scopes ticked; the pasted token is
/// checked with `me` before it is kept.
class HardcoverTokenSheet extends ConsumerStatefulWidget {
  const HardcoverTokenSheet({super.key});

  @override
  ConsumerState<HardcoverTokenSheet> createState() => _HardcoverTokenSheetState();
}

class _HardcoverTokenSheetState extends ConsumerState<HardcoverTokenSheet> {
  final _token = TextEditingController();
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_working || Hardcover.cleanToken(_token.text).isEmpty) return;
    setState(() => _working = true);
    try {
      // `logInWithFields` also clears the expired login, as native's `clearExpiredLogin(.hardcover)`.
      await ref.read(trackingManagerProvider.notifier).logInWithFields(TrackerId.hardcover, {'token': _token.text});
      Haptics.play(HapticEvent.success);
      if (mounted) Navigator.of(context).pop();
    } on TrackerException catch (e) {
      if (mounted) setState(() => _error = e.message);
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
      title: context.l10n.trackingLogInToHardcover,
      action: context.l10n.trackingLogIn,
      working: _working,
      onAction: Hardcover.cleanToken(_token.text).isEmpty ? null : _submit,
      children: [
        SettingsGroup(
          hasLeading: false,
          footer: context.l10n.trackingHardcoverTokenFooter,
          children: [
            TrackerFormLinkRow(
              label: context.l10n.trackingGetYourToken,
              icon: CupertinoIcons.compass,
              onTap: () => launchUrl(Uri.parse(Hardcover.tokenUrl), mode: LaunchMode.externalApplication),
            ),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 4),
              child: CupertinoTextField(
                key: const ValueKey('hardcover-token'),
                controller: _token,
                placeholder: context.l10n.trackingApiToken,
                obscureText: true,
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

class TrackerLoginSheet extends ConsumerStatefulWidget {
  const TrackerLoginSheet({super.key, required this.tracker});
  final TrackerId tracker;

  @override
  ConsumerState<TrackerLoginSheet> createState() => _TrackerLoginSheetState();
}

class _TrackerLoginSheetState extends ConsumerState<TrackerLoginSheet> {
  late final List<LoginField> _fields = ref.read(trackingManagerProvider.notifier).client(widget.tracker).loginFields;
  late final Map<String, TextEditingController> _controllers = {for (final f in _fields) f.key: TextEditingController()};
  late final List<FocusNode> _focus = [for (final _ in _fields) FocusNode()];
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final f in _focus) {
      f.dispose();
    }
    super.dispose();
  }

  /// Fields the form needs filled before it can be sent (everything but the ones marked optional).
  bool get _complete => [
        for (final f in _fields)
          if (!f.optional) _controllers[f.key]!.text.trim().isNotEmpty,
      ].every((ok) => ok);

  Future<void> _logIn() async {
    if (_working || !_complete) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await ref.read(trackingManagerProvider.notifier).logInWithFields(widget.tracker, {
        for (final f in _fields) f.key: _controllers[f.key]!.text,
      });
      if (mounted) Navigator.of(context).pop();
    } on TrackerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  String get _caption => switch (widget.tracker) {
        TrackerId.kitsu => context.l10n.trackingKitsuCaption,
        TrackerId.mangaUpdates => context.l10n.trackingMangaUpdatesCaption,
        TrackerId.hardcover => context.l10n.trackingHardcoverCaption,
        TrackerId.komga => context.l10n.trackingKomgaCaption,
        TrackerId.kavita => context.l10n.trackingKavitaCaption,
        TrackerId.suwayomi => context.l10n.trackingSuwayomiCaption,
        _ => '',
      };

  /// The server forms show each field's label in front; the account forms only a placeholder, as iOS.
  bool get _labelled => widget.tracker.loginKind == TrackerLoginKind.server;

  Iterable<String>? _autofill(LoginField field) {
    if (field.secret) return const [AutofillHints.password];
    if (widget.tracker.usesPasswordLogin) return const [AutofillHints.username];
    return null;
  }

  Uri? get _helpUrl => switch (widget.tracker) {
        TrackerId.kitsu => Uri.parse('https://kitsu.app/'),
        TrackerId.mangaUpdates => Uri.parse('https://www.mangaupdates.com/register.html'),
        TrackerId.hardcover => Uri.parse(Hardcover.tokenUrl),
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final help = _helpUrl;
    // `interactiveDismissDisabled(working)`.
    return PopScope(
      canPop: !_working,
      child: _body(context, palette, help),
    );
  }

  Widget _body(BuildContext context, Palette palette, Uri? help) {
    return Column(
      children: [
        TrackerSheetBar(
          title: context.l10n.trackingLogIn,
          leading: TrackerTextButton(context.l10n.commonCancel, () => Navigator.of(context).pop()),
          trailing: _working
              ? const CupertinoActivityIndicator()
              : TrackerTextButton(context.l10n.trackingLogIn, _complete ? _logIn : null, bold: true),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(top: Spacing.s, bottom: Spacing.xxl).plusBottomInset(context),
            children: [
              GroupedSection(children: [
                Padding(
                  padding: const EdgeInsets.all(Spacing.l),
                  child: Row(
                    children: [
                      TrackerLogo(tracker: widget.tracker, size: 44),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.tracker.title, style: IosType.headline.copyWith(color: palette.onSurface)),
                            const SizedBox(height: 2),
                            Text(_caption, style: IosType.caption.copyWith(color: palette.secondaryText)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ]),
              GroupedSection(children: [
                for (final (index, field) in _fields.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 4),
                    // iOS `TrackerLoginSheet`: placeholder-only fields with AutoFill, the first focused on appear;
                    // Return moves to the next field and logs in from the last. The server forms keep their labels.
                    child: CupertinoTextField(
                      controller: _controllers[field.key],
                      focusNode: _focus[index],
                      autofocus: index == 0,
                      placeholder: _labelled ? (field.hint ?? field.label) : field.label,
                      obscureText: field.secret,
                      autocorrect: false,
                      enableSuggestions: !field.secret,
                      autofillHints: _autofill(field),
                      textInputAction: index < _fields.length - 1 ? TextInputAction.next : TextInputAction.go,
                      keyboardType: switch (field.keyboard) {
                        LoginKeyboard.email => TextInputType.emailAddress,
                        LoginKeyboard.url => TextInputType.url,
                        LoginKeyboard.text => TextInputType.text,
                      },
                      prefix: _labelled
                          ? SizedBox(
                              width: 110,
                              child: Text(field.label, style: IosType.body.copyWith(color: palette.onSurface)),
                            )
                          : null,
                      decoration: null,
                      style: IosType.body.copyWith(color: palette.onSurface),
                      placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) {
                        if (index < _fields.length - 1) {
                          _focus[index + 1].requestFocus();
                        } else {
                          _logIn();
                        }
                      },
                    ),
                  ),
              ]),
              if (help != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.l),
                  child: GestureDetector(
                    onTap: () => launchUrl(help, mode: LaunchMode.externalApplication),
                    child: Text(
                      widget.tracker == TrackerId.hardcover
                          ? context.l10n.trackingGetTokenOnHardcover
                          : context.l10n.trackingNoAccountSignUp(widget.tracker.title),
                      style: IosType.footnote.copyWith(color: palette.primary),
                    ),
                  ),
                ),
              if (_error != null) TrackerErrorLine(_error!),
            ],
          ),
        ),
      ],
    );
  }
}
