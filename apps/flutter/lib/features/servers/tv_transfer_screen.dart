/// Settings › Send to TV (iOS `SendToTVView.swift`): scan the Yorin TV app's code (or paste its link), choose what to
/// send, and send it over the local network.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../design/haptics.dart';

import '../../design/theme.dart';
import '../account/account_platform.dart' show qrScannerBuilderProvider;
import '../../l10n/l10n.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'tv_transfer.dart';
import '../../design/widgets/yorin_page_route.dart';

enum _Step { scan, choose, sending, sent, failed }

/// Whether the live scanner can show (iOS `DataScannerViewController.isSupported && isAvailable`): not in the iOS
/// Simulator, which has no camera, so the page opens on "Paste the code's link" without asking for the camera.
final _scanningCameraProvider = FutureProvider<bool>((ref) async {
  if (kIsWeb) return false;
  if (defaultTargetPlatform != TargetPlatform.iOS) return true;
  try {
    return (await DeviceInfoPlugin().iosInfo).isPhysicalDevice;
  } catch (_) {
    return false;
  }
});

class SendToTvScreen extends ConsumerStatefulWidget {
  const SendToTvScreen({super.key});

  @override
  ConsumerState<SendToTvScreen> createState() => _SendToTvScreenState();
}

class _SendToTvScreenState extends ConsumerState<SendToTvScreen> {
  var _step = _Step.scan;
  var _choice = const TvTransferChoice();
  TvTransferInvite? _invite;
  String _error = '';
  String _footer = TvTransferSender.footerText(malLoggedIn: false);

  void _found(String text) {
    if (_step != _Step.scan) return;
    final invite = TvTransferInvite.parse(text);
    if (invite == null) {
      setState(() {
        _step = _Step.failed;
        _error = context.l10n.serversNotTvCode;
      });
      return;
    }
    setState(() {
      _invite = invite;
      _step = _Step.choose;
    });
    ref.read(tvTransferSourceProvider)?.footer().then((value) {
      if (mounted) setState(() => _footer = value);
    }, onError: (Object _) {});
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    _found(data?.text ?? '');
  }

  Future<void> _send() async {
    final invite = _invite;
    final source = ref.read(tvTransferSourceProvider);
    if (invite == null) return;
    if (source == null) {
      setState(() {
        _step = _Step.failed;
        _error = context.l10n.serversSendingUnavailable;
      });
      return;
    }
    setState(() => _step = _Step.sending);
    try {
      final payload = await TvTransferSender.payload(source, _choice);
      await TvTransferSender.send(payload, invite);
      Haptics.play(HapticEvent.success);
      if (mounted) setState(() => _step = _Step.sent);
    } on Object catch (error) {
      Haptics.play(HapticEvent.failure);
      if (mounted) {
        setState(() {
          _step = _Step.failed;
          _error = '$error';
        });
      }
    }
  }

  Widget _toggle(String title, bool value, TvTransferChoice Function(bool) update) =>
      SettingsSwitchRow(title: title, value: value, onChanged: (v) => setState(() => _choice = update(v)));

  @override
  Widget build(BuildContext context) {
    final scanner = ref.watch(qrScannerBuilderProvider);
    final List<Widget> children;
    switch (_step) {
      case _Step.scan:
        // iOS: one section, the scanner (when there is a camera) over a plain "Paste the code's link" button, and
        // the footer.
        final camera = ref.watch(_scanningCameraProvider).value ?? false;
        children = [
          SettingsGroup(
            hasLeading: false,
            footer: context.l10n.serversTvScanFooter,
            children: [
              if (scanner != null && camera) SizedBox(height: 320, child: scanner(context, _found)),
              SettingsButtonRow(title: context.l10n.serversPasteLink, onTap: _paste),
            ],
          ),
        ];
      case _Step.choose:
        children = [
          SettingsGroup(
            header: context.l10n.serversSendTo(_invite?.host ?? ''),
            hasLeading: false,
            footer: _footer,
            children: [
              _toggle(context.l10n.serversSendLibrary, _choice.library, (v) => _choice.copyWith(library: v)),
              _toggle(context.l10n.serversSendTrackers, _choice.trackers, (v) => _choice.copyWith(trackers: v)),
              _toggle(context.l10n.serversSendAddons, _choice.addons, (v) => _choice.copyWith(addons: v)),
              _toggle(context.l10n.serversSendMediaSources, _choice.mediaSources, (v) => _choice.copyWith(mediaSources: v)),
              _toggle(context.l10n.serversSendMangaSources, _choice.mangaSources, (v) => _choice.copyWith(mangaSources: v)),
            ],
          ),
          SettingsGroup(
            hasLeading: false,
            children: [SettingsButtonRow(title: context.l10n.serversSend, onTap: _choice.isEmpty ? null : _send)],
          ),
        ];
      case _Step.sending:
        children = [
          SettingsGroup(
            hasLeading: false,
            children: [
              SettingsRowBody(
                minHeight: SettingsMetrics.rowHeight,
                child: Row(children: [const CupertinoActivityIndicator(), const SizedBox(width: 12), Text(context.l10n.serversSending)]),
              ),
            ],
          ),
        ];
      case _Step.sent:
        // `Label("Sent. Finish on the TV.", systemImage: "checkmark.circle.fill")` in the tint.
        final tint = context.palette.primary;
        children = [
          SettingsGroup(
            children: [
              SettingsLabelRow(
                title: context.l10n.serversSent,
                leading: Icon(CupertinoIcons.checkmark_circle_fill, size: 21, color: tint),
              ),
            ],
          ),
        ];
      case _Step.failed:
        children = [
          SettingsGroup(
            hasLeading: false,
            children: [
              SettingsRowBody(
                minHeight: SettingsMetrics.rowHeight,
                child: Text(
                  context.l10n.serversTransferFailed(_error),
                  style: TextStyle(fontSize: SettingsMetrics.titleSize, color: CupertinoColors.systemRed.resolveFrom(context)),
                ),
              ),
              SettingsButtonRow(title: context.l10n.serversScanAgain, onTap: () => setState(() => _step = _Step.scan)),
            ],
          ),
        ];
    }
    // iOS: a `List` with an inline title and neither `.themedBackground()` nor `.themedRows()`.
    return SettingsPage(title: context.l10n.serversSendToTv, systemColors: true, children: children);
  }
}

Future<void> openSendToTv(BuildContext context) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const SendToTvScreen()));
