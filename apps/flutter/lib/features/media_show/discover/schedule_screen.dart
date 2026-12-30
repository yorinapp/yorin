/// The airing schedule: a week of days, then the day's episodes by morning, afternoon and evening (port of
/// `ScheduleView`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/states.dart';
import '../catalog/catalog_models.dart';
import '../catalog/catalog_providers.dart';
import '../media_widgets.dart';
import 'catalog_actions.dart';
import 'discover_layout.dart';
import 'schedule_model.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/haptics.dart';
import '../../media_tracking/media_track_toasts.dart' show MediaTrackToastStyle;
import '../../media_tracking/media_tracking_providers.dart' show mediaTrackingManagerProvider;
import '../../../l10n/l10n.dart';

class ScheduleScreen extends ConsumerStatefulWidget {
  const ScheduleScreen({super.key});

  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  late final List<DateTime> _days = ScheduleModel.week(DateTime.now());
  late DateTime _selected = ScheduleModel.startOfDay(DateTime.now());
  final _entries = <DateTime, Loadable<List<AiringEntry>>>{};
  final _scroll = ScrollController();
  final _firstKey = GlobalKey();
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => setState(() => _now = DateTime.now()));
    unawaited(_load(_selected, force: false));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load(DateTime day, {required bool force}) async {
    if (!force && _entries[day]?.value != null) return;
    setState(() => _entries[day] = const LoadPending());
    final (from, to) = ScheduleModel.bounds(day);
    final adult = ref.read(discoverPrefsProvider).adult;
    try {
      final list = await ref.read(aniListClientProvider).schedule(from, to);
      if (!mounted) return;
      setState(() => _entries[day] = LoadReady([for (final e in list) if (adult || !e.media.isAdult) e]));
      if (ScheduleModel.startOfDay(DateTime.now()) == day) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = _firstKey.currentContext;
          if (ctx != null) unawaited(Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250)));
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _entries[day] = LoadFailed(e.toString()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final prefs = ref.watch(discoverPrefsProvider);
    final links = ref.watch(catalogLibraryProvider).links;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.mediaSchedule),
        backgroundColor: palette.background.withValues(alpha: 0.92),
      ),
      child: CatalogOpener(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _bar(context, prefs),
              Expanded(
                child: CustomScrollView(
                  controller: _scroll,
                  slivers: [
                    CupertinoSliverRefreshControl(onRefresh: () => _load(_selected, force: true)),
                    SliverToBoxAdapter(child: _content(context, prefs, links)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bar(BuildContext context, DiscoverPrefs prefs) {
    final palette = context.palette;
    final today = ScheduleModel.startOfDay(DateTime.now());
    return Container(
      color: palette.background.withValues(alpha: 0.92),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Column(children: [
        Row(children: [
          for (final day in _days)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  setState(() => _selected = day);
                  Haptics.play(HapticEvent.selection);
                  unawaited(_load(day, force: false));
                },
                child: Semantics(
                  selected: day == _selected,
                  label: '${ScheduleModel.weekday(day)}, ${ScheduleModel.monthDay(day)}',
                  excludeSemantics: true,
                  child: Column(children: [
                    Text(ScheduleModel.shortWeekday(day).toUpperCase(),
                        style: IosType.caption2.semibold
                            .copyWith(color: day == today ? palette.primary : palette.secondaryText)),
                    const SizedBox(height: 6),
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: day == _selected ? palette.primary : null),
                      child: Text('${day.day}',
                          style: IosType.title3.copyWith(
                              fontWeight: day == _selected ? FontWeight.w700 : FontWeight.w400,
                              color: day == _selected ? palette.onPrimary : palette.onSurface)),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: CupertinoSlidingSegmentedControl<bool>(
            groupValue: prefs.scheduleLibraryOnly,
            thumbColor: palette.card(dark: context.isDark),
            backgroundColor: palette.onSurface.withValues(alpha: 0.08),
            children: {
              false: Text(context.l10n.mediaScheduleAll, style: IosType.footnote.copyWith(color: palette.onSurface)),
              true: Text(context.l10n.mediaScheduleMyLibrary, style: IosType.footnote.copyWith(color: palette.onSurface)),
            },
            onValueChanged: (v) => ref.read(discoverPrefsProvider.notifier).setScheduleLibraryOnly(v ?? false),
          ),
        ),
      ]),
    );
  }

  Widget _content(BuildContext context, DiscoverPrefs prefs, LibraryLinks links) {
    return switch (_entries[_selected] ?? const LoadPending<List<AiringEntry>>()) {
      LoadPending<List<AiringEntry>>() => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            for (var i = 0; i < 5; i++)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  SkeletonShape(radius: 4, width: 56, height: 12),
                  SizedBox(width: 12),
                  SkeletonShape(radius: 6, width: 40, height: 60),
                  SizedBox(width: 12),
                  Expanded(child: SkeletonShape(radius: 4, height: 14)),
                ]),
              ),
          ]),
        ),
      LoadFailed<List<AiringEntry>>() =>
        Padding(padding: const EdgeInsets.only(top: 24), child: RowFailedLine(title: context.l10n.mediaTheSchedule, onRetry: () => _load(_selected, force: true))),
      LoadReady<List<AiringEntry>>(:final value) => Builder(builder: (context) {
          final groups = ScheduleModel.group(value, libraryOnly: prefs.scheduleLibraryOnly, library: links.inLibrary.keys.toSet());
          if (groups.isEmpty) {
            return Padding(
              padding: const EdgeInsets.only(top: 48),
              child: EmptyStateView(
                icon: CupertinoIcons.calendar,
                title: prefs.scheduleLibraryOnly ? context.l10n.mediaNoneOfYourTitlesAir : context.l10n.mediaNothingAirsThisDay,
              ),
            );
          }
          final first = ScheduleModel.firstUpcoming(groups, DateTime.now());
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(children: [
              for (final g in groups)
                GroupedSection(
                  header: g.part.title,
                  separatorIndent: 16,
                  children: [
                    for (final e in g.entries)
                      KeyedSubtree(
                        key: e.id == first?.id ? _firstKey : ValueKey(e.id),
                        child: _ScheduleRow(entry: e, now: _now, links: links),
                      ),
                  ],
                ),
              SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
            ]),
          );
        }),
    };
  }
}

