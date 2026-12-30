/// The reading lock (iOS `ReadingLock.swift`; `docs/reading-plan.md`, behaviours 6 and 7): after today's goal is
/// met, the next manga or novel chapter opened asks for a PIN. The PIN is kept in the platform's secure storage on
/// this device only; the unlock and the forgot-PIN request are device-only settings.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../design/haptics.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import 'habit_plan.dart';
import 'habit_settings.dart';
import 'reading_plan.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/yorin_alert.dart';

/// Where the PIN lives. The default is `flutter_secure_storage` (Keychain, Keystore); tests override it.
abstract interface class PinStore {
  Future<String?> read();
  Future<void> write(String? pin);
}

class SecurePinStore implements PinStore {
  const SecurePinStore();

  static const key = 'habits_lock_pin';
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: key);

  @override
  Future<void> write(String? pin) => pin == null ? _storage.delete(key: key) : _storage.write(key: key, value: pin);
}

class MemoryPinStore implements PinStore {
  String? pin;

  @override
  Future<String?> read() async => pin;

  @override
  Future<void> write(String? value) async => pin = value;
}

final pinStoreProvider = Provider<PinStore>((ref) => const SecurePinStore());

/// The stored PIN (null when none), loaded once and kept in step with changes made here.
class PinNotifier extends AsyncNotifier<String?> {
  @override
  Future<String?> build() => ref.watch(pinStoreProvider).read();

  Future<void> set(String? pin) async {
    await ref.read(pinStoreProvider).write(pin);
    state = AsyncData(pin);
  }
}

final pinProvider = AsyncNotifierProvider<PinNotifier, String?>(PinNotifier.new);

int nowMillis([DateTime? date]) => (date ?? DateTime.now()).millisecondsSinceEpoch;

/// "23 h 59 min" for the countdown.
String lockCountdown(int remainingMs) {
  final minutes = (remainingMs + 59999) ~/ 60000;
  return minutes >= 60
      ? currentL10n().habitsCountdownHoursMinutes(minutes ~/ 60, minutes % 60)
      : currentL10n().habitsCountdownMinutes(minutes < 1 ? 1 : minutes);
}

/// What the lock does, over the settings, the plan and the PIN.
class ReadingLock {
  ReadingLock(this.ref);

  final Ref ref;

  HabitSettingsState get _settings => ref.read(habitSettingsProvider);
  HabitSettingsNotifier get _notifier => ref.read(habitSettingsProvider.notifier);

  bool get hasPin => ref.read(pinProvider).value != null;

  /// Whether opening a chapter now shows the lock sheet.
  PlanLockState state({DateTime? now, bool inChapter = false}) {
    final at = now ?? DateTime.now();
    final plan = ref.read(habitPlanProvider).value ?? const HabitPlan();
    return ReadingPlan.lockState(
      now: nowMillis(at),
      lockOn: _settings.lockActive,
      goalMet: plan.goalMet && plan.isFresh(at),
      unlockedUntil: _settings.unlockedUntil,
      inChapter: inChapter,
    );
  }

  bool verify(String pin) => ref.read(pinProvider).value == pin;

  /// Stores a new PIN; false when it isn't 4 to 6 digits.
  Future<bool> setPin(String pin) async {
    if (!ReadingPlan.pinValid(pin)) return false;
    await ref.read(pinProvider.notifier).set(pin);
    return true;
  }

  /// A correct PIN lets reading go on until the next local midnight.
  Future<bool> unlock(String pin, {DateTime? now}) async {
    if (!verify(pin)) return false;
    await _notifier.setUnlockedUntil(ReadingPlan.unlockUntil(now ?? DateTime.now()));
    return true;
  }

  /// Turns the lock off (the PIN is known) and clears what belonged to it.
  Future<void> turnOff() async {
    await _notifier.setReadingLock(false);
    await ref.read(pinProvider.notifier).set(null);
    await _notifier.setUnlockedUntil(null);
    await _notifier.setResetRequestedAt(null);
  }

  Future<void> requestReset({DateTime? now}) async {
    if (_settings.resetRequestedAt != null) return;
    await _notifier.setResetRequestedAt(nowMillis(now));
  }

  Future<void> cancelReset() => _notifier.setResetRequestedAt(null);

  /// The wait for the reset in progress; null when none was asked.
  PinReset? reset({DateTime? now}) {
    final at = _settings.resetRequestedAt;
    return at == null ? null : ReadingPlan.pinReset(requestedAt: at, now: nowMillis(now));
  }

