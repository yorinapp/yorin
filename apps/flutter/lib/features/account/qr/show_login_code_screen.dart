import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/account/account_models.dart';
import '../../../design/haptics.dart';
import '../../../design/theme.dart';
import '../../../l10n/l10n.dart';
import '../account_controller.dart';
import '../account_platform.dart';
import '../widgets/account_widgets.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/yorin_nav_bar.dart';

enum _Status { loading, waiting, signingIn, expired, failed }

/// "Sign in with another phone" on this device (iOS `ShowLoginCodeView`): shows a `yorin://login?code=` QR and the
/// pair code, and waits (polling every 2 s, up to the code's 5 minutes) for a signed-in phone to approve it.
class ShowLoginCodeScreen extends ConsumerStatefulWidget {
  const ShowLoginCodeScreen({super.key});

  @override
  ConsumerState<ShowLoginCodeScreen> createState() => _ShowLoginCodeScreenState();
}

class _ShowLoginCodeScreenState extends ConsumerState<ShowLoginCodeScreen> {
  DeviceLoginStart? _start;
  _Status _status = _Status.loading;
  String _failure = '';
  int _attempt = 0;
  Timer? _clock;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run(_attempt));
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _status == _Status.waiting) setState(() {});
    });
  }

  @override
  void dispose() {
    _attempt++;
    _clock?.cancel();
    super.dispose();
  }

  bool _live(int attempt) => mounted && attempt == _attempt;

  Future<void> _run(int attempt) async {
    final account = ref.read(accountControllerProvider.notifier);
    setState(() {
      _status = _Status.loading;
      _start = null;
    });
    try {
      final start = await account.startDeviceLogin();
      if (!_live(attempt)) return;
      setState(() {
        _start = start;
        _status = _Status.waiting;
      });
      while (_live(attempt)) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!_live(attempt)) return;
        if (DateTime.now().isAfter(start.expiresAt.add(const Duration(seconds: 5)))) {
          setState(() => _status = _Status.expired);
          return;
        }
        switch (await account.pollDeviceLogin(start.code)) {
          case DeviceLoginPending():
            continue;
          case DeviceLoginExpired():
            if (_live(attempt)) setState(() => _status = _Status.expired);
            return;
          case DeviceLoginApproved(:final tokenHash):
            if (!_live(attempt)) return;
            setState(() => _status = _Status.signingIn);
            // Returns once the session is adopted; the first sync runs on in the background. A Cancel while the
            // link is verified signs nothing in (iOS cancels the task).
            await account.completeDeviceSignIn(tokenHash, isCancelled: () => !_live(attempt));
            _finish();
            return;
        }
      }
    } catch (error) {
      if (_live(attempt)) {
        setState(() {
          _status = _Status.failed;
          _failure = accountErrorText(error);
        });
      }
    }
  }

  /// Signed in: the success haptic and away (iOS plays it and dismisses; its Form switches to signed in).
  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    _attempt++;
    Haptics.play(HapticEvent.success);
    Navigator.of(context).pop();
  }

  void _retry() {
    _attempt++;
    unawaited(_run(_attempt));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final start = _start;
    final showing = start != null && (_status == _Status.waiting || _status == _Status.signingIn);
    final qr = ref.watch(qrCodeBuilderProvider);
    // The session adopted (here or by an approval that raced a retry): the sheet goes, as iOS's does with the
    // signed-out section behind it.
    ref.listen(accountControllerProvider.select((s) => s.isSignedIn), (was, now) {
      if (now && was != true) _finish();
    });
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.accountSignInWithPhone),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        automaticallyImplyLeading: false,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () {
            // iOS cancels the task with the sheet: nothing in flight may sign this device in afterwards.
            _attempt++;
            _finished = true;
            Navigator.of(context).pop();
          },
          child: Text(context.l10n.commonCancel),
        ),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24).plusBottomInset(context),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                children: [
                  Text(
                    context.l10n.accountShowCodeInstructions,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: palette.secondaryText),
                  ),
                  const SizedBox(height: 22),
                  Semantics(
                    label: context.l10n.accountSignInCode,
                    child: Container(
                      width: 260,
                      height: 260,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFFFF),
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 16, offset: Offset(0, 6))],
                      ),
                      alignment: Alignment.center,
                      child: showing
                          ? Stack(
                              alignment: Alignment.center,
                              children: [
                                Opacity(
                                  opacity: _status == _Status.signingIn ? 0.2 : 1,
                                  // `QRCodeImage.padding(18)` in the 260 pt box: the code fills 224 pt. The builder's own white box is
                                  // 10 pt larger on each side, white on white.
                                  child: qr(context, start.link, 244),
                                ),
                                if (_status == _Status.signingIn)
                                  const CupertinoActivityIndicator(radius: 16, color: Color(0xFF000000)),
                              ],
                            )
                          : _status == _Status.loading
                          ? const CupertinoActivityIndicator(color: Color(0xFF000000))
                          : const Icon(CupertinoIcons.qrcode, size: 80, color: Color(0x26000000)),
                    ),
                  ),
                  if (showing) ...[
                    const SizedBox(height: 22),
                    Text(context.l10n.accountCheckPhoneShows, style: TextStyle(fontSize: 13, color: palette.secondaryText)),
                    const SizedBox(height: 4),
                    Semantics(
                      label: context.l10n.accountPairCode(start.pairCode),
                      excludeSemantics: true,
                      child: Text(
                        start.pairCode.split('').join(' '),
                        // `.system(size: 34, weight: .bold, design: .rounded).monospacedDigit()`.
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                          fontFamily: roundedSystemFontFamily,
                          color: palette.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _expiresIn(start.expiresAt),
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.secondaryText,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                  if (_status == _Status.expired) _message(context.l10n.accountCodeExpired),
                  if (_status == _Status.failed) _message(_failure),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _expiresIn(DateTime expiresAt) {
    final left = expiresAt.difference(DateTime.now()).inSeconds.clamp(0, 1 << 30);
    return currentL10n().accountExpiresIn(left ~/ 60, (left % 60).toString().padLeft(2, '0'));
  }

  Widget _message(String text) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.secondaryText),
          ),
          const SizedBox(height: 10),
          ProminentButton(title: context.l10n.accountShowNewCode, expand: false, regular: true, onPressed: _retry),
        ],
      ),
    );
  }
}
