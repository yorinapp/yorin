/// Settings > Reading habits (iOS `ReadingHabitsSettingsView`): the daily goal (a number or the Binge queue's
/// plan), the streak and the reading lock. With everything off it shows three tool cards and nothing about habits
/// shows anywhere else.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'habit_plan.dart';
import 'habit_settings.dart';
import 'habit_widgets.dart';
import 'habits_navigation.dart';
import 'reading_lock.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart' show GlassIconButton, YorinNavigationBar;
import '../../design/widgets/primary_button.dart' show PressableScale;
import '../../design/widgets/page_sheet.dart';

/// "iPhone" on iOS (the native text), "device" elsewhere.
@visibleForTesting
String deviceNoun() => defaultTargetPlatform == TargetPlatform.iOS ? 'iPhone' : 'device';

/// The info and PIN sheets (`.sheet`).
Future<void> _pushPage(BuildContext context, Widget page) => showPageSheet<void>(context, (_) => page);

class ReadingHabitsSettingsScreen extends ConsumerStatefulWidget {
  const ReadingHabitsSettingsScreen({super.key});

  @override
  ConsumerState<ReadingHabitsSettingsScreen> createState() => _ReadingHabitsSettingsScreenState();
}

class _ReadingHabitsSettingsScreenState extends ConsumerState<ReadingHabitsSettingsScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      ref.read(readingLockProvider).applyResetIfReady();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final settings = ref.watch(habitSettingsProvider);
    final notifier = ref.read(habitSettingsProvider.notifier);
    final plan = ref.watch(habitPlanProvider).value ?? const HabitPlan();
    final lock = ref.watch(readingLockProvider);
    final hasPin = ref.watch(pinProvider).value != null;
    final palettePrimary = palette.primary;

    Widget infoButton() => GlassIconButton(
          icon: CupertinoIcons.info_circle,
          iconSize: 22,
          color: palettePrimary,
          semanticLabel: context.l10n.habitsHowItWorks,
          onPressed: () => _pushPage(context, const ReadingHabitsInfoSheet()),
        );

    final children = <Widget>[];
    if (!settings.goalEnabled) {
      children.addAll([
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 24, 12),
          child: Text(
            context.l10n.habitsIntro,
            // iOS sets this wider than Flutter's 15 pt: "Everything" goes to the second line.
            style: IosType.subheadline.copyWith(letterSpacing: 0.2, height: 20 / 15, color: palette.secondaryText),
          ),
        ),
        SettingsGroup(
          footer: context.l10n.habitsOffFooter,
          children: [
            _ToolCard(
              mono: '7',
              tint: HabitColors.orange,
              title: context.l10n.habitsDailyGoal,
              detail: context.l10n.habitsDailyGoalDetail,
              value: false,
              onChanged: (on) => notifier.setGoalEnabled(on),
            ),
            _ToolCard(
              mono: '12',
              tint: HabitColors.red,
              title: context.l10n.habitsStreak,
              detail: context.l10n.habitsStreakDetail,
              value: false,
              onChanged: (on) => notifier.setGoalEnabled(on),
            ),
            Opacity(
              opacity: 0.6,
              child: _ToolCard(
                mono: context.l10n.habitsPinMono,
                tint: HabitColors.blue,
                title: context.l10n.habitsReadingLock,
                detail: context.l10n.habitsReadingLockDetail,
                value: false,
                onChanged: null,
              ),
            ),
          ],
        ),
      ]);
    } else {
      final queue = settings.goalMode == GoalMode.queue;
      final planSummary = plan.rows.isEmpty
          ? context.l10n.habitsSetChaptersInQueue
          : context.l10n.habitsPlanSummary(plan.target, plan.rows.length);
      children.addAll([
        SettingsGroup(
          header: context.l10n.habitsDailyGoal,
          children: [
            SettingsSwitchRow(title: context.l10n.habitsDailyGoal, value: settings.goalEnabled, onChanged: (on) => notifier.setGoalEnabled(on)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                spacing: 8,
                children: [
                  SettingsSegmented<GoalMode>(
                    value: settings.goalMode,
                    options: [(GoalMode.number, context.l10n.habitsANumber), (GoalMode.queue, context.l10n.habitsFromMyQueue)],
                    onChanged: notifier.setGoalMode,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      queue
                          ? context.l10n.habitsQueueGoalFooter
                          : context.l10n.habitsNumberGoalFooter,
                      style: IosType.caption.copyWith(color: palette.secondaryText),
                    ),
                  ),
                ],
              ),
            ),
            if (queue)
              SettingsRow(title: context.l10n.habitsTodaysPlan, subtitle: planSummary, onTap: () => openBingeQueue(context, todayList: true))
            else
              SettingsStepperRow(
                title: context.l10n.habitsChaptersADayGoal(settings.dailyGoal),
                value: settings.dailyGoal,
                min: HabitSettingsState.goalRange.min,
                max: HabitSettingsState.goalRange.max,
                onChanged: notifier.setDailyGoal,
              ),
            SettingsSwitchRow(
              title: context.l10n.habitsShowProgressInReader,
              subtitle: context.l10n.habitsShowProgressExample,
              toggleLabel: true,
              value: settings.readerToast,
              onChanged: (on) => notifier.setReaderToast(on),
            ),
          ],
        ),
        // `.listRowInsets(EdgeInsets())` and `.listRowBackground(Color.clear)`: the two cards stand alone on the page,
        // as wide as a card.
        SettingsGroup(
          header: context.l10n.habitsStreak,
          background: const Color(0x00000000),
          children: [
            Row(
              spacing: 10,
              children: [
                Expanded(child: _StreakCard(title: context.l10n.habitsCurrent, value: plan.streakText, accent: true)),
                Expanded(child: _StreakCard(title: context.l10n.habitsBest, value: plan.bestText, accent: false)),
              ],
            ),
          ],
        ),
        SettingsGroup(
          header: context.l10n.habitsReadingLock,
          footer: context.l10n.habitsLockFooter(deviceNoun()),
          children: [
            SettingsSwitchRow(
              title: context.l10n.habitsStopWhenGoalMet,
              subtitle: context.l10n.habitsUnlockWithYourPin,
              value: settings.readingLock,
              onChanged: (on) {
                if (on) {
                  if (hasPin) {
                    notifier.setReadingLock(true);
                  } else {
                    _pushPage(context, PinSetupSheet(title: context.l10n.habitsSetAPin, onDone: (pin) async {
                      if (await lock.setPin(pin)) await notifier.setReadingLock(true);
                    }));
                  }
                } else if (hasPin) {
                  _pushPage(context, PinCheckSheet(title: context.l10n.habitsTurnOffLock, onDone: () => lock.turnOff()));
                } else {
                  lock.turnOff();
                }
              },
            ),
            if (settings.readingLock && hasPin) ...[
              SettingsRow(
                title: context.l10n.habitsChangePin,
                onTap: () => _pushPage(
                  context,
                  PinCheckSheet(
                    title: context.l10n.habitsChangePin,
                    dismissesWhenDone: false,
                    // The same sheet moves on to choosing the new PIN.
                    onDone: () => Navigator.of(context).pushReplacement(
                      pageSheetRoute<void>((_) => PinSetupSheet(title: context.l10n.habitsNewPin, onDone: lock.setPin)),
                    ),
                  ),
                ),
              ),
              _forgotRow(lock),
            ],
          ],
        ),
      ]);
    }
    // iOS: a large title, and the ⓘ as the toolbar's primary action (a glass button in the bar).
    return SettingsPage(
      title: context.l10n.habitsReadingHabits,
      largeTitle: true,
      firstGap: 12,
      trailing: infoButton(),
      children: children,
    );
  }

  Widget _forgotRow(ReadingLock lock) {
    final reset = lock.reset();
    if (reset != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(context.l10n.habitsLockTurnsOffIn(lockCountdown(reset.remainingMs)), style: IosType.body.copyWith(color: context.palette.onSurface)),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              onPressed: () async {
                await lock.cancelReset();
                if (mounted) setState(() {});
              },
              child: Text(context.l10n.habitsCancelReset),
            ),
          ],
        ),
      );
    }
    return SettingsButtonRow(
      title: context.l10n.habitsForgotPin,
      onTap: () async {
        final ok = await confirmSettingsAction(
          context,
          title: context.l10n.habitsForgotYourPin,
          message: context.l10n.habitsForgotPinSettingsMessage,
          confirmLabel: context.l10n.habitsStartReset,
        );
        if (ok) {
          await lock.requestReset();
          if (mounted) setState(() {});
        }
      },
    );
  }
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({required this.mono, required this.tint, required this.title, required this.detail, required this.value, required this.onChanged});

  final String mono;
  final Color tint;
  final String title;
  final String detail;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      // A List row: 16 in from the sides, 13.5 above and below (99 pt for the three-line Daily goal card on the
      // simulator).
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13.5),
      // SwiftUI's Toggle: the label (tile and text, top-aligned) and the switch centred beside it.
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
          ExcludeSemantics(
            child: Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: tint.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(11)),
              child: Text(mono, style: IosType.subheadline.copyWith(fontWeight: FontWeight.w800, color: tint)),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(title, style: IosType.headline.copyWith(color: palette.onSurface)),
                // iOS `.caption` here measures wider than Flutter's 12 pt (about 13 pt), on 16-pt lines.
                Text(detail, style: IosType.caption.copyWith(fontSize: 13, height: 16 / 13, color: palette.secondaryText)),
              ],
            ),
          ),
              ],
            ),
          ),
          SettingsSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _StreakCard extends StatelessWidget {
  const _StreakCard({required this.title, required this.value, required this.accent});

  final String title;
  final String value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // `.themedCard(padding: 14)`: the theme's card colour.
    return HabitCard(
      padding: 14,
      child: Semantics(
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Text(title, style: IosType.caption.copyWith(color: palette.secondaryText)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, maxLines: 1, style: IosType.title2.copyWith(fontWeight: FontWeight.w800, color: accent ? HabitColors.orange : palette.onSurface)),
            ),
          ],
        ),
      ),
    );
  }
}