  /// Once the 24 hours are over the lock turns off and the PIN, unlock and request are cleared.
  Future<bool> applyResetIfReady({DateTime? now}) async {
    final r = reset(now: now);
    if (r == null || !r.ready) return false;
    await turnOff();
    return true;
  }
}

final readingLockProvider = Provider<ReadingLock>((ref) => ReadingLock(ref));

// MARK: Keypad

/// A numeric keypad with a row of dots for the PIN typed so far.
class PinKeypad extends StatelessWidget {
  const PinKeypad({super.key, required this.entry, required this.onChanged, this.maxLength = 6, this.keySize = 64});

  final String entry;
  final void Function(String entry) onChanged;
  final int maxLength;
  final double keySize;

  static const _rows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['', '0', '⌫'],
  ];

  void _press(String key) {
    HapticFeedback.selectionClick();
    if (key == '⌫') {
      if (entry.isEmpty) return;
      onChanged(entry.substring(0, entry.length - 1));
    } else if (entry.length < maxLength) {
      onChanged(entry + key);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final ink = palette.onSurface;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 18,
      children: [
        SizedBox(
          height: 20,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 14,
            children: [
              for (var i = 0; i < (entry.length < 4 ? 4 : entry.length); i++)
                Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(color: i < entry.length ? ink : ink.withValues(alpha: 0.18), shape: BoxShape.circle),
                ),
            ],
          ),
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            for (final row in _rows)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 18,
                children: [
                  for (final key in row)
                    key.isEmpty
                        ? SizedBox(width: keySize, height: keySize)
                        : Semantics(
                            button: true,
                            label: key == '⌫' ? context.l10n.habitsPinDelete : key,
                            excludeSemantics: true,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _press(key),
                              child: Container(
                                width: keySize,
                                height: keySize,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: ink.withValues(alpha: key == '⌫' ? 0 : 0.08), shape: BoxShape.circle),
                                child: key == '⌫'
                                    ? Icon(CupertinoIcons.delete_left, size: 24, color: ink)
                                    : Text(key, style: IosType.largeTitle.copyWith(fontSize: 28, fontWeight: FontWeight.w500, color: ink).tabular),
                              ),
                            ),
                          ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

Widget _pinPage(BuildContext context, String title, List<Widget> body) {
  final palette = context.palette;
  return CupertinoPageScaffold(
    backgroundColor: palette.background,
    navigationBar: YorinNavigationBar(
      middle: Text(title),
      leading: CupertinoButton(padding: EdgeInsets.zero, minimumSize: Size.zero, onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonCancel)),
      backgroundColor: palette.background,
    ),
    child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24).plusBottomInset(context),
        child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Column(spacing: 22, children: body))),
      ),
    ),
  );
}

Widget _pinButton(BuildContext context, String label, VoidCallback? onTap) => SizedBox(
      width: double.infinity,
      child: CupertinoButton.filled(onPressed: onTap, child: Text(label)),
    );

/// Setting a PIN: 4 to 6 digits, entered twice. Pushed as a full-screen page; [onDone] gets the PIN.
class PinSetupSheet extends StatefulWidget {
  const PinSetupSheet({super.key, required this.title, required this.onDone});

  final String title;
  final void Function(String pin) onDone;

  @override
  State<PinSetupSheet> createState() => _PinSetupSheetState();
}

class _PinSetupSheetState extends State<PinSetupSheet> {
  String? _first;
  String _entry = '';
  String? _message;

