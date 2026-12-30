/// Add server (iOS `MediaServerAddSheet`): Jellyfin / Emby (address, username and password, then Sign in), a shared
/// folder (WebDAV or SMB: address, optional account; checked by listing its top folder), or a Suwayomi server for manga
/// (name, address, optional Basic auth account; Test connection asks the server its version).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import '../sources/sheet_frame.dart';
import 'jellyfin_hub.dart';
import 'server_widgets.dart';
import 'share_hub.dart';
import 'share_models.dart';
import 'suwayomi_hub.dart';

enum AddServerKind {
  jellyfin('Jellyfin / Emby'),
  webdav('WebDAV'),
  smb('SMB'),
  suwayomi('Suwayomi');

  const AddServerKind(this.title);
  final String title;
}

/// What the sheet opens with (Library's "sign in again" fills in the server's address and user).
class AddServerPrefill {
  const AddServerPrefill({this.kind = AddServerKind.jellyfin, this.address = '', this.username = '', this.name = ''});
  final AddServerKind kind;
  final String address;
  final String username;
  final String name;
}

Future<void> showAddServerSheet(BuildContext context, {AddServerPrefill prefill = const AddServerPrefill()}) =>
    showSourcesSheet<void>(
      context,
      title: context.l10n.serversAddServer,
      doneLabel: context.l10n.commonCancel,
      heightFactor: 0.92,
      builder: (_) => AddServerSheet(prefill: prefill),
    );

class AddServerSheet extends ConsumerStatefulWidget {
  const AddServerSheet({super.key, this.prefill = const AddServerPrefill()});
  final AddServerPrefill prefill;

  @override
  ConsumerState<AddServerSheet> createState() => _AddServerSheetState();
}