/// The ⓘ sheet: "How reading habits work".
class ReadingHabitsInfoSheet extends StatelessWidget {
  const ReadingHabitsInfoSheet({super.key});

  static List<(String, Color, String, String, String)> _steps(L10n l10n) => [
        ('1', HabitColors.orange, l10n.habitsStep1Title, l10n.habitsStep1Text, 'One Piece 4 · Punpun 4 · Usogui 3'),
        ('2', HabitColors.red, l10n.habitsStep2Title, l10n.habitsStep2Text, l10n.habitsStep2Example),
        ('3', HabitColors.blue, l10n.habitsStep3Title, l10n.habitsStep3Text, l10n.habitsStep3Example),
      ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final label = CupertinoColors.label.resolveFrom(context);
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    // A `NavigationStack` in a `.sheet` (large detent): the system background, an inline title and no buttons.
    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
      navigationBar: YorinNavigationBar(middle: Text(context.l10n.habitsHowItWorks)),
      child: SafeArea(
        bottom: false,
        child: DefaultTextStyle(
          style: IosType.body.copyWith(color: label, decoration: TextDecoration.none),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20).plusBottomInset(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                Text(context.l10n.habitsThreeTools, style: IosType.subheadline.copyWith(color: secondary)),
                for (final s in _steps(context.l10n))
                  MergeSemantics(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        ExcludeSemantics(
                          child: Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: s.$2.withValues(alpha: 0.16), shape: BoxShape.circle),
                            child: Text(s.$1, style: IosType.subheadline.copyWith(fontWeight: FontWeight.w800, color: s.$2)),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 4,
                            children: [
                              Text(s.$3, style: IosType.headline),
                              Text(s.$4, style: IosType.subheadline.copyWith(color: secondary)),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                decoration: ShapeDecoration(color: label.withValues(alpha: 0.08), shape: const StadiumBorder()),
                                child: Text(s.$5, style: IosType.caption.medium),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                Text(
                  context.l10n.habitsInfoFooter(deviceNoun()),
                  style: IosType.footnote.copyWith(color: secondary),
                ),
                // `.borderedProminent`, `.controlSize(.large)`, `.frame(maxWidth: .infinity)`: a capsule as wide as its
                // label, centred.
                Center(
                  child: PressableScale(
                    key: const ValueKey('habits-info-done'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Container(
                      height: 50,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
                      child: Text(
                        context.l10n.habitsGotIt,
                        style: IosType.body.copyWith(color: palette.onPrimary, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Settings list's "Reading habits" row value: "Off" while nothing of it is in use.
final habitsRowValueProvider = Provider<String>((ref) => ref.watch(habitSettingsProvider).rowValue);