class _ScheduleRow extends ConsumerWidget {
  const _ScheduleRow({required this.entry, required this.now, required this.links});
  final AiringEntry entry;
  final DateTime now;
  final LibraryLinks links;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final actions = CatalogActions.of(context);
    final status = ScheduleModel.status(entry.airingAt, now);
    final reminded = ref.watch(discoverPrefsProvider.select((p) => p.reminders.contains(ScheduleModel.reminderKey(entry))));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        SizedBox(
          width: 68,
          child: Text(ScheduleModel.timeText(entry.airingAt),
              style: IosType.subheadline.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: status == AiringStatus.aired ? palette.secondaryText : palette.onSurface)),
        ),
        Expanded(
          child: Builder(builder: (anchor) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => actions.open(entry.media),
            // iOS `ScheduleView`: a context menu with Info.
            onLongPress: () => showYorinMenu(anchor, [
              YorinMenuAction(
                label: context.l10n.mediaInfo,
                icon: CupertinoIcons.info_circle,
                symbol: 'info.circle',
                onTap: () => actions.info(entry.media),
              ),
            ]),
            child: Row(children: [
              SizedBox(width: 40, child: MediaPoster(title: entry.media.title, coverUrl: entry.media.cover, radius: 6)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(entry.media.title,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                  const SizedBox(height: 3),
                  Row(children: [
                    Text(context.l10n.mediaEpisodeNumber('${entry.episode}'), style: IosType.footnote.copyWith(color: palette.secondaryText)),
                    const SizedBox(width: 6),
                    if (status == AiringStatus.upcoming)
                      Text(ScheduleModel.countdown(entry.airingAt, now) ?? '',
                          style: IosType.footnote.copyWith(color: palette.primary))
                    else if (status == AiringStatus.live)
                      TagCapsule(text: context.l10n.mediaLive, tint: Color(0xFFFF3B30), filled: true),
                  ]),
                  if (links.tracked.contains(entry.media.id))
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: TagCapsule(text: context.l10n.mediaTracked, tint: const Color(0xFF34C759)),
                    )
                  else if (links.inLibrary[entry.media.id] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: TagCapsule(text: context.l10n.mediaInLibrary, tint: palette.primary),
                    ),
                ]),
              ),
            ]),
          )),
        ),
        if (status == AiringStatus.upcoming)
          Semantics(
            button: true,
            label: reminded ? context.l10n.mediaReminderOn : context.l10n.mediaRemindMe,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggle(context, ref),
              child: SizedBox(
                width: 36,
                height: 36,
                child: Icon(reminded ? CupertinoIcons.bell_fill : CupertinoIcons.bell,
                    size: 18, color: reminded ? palette.primary : palette.secondaryText),
              ),
            ),
          ),
      ]),
    );
  }

  Future<void> _toggle(BuildContext context, WidgetRef ref) async {
    final prefs = ref.read(discoverPrefsProvider);
    final notifier = ref.read(discoverPrefsProvider.notifier);
    final scheduler = ref.read(episodeReminderSchedulerProvider);
    final key = ScheduleModel.reminderKey(entry);
    final id = 'episode-reminder-$key';
    if (prefs.reminders.contains(key)) {
      await scheduler.cancel(id);
      await notifier.setReminders({...prefs.reminders}..remove(key));
      Haptics.play(HapticEvent.toggle);
      return;
    }
    final ok = await scheduler.schedule(
      id: id,
      title: currentL10n().mediaEpisodeIsOut(entry.episode),
      body: entry.media.title,
      at: entry.airingAt,
    );
    if (!ok) {
      // The app's failure toast; nothing blocks the screen.
      ref.read(mediaTrackingManagerProvider)?.toasts.show(ScheduleModel.notificationsOff, style: MediaTrackToastStyle.failure);
      return;
    }
    // Keep the newest 200, as iOS does.
    var kept = prefs.reminders.toList()..sort();
    if (kept.length >= 200) kept = kept.sublist(kept.length - 199);
    await notifier.setReminders({...kept, key});
    Haptics.play(HapticEvent.success);
  }
}