class _AddServerSheetState extends ConsumerState<AddServerSheet> {
  late AddServerKind _kind = widget.prefill.kind;
  late final _address = TextEditingController(text: widget.prefill.address);
  late final _username = TextEditingController(text: widget.prefill.username);
  late final _name = TextEditingController(text: widget.prefill.name);
  final _password = TextEditingController();
  final _addressFocus = FocusNode();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  var _signingIn = false;
  var _testing = false;
  String? _tested;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) (widget.prefill.address.isEmpty ? _addressFocus : _passwordFocus).requestFocus();
    });
  }

  @override
  void dispose() {
    for (final c in [_address, _username, _name, _password]) {
      c.dispose();
    }
    for (final f in [_addressFocus, _usernameFocus, _passwordFocus]) {
      f.dispose();
    }
    super.dispose();
  }

  bool get _isShare => _kind == AddServerKind.webdav || _kind == AddServerKind.smb;
  bool get _canSubmit =>
      _address.text.trim().isNotEmpty && !(_kind == AddServerKind.jellyfin && _username.text.isEmpty);

  String get _primaryTitle => switch (_kind) {
        AddServerKind.jellyfin => context.l10n.serversSignIn,
        AddServerKind.webdav || AddServerKind.smb => context.l10n.serversAddSharedFolder,
        AddServerKind.suwayomi => context.l10n.serversAddServer,
      };

  String get _intro => switch (_kind) {
        AddServerKind.jellyfin => context.l10n.serversIntroJellyfin,
        AddServerKind.webdav => context.l10n.serversIntroWebdav,
        AddServerKind.smb => context.l10n.serversIntroSmb,
        AddServerKind.suwayomi => suwayomiExplainer,
      };

  String get _example => switch (_kind) {
        AddServerKind.jellyfin => context.l10n.serversExampleAddresses('192.168.1.20:8096', 'https://media.example.com'),
        AddServerKind.webdav => context.l10n.serversExampleAddresses('https://nas.local:5006/video', '192.168.1.20/dav'),
        AddServerKind.smb => context.l10n.serversExampleAddresses('nas.local/Media', 'smb://192.168.1.20/Videos/Movies'),
        AddServerKind.suwayomi =>
          context.l10n.serversExampleSuwayomi('192.168.1.20:4567', 'http://my-pc.tailnet.ts.net:4567'),
      };

  Future<void> _testConnection() async {
    if (_testing) return;
    setState(() {
      _testing = true;
      _error = null;
      _tested = null;
    });
    try {
      final about = await ref
          .read(suwayomiHubProvider.notifier)
          .test(address: _address.text, username: _username.text, password: _password.text);
      if (mounted) setState(() => _tested = context.l10n.serversConnectedTo(about.name, about.version));
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _signIn() async {
    if (_signingIn || !_canSubmit) return;
    setState(() {
      _signingIn = true;
      _error = null;
    });
    try {
      switch (_kind) {
        case AddServerKind.jellyfin:
          await ref
              .read(jellyfinHubProvider.notifier)
              .add(address: _address.text, username: _username.text, password: _password.text);
        case AddServerKind.webdav:
          await ref
              .read(shareHubProvider.notifier)
              .add(kind: ShareKind.webdav, address: _address.text, username: _username.text, password: _password.text);
        case AddServerKind.smb:
          await ref
              .read(shareHubProvider.notifier)
              .add(kind: ShareKind.smb, address: _address.text, username: _username.text, password: _password.text);
        case AddServerKind.suwayomi:
          await ref
              .read(suwayomiHubProvider.notifier)
              .add(name: _name.text, address: _address.text, username: _username.text, password: _password.text);
      }
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      HapticFeedback.heavyImpact();
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final secondary = IosType.subheadline.copyWith(color: palette.secondaryText);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CupertinoSlidingSegmentedControl<AddServerKind>(
            groupValue: _kind,
            thumbColor: palette.primary,
            backgroundColor: palette.onSurface.withValues(alpha: 0.08),
            children: {
              for (final k in AddServerKind.values)
                k: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Text(
                    k.title,
                    style: IosType.footnote.semibold.copyWith(color: k == _kind ? palette.onPrimary : palette.onSurface),
                  ),
                ),
            },
            onValueChanged: (k) {
              if (k == null) return;
              setState(() {
                _kind = k;
                _error = null;
                _tested = null;
              });
            },
          ),
          const SizedBox(height: 14),
          if (_kind == AddServerKind.suwayomi) ...[
            const _SuwayomiExplainer(),
            const SizedBox(height: 14),
            ServerField(controller: _name, placeholder: context.l10n.serversNameOptional, textInputAction: TextInputAction.next, onSubmitted: (_) => _addressFocus.requestFocus()),
          ] else
            Text(_intro, style: secondary),
          const SizedBox(height: 14),
          ServerField(
            controller: _address,
            placeholder: _isShare ? context.l10n.serversFolderAddress : context.l10n.serversServerAddress,
            url: true,
            focusNode: _addressFocus,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _usernameFocus.requestFocus(),
          ),
          const SizedBox(height: 14),
          ServerField(
            controller: _username,
            placeholder: _kind == AddServerKind.jellyfin ? context.l10n.serversUsername : context.l10n.serversUsernameOptional,
            focusNode: _usernameFocus,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _passwordFocus.requestFocus(),
          ),
          const SizedBox(height: 14),
          ServerField(
            controller: _password,
            placeholder: context.l10n.serversPassword,
            obscure: true,
            focusNode: _passwordFocus,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _signIn(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(padding: EdgeInsets.only(top: 2), child: Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 14, color: warningColor)),
                const SizedBox(width: 6),
                Expanded(child: Text(_error!, style: IosType.footnote.copyWith(color: warningColor))),
              ],
            ),
          ],
          if (_tested != null && _kind == AddServerKind.suwayomi) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(CupertinoIcons.checkmark_circle_fill, size: 14, color: Color(0xFF34C759)),
                const SizedBox(width: 6),
                Expanded(child: Text(_tested!, style: IosType.footnote.copyWith(color: const Color(0xFF34C759)))),
              ],
            ),
          ],
          if (_kind == AddServerKind.suwayomi) ...[
            const SizedBox(height: 14),
            ServerButton(
              label: context.l10n.serversTestConnection,
              prominent: false,
              height: 44,
              busy: _testing,
              onPressed: _address.text.trim().isEmpty ? null : _testConnection,
            ),
          ],
          const SizedBox(height: 14),
          ServerButton(label: _primaryTitle, busy: _signingIn, onPressed: _canSubmit ? _signIn : null),
          const SizedBox(height: 14),
          Text(_example, style: IosType.caption.copyWith(color: palette.secondaryText)),
        ],
      ),
    );
  }
}

/// The plain sentence on why Suwayomi exists, with the setup guide link.
class _SuwayomiExplainer extends StatelessWidget {
  const _SuwayomiExplainer();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(suwayomiExplainer, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
        const SizedBox(height: 6),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => launchUrl(Uri.parse(suwayomiGuideUrl), mode: LaunchMode.externalApplication),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.arrow_up_right_square, size: 16, color: palette.readableAccent(palette.background)),
              const SizedBox(width: 6),
              Text(context.l10n.serversHowToSetUp, style: IosType.subheadline.semibold.copyWith(color: palette.readableAccent(palette.background))),
            ],
          ),
        ),
      ],
    );
  }
}

/// The Suwayomi explainer as a section footer for the pages that list servers.
class SuwayomiExplainer extends StatelessWidget {
  const SuwayomiExplainer({super.key});

  @override
  Widget build(BuildContext context) =>
      const Padding(padding: EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.l), child: _SuwayomiExplainer());
}