  void _submit() {
    if (!ReadingPlan.pinValid(_entry)) return;
    final first = _first;
    if (first == null) {
      setState(() {
        _first = _entry;
        _entry = '';
      });
    } else if (first == _entry) {
      widget.onDone(_entry);
      Navigator.of(context).pop();
    } else {
      setState(() {
        _message = context.l10n.habitsPinsDontMatch;
        _first = null;
        _entry = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) => _pinPage(context, widget.title, [
        Text(_first == null ? context.l10n.habitsChoosePin : context.l10n.habitsEnterAgain,
            textAlign: TextAlign.center, style: IosType.headline.copyWith(color: context.palette.onSurface)),
        SizedBox(height: 20, child: Text(_message ?? ' ', style: IosType.subheadline.copyWith(color: const Color(0xFFFF3B30)))),
        PinKeypad(entry: _entry, onChanged: (e) => setState(() {
              _entry = e;
              _message = null;
            })),
        _pinButton(context, _first == null ? context.l10n.habitsNext : context.l10n.habitsSetPin, ReadingPlan.pinValid(_entry) ? _submit : null),
      ]);
}

/// Asking for the PIN to turn the lock off or change it.
class PinCheckSheet extends ConsumerStatefulWidget {
  const PinCheckSheet({super.key, required this.title, required this.onDone, this.dismissesWhenDone = true});

  final String title;
  final VoidCallback onDone;
  final bool dismissesWhenDone;

  @override
  ConsumerState<PinCheckSheet> createState() => _PinCheckSheetState();
}

class _PinCheckSheetState extends ConsumerState<PinCheckSheet> {
  String _entry = '';
  bool _wrong = false;

  void _check() {
    if (ref.read(readingLockProvider).verify(_entry)) {
      widget.onDone();
      if (widget.dismissesWhenDone) Navigator.of(context).pop();
    } else {
      Haptics.play(HapticEvent.failure);
      setState(() {
        _wrong = true;
        _entry = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) => _pinPage(context, widget.title, [
        Text(context.l10n.habitsEnterYourPin, style: IosType.headline.copyWith(color: context.palette.onSurface)),
        SizedBox(height: 20, child: Text(_wrong ? context.l10n.habitsWrongPin : ' ', style: IosType.subheadline.copyWith(color: const Color(0xFFFF3B30)))),
        PinKeypad(entry: _entry, onChanged: (e) => setState(() {
              _entry = e;
              _wrong = false;
            })),
        _pinButton(context, context.l10n.habitsContinue, ReadingPlan.pinValid(_entry) ? _check : null),
      ]);
}

// MARK: The lock sheet

/// "Today's reading is done": covers a manga or novel chapter that was just opened until the PIN is entered or the
/// reader is closed.
class ReadingLockSheet extends ConsumerStatefulWidget {
  const ReadingLockSheet({super.key, required this.done, required this.target, required this.streak, required this.onUnlock, required this.onClose});

  final int done;
  final int target;
  final int streak;
  final VoidCallback onUnlock;
  final VoidCallback onClose;

  @override
  ConsumerState<ReadingLockSheet> createState() => _ReadingLockSheetState();
}

class _ReadingLockSheetState extends ConsumerState<ReadingLockSheet> {
  String _entry = '';
  bool _wrong = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // The countdown moves; a finished reset turns the lock off.
    _timer = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (await ref.read(readingLockProvider).applyResetIfReady()) {
        widget.onUnlock();
      } else if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (await ref.read(readingLockProvider).unlock(_entry)) {
      Haptics.play(HapticEvent.success);
      widget.onUnlock();
    } else if (ReadingPlan.pinValid(_entry)) {
      Haptics.play(HapticEvent.failure);
      setState(() {
        _wrong = true;
        _entry = '';
      });
    }
  }

  Future<void> _confirmReset() async {
    final start = await showCupertinoDialog<bool>(
      context: context,
      builder: (d) => YorinAlertDialog(
        title: Text(context.l10n.habitsForgotYourPin),
        content: Text(context.l10n.habitsForgotPinMessage),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(d).pop(false), child: Text(context.l10n.commonCancel)),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.of(d).pop(true), child: Text(context.l10n.habitsStartReset)),
        ],
      ),
    );
    if (start == true) {
      await ref.read(readingLockProvider).requestReset();
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final lock = ref.watch(readingLockProvider);
    ref.watch(habitSettingsProvider);
    final hasPin = ref.watch(pinProvider).value != null;
    final reset = lock.reset();
    final chapters = widget.target == 1 ? context.l10n.habitsLockOneChapter : context.l10n.habitsLockChapters(widget.done, widget.target);
    return ColoredBox(
      color: palette.background,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24).plusBottomInset(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: DefaultTextStyle(
                style: IosType.body.copyWith(color: palette.onSurface, decoration: TextDecoration.none),
                child: Column(
                  spacing: 16,
                  children: [
                    const Icon(CupertinoIcons.moon_stars_fill, size: 44, color: Color(0xFFF3EAD3)),
                    Text(context.l10n.habitsReadingDone, textAlign: TextAlign.center, style: IosType.title2.bold.copyWith(fontSize: 28)),
                    Text(context.l10n.habitsBackTomorrow(chapters), textAlign: TextAlign.center, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                    if (widget.streak > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: ShapeDecoration(color: const Color(0x26FF9500), shape: const StadiumBorder()),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            const Icon(CupertinoIcons.flame_fill, size: 14, color: Color(0xFFFF9500)),
                            Text(context.l10n.habitsDayStreak(widget.streak), style: IosType.subheadline.semibold.copyWith(color: const Color(0xFFFF9500))),
                          ],
                        ),
                      ),
                    if (!hasPin)
                      Column(spacing: 12, children: [
                        Text(context.l10n.habitsNoPinYet, textAlign: TextAlign.center, style: IosType.subheadline),
                        CupertinoButton.filled(
                          onPressed: () => showPageSheet<void>(
                            context,
                            (_) => PinSetupSheet(title: context.l10n.habitsSetAPin, onDone: (pin) => lock.setPin(pin)),
                          ),
                          child: Text(context.l10n.habitsSetAPin),
                        ),
                      ])
                    else if (reset != null && !reset.ready)
                      Column(spacing: 10, children: [
                        Text(context.l10n.habitsLockTurnsOffIn(lockCountdown(reset.remainingMs)), textAlign: TextAlign.center, style: IosType.headline),
                        Text(context.l10n.habitsResetMessage, textAlign: TextAlign.center, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                        CupertinoButton(padding: EdgeInsets.zero, onPressed: () async {
                          await lock.cancelReset();
                          if (mounted) setState(() {});
                        }, child: Text(context.l10n.habitsEnterPinInstead)),
                      ])
                    else
                      Column(spacing: 18, children: [
                        Text(context.l10n.habitsEnterPinToKeepReading, textAlign: TextAlign.center, style: IosType.subheadline.medium),
                        Text(_wrong ? context.l10n.habitsWrongPin : ' ', style: IosType.footnote.copyWith(color: const Color(0xFFFF3B30))),
                        PinKeypad(
                          entry: _entry,
                          onChanged: (e) {
                            setState(() {
                              _entry = e;
                              _wrong = false;
                            });
                            if (lock.verify(e)) _unlock();
                          },
                        ),
                        SizedBox(width: double.infinity, child: CupertinoButton.filled(onPressed: ReadingPlan.pinValid(_entry) ? _unlock : null, child: Text(context.l10n.habitsUnlockWithPin))),
                      ]),
                    Row(
                      children: [
                        CupertinoButton(padding: EdgeInsets.zero, minimumSize: Size.zero, onPressed: widget.onClose, child: Text(context.l10n.commonClose)),
                        const Spacer(),
                        if (hasPin && reset == null)
                          CupertinoButton(padding: EdgeInsets.zero, minimumSize: Size.zero, onPressed: _confirmReset, child: Text(context.l10n.habitsForgotPin)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Covers a chapter with the lock sheet when opening it finds the lock closed; checked when the screen appears and
/// whenever [chapter] changes, never while one is being read (iOS `ReadingLockModifier`). Wrap the manga and novel
/// readers in it; [onClose] leaves the reader.
class ReadingLockGate extends ConsumerStatefulWidget {
  const ReadingLockGate({super.key, required this.chapter, required this.onClose, required this.child});

  /// Changes when another chapter opens (a chapter id or url).
  final Object? chapter;
  final VoidCallback onClose;
  final Widget child;

  @override
  ConsumerState<ReadingLockGate> createState() => _ReadingLockGateState();
}

class _ReadingLockGateState extends ConsumerState<ReadingLockGate> {
  bool _locked = false;
  Object? _lastChecked;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(ReadingLockGate old) {
    super.didUpdateWidget(old);
    if (old.chapter != widget.chapter) _check();
  }

  void _check() {
    final chapter = widget.chapter;
    if (chapter == null || chapter == _lastChecked) return;
    _lastChecked = chapter;
    if (!ref.read(habitSettingsProvider).lockActive) return;
    // The live plan answers at once; it is kept current by the database stream.
    Future.microtask(() {
      if (!mounted) return;
      final locked = ref.read(readingLockProvider).state() == PlanLockState.locked;
      if (locked != _locked) setState(() => _locked = locked);
    });
  }

  @override
  Widget build(BuildContext context) {
    final plan = ref.watch(habitPlanProvider).value ?? const HabitPlan();
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        if (_locked)
          Positioned.fill(
            child: ReadingLockSheet(
              done: plan.done,
              target: plan.target,
              streak: plan.streak.current,
              onUnlock: () => setState(() => _locked = false),
              onClose: widget.onClose,
            ),
          ),
      ],
    );
  }
}
