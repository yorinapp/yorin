import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/account/account_models.dart';
import '../../../design/haptics.dart';
import '../../../design/theme.dart';
import '../../../l10n/l10n.dart';
import '../../settings/widgets/settings_group.dart';
import '../account_controller.dart';
import '../account_platform.dart';
import '../widgets/account_widgets.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../design/widgets/page_sheet.dart';
import '../../../design/widgets/sf_symbol.dart';

enum _Step { scan, confirm, approving, approved, failed }

/// The phone side (iOS `ApproveSignInView`): scan the code another device shows (or open its `yorin://login`
/// link), then approve.
class ApproveSignInScreen extends ConsumerStatefulWidget {
  const ApproveSignInScreen({super.key, this.code});

  /// A code from a `yorin://login` link: the screen starts at the confirmation.
  final String? code;

  @override
  ConsumerState<ApproveSignInScreen> createState() => _ApproveSignInScreenState();
}

class _ApproveSignInScreenState extends ConsumerState<ApproveSignInScreen> {
  String? _code;
  late _Step _step;
  DeviceLoginApproval? _approval;
  String _failure = '';

  @override
  void initState() {
    super.initState();
    _code = widget.code;
    _step = widget.code == null ? _Step.scan : _Step.confirm;
  }

  void _found(String text) {
    if (_step != _Step.scan) return;
    final found = DeviceLoginStart.codeFrom(text);
    setState(() {
      if (found != null) {
        Haptics.play(HapticEvent.success);
        _code = found;
        _step = _Step.confirm;
      } else {
        _failure = context.l10n.accountNotASignInCode;
        _step = _Step.failed;
      }
    });
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    _found(data?.text ?? '');
  }

  Future<void> _approve() async {
    final code = _code;
    if (code == null) return;
    setState(() => _step = _Step.approving);
    try {
      final approval = await ref.read(accountControllerProvider.notifier).approve(code);
      Haptics.play(HapticEvent.success);
      if (mounted) {
        setState(() {
          _approval = approval;
          _step = _Step.approved;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failure = accountErrorText(error);
          _step = _Step.failed;
        });
      }
    }
  }

  void _close() {
    ref.read(accountControllerProvider.notifier).clearPendingApproval();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.accountApproveASignIn),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        automaticallyImplyLeading: false,
        leading: CupertinoButton(padding: EdgeInsets.zero, onPressed: _close, child: Text(context.l10n.commonClose)),
      ),
      child: SafeArea(bottom: false, child: ListView(children: [_body()])),
    );
  }

  Widget _body() {
    final palette = context.palette;
    switch (_step) {
      case _Step.scan:
        final scanner = ref.watch(qrScannerBuilderProvider);
        return SettingsGroup(
          footer: context.l10n.accountApproveFooter,
          hasLeading: false,
          children: [
            if (scanner != null)
              SizedBox(height: 320, child: scanner(context, _found))
            else
              // `Label("The camera isn't available here.", systemImage: "camera.fill")` in secondary.
              AccountListRow(
                leading: SizedBox(
                  width: 29,
                  child: Center(child: Icon(CupertinoIcons.camera_fill, size: 21, color: palette.secondaryText)),
                ),
                leadingWidth: 29,
                spacing: 15,
                title: Text(
                  context.l10n.accountCameraUnavailable,
                  style: accountRowTitleStyle(context, color: palette.secondaryText),
                ),
              ),
            AccountListRow(
              title: Text(context.l10n.accountPasteCodeLink, style: accountRowTitleStyle(context, color: palette.primary)),
              onTap: _paste,
            ),
          ],
        );
      case _Step.confirm || _Step.approving:
        final name = ref.watch(accountControllerProvider).displayName;
        return AccountCard(
          child: Column(
            children: [
              SfSymbol(
                'person.badge.key.fill',
                size: 40,
                color: palette.primary,
                // Where iOS can't draw the symbol: a person with a key badge, hand-drawn from CupertinoIcons.
                placeholder: SizedBox(
                  width: 48,
                  height: 40,
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        top: 0,
                        child: Icon(CupertinoIcons.person_fill, size: 40, color: palette.primary),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Icon(CupertinoIcons.lock_fill, size: 18, color: palette.primary),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                context.l10n.accountSignInNewDevice,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: palette.onSurface),
              ),
              const SizedBox(height: 12),
              Text(
                context.l10n.accountSignInNewDeviceMessage(name),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: palette.secondaryText),
              ),
              const SizedBox(height: 12),
              // `.borderedProminent`, `.controlSize(.large)` and no border shape: a capsule on iOS 26.
              ProminentButton(title: context.l10n.accountApprove, capsule: true, busy: _step == _Step.approving, onPressed: _approve),
              CupertinoButton(onPressed: _close, child: Text(context.l10n.accountNotNow)),
            ],
          ),
        );
      case _Step.approved:
        final approval = _approval;
        final device = approval?.deviceName ?? '';
        return AccountCard(
          child: Column(
            children: [
              const Icon(CupertinoIcons.checkmark_circle_fill, size: 44, color: CupertinoColors.systemGreen),
              const SizedBox(height: 10),
              Text(
                device.isEmpty ? context.l10n.accountSignedIn : context.l10n.accountSignedInOn(device),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: palette.onSurface),
              ),
              if (approval?.pairCode case final pair?) ...[
                const SizedBox(height: 10),
                Text(
                  context.l10n.accountShouldShowPair(pair),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, color: palette.secondaryText),
                ),
              ],
              const SizedBox(height: 10),
              // `Button("Done").buttonStyle(.borderedProminent)`: the default control size.
              ProminentButton(title: context.l10n.commonDone, expand: false, regular: true, onPressed: _close),
            ],
          ),
        );
      case _Step.failed:
        return SettingsGroup(
          hasLeading: false,
          children: [
            AccountListRow(
              title: Text(_failure, style: accountRowTitleStyle(context, color: palette.secondaryText)),
            ),
            AccountListRow(
              title: Text(context.l10n.accountScanAgain, style: accountRowTitleStyle(context, color: palette.primary)),
              onTap: () => setState(() {
                _code = null;
                _step = _Step.scan;
              }),
            ),
          ],
        );
    }
  }
}

/// Opens `yorin://login?code=` links (a QR scanned with the camera app) as an approval while signed in (iOS
/// `accountLinks()`). Wrap the app's root under the navigator; it presents [ApproveSignInScreen] whenever
/// [AccountController.handleUrl] stores a pending code.
class AccountLinks extends ConsumerWidget {
  const AccountLinks({super.key, required this.navigatorKey, required this.child});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(accountControllerProvider.select((s) => s.pendingApprovalCode), (_, code) {
      final navigator = navigatorKey.currentState;
      if (code == null || navigator == null) return;
      unawaited(
        navigator
            .push(pageSheetRoute<void>((_) => ApproveSignInScreen(code: code)))
            .then((_) => ref.read(accountControllerProvider.notifier).clearPendingApproval()),
      );
    });
    return child;
  }
}
