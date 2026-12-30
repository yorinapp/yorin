/// "Surprise me" (iOS `SurpriseMe.swift`): a random series worth starting or getting back to, favouring ones with
/// more chapters waiting. The Library's update menu opens it.
library;

import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/repositories/manga_repository.dart';
import '../../design/theme.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../details/chapter_flags.dart' show ChapterList;
import '../recents/recent_row.dart' show openRecentChapter, openRecentManga;
import '../recents/recents_logic.dart' show visibleChapters;
import '../settings/smart_categories.dart' show SmartTrackStatus, smartTrackStatusesProvider;
import 'library_logic.dart';
import 'library_settings.dart';

/// Why a series was picked.
sealed class SurpriseReason {
  const SurpriseReason();
  String title(L10n l10n);
  IconData get icon;
}

class SurprisePlanToRead extends SurpriseReason {
  const SurprisePlanToRead();
  @override
  String title(L10n l10n) => l10n.librarySurprisePlanToRead;
  @override
  IconData get icon => CupertinoIcons.bookmark_fill;
}

/// Read before, then left for [days].
class SurpriseStalled extends SurpriseReason {
  const SurpriseStalled(this.days);
  final int days;
  @override
  String title(L10n l10n) => days >= 60 ? l10n.librarySurpriseStoppedMonths(days ~/ 30) : l10n.librarySurpriseNotReadDays(days);
  @override
  IconData get icon => CupertinoIcons.moon_zzz_fill;
}

class SurpriseNotStarted extends SurpriseReason {
  const SurpriseNotStarted();
  @override
  String title(L10n l10n) => l10n.librarySurpriseNotStarted;
  @override
  IconData get icon => CupertinoIcons.sparkles;
}

class SurpriseCandidate {
  const SurpriseCandidate(this.item, this.reason);
  final LibraryManga item;
  final SurpriseReason reason;
  int get id => item.id;

  /// More unread chapters, more likely; the boost levels off so huge series don't always win.
  double get weight => 1 + sqrt(min(item.unread, 200).toDouble()) * 3;
}

/// iOS `SurpriseLogic`.
abstract final class SurpriseLogic {
  /// Series with unread chapters that are planned on a tracker, stalled, or never started. [statuses] holds each
  /// series' tracker statuses as [SmartTrackStatus] indexes; the highest ranked one counts.
  static List<SurpriseCandidate> candidates(
    List<LibraryManga> items, {
    required Map<int, Set<int>> statuses,
    required int stalledDays,
    required int now,
  }) {
    final result = <SurpriseCandidate>[];
    for (final item in items) {
      if (item.unread <= 0) continue;
      final set = statuses[item.id];
      final summary = set == null || set.isEmpty ? null : SmartTrackStatus.values[set.reduce(max)];
      if (summary == SmartTrackStatus.planToRead) {
        result.add(SurpriseCandidate(item, const SurprisePlanToRead()));
        continue;
      }
      // Given up on, or done with on the tracker: not a good surprise.
      if (summary == SmartTrackStatus.dropped || summary == SmartTrackStatus.completed) continue;
      if (LibraryLogic.isStalled(item, days: stalledDays, now: now)) {
        result.add(SurpriseCandidate(item, SurpriseStalled((now - item.lastRead) ~/ 86400000)));
      } else if (item.read == 0 && item.lastRead == 0) {
        result.add(SurpriseCandidate(item, const SurpriseNotStarted()));
      }
    }
    return result;
  }

  /// A weighted random pick, skipping [excluding] unless nothing else is left.
  static SurpriseCandidate? pick(List<SurpriseCandidate> candidates, {Set<int> excluding = const {}, Random? random}) {
    final fresh = [for (final c in candidates) if (!excluding.contains(c.id)) c];
    final pool = fresh.isEmpty ? candidates : fresh;
    final total = pool.fold<double>(0, (sum, c) => sum + c.weight);
    if (total <= 0) return null;
    var target = (random ?? Random()).nextDouble() * total;
    for (final c in pool) {
      target -= c.weight;
      if (target < 0) return c;
    }
    return pool.last;
  }
}

/// The surprise card: the picked series' cover, why it was picked, and Read / Another one.
class SurpriseMeScreen extends ConsumerStatefulWidget {
  const SurpriseMeScreen({super.key});

  @override
  ConsumerState<SurpriseMeScreen> createState() => _SurpriseMeScreenState();
}

class _SurpriseMeScreenState extends ConsumerState<SurpriseMeScreen> {
  List<SurpriseCandidate> _candidates = const [];
  SurpriseCandidate? _current;
  final _seen = <int>{};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await ref.read(libraryProvider.future).catchError((_) => const <LibraryManga>[]);
    if (!mounted) return;
    final stalled = ref.read(librarySettingsProvider).stalledDays;
    _candidates = SurpriseLogic.candidates(
      items,
      statuses: ref.read(smartTrackStatusesProvider),
      stalledDays: stalled,
      now: DateTime.now().millisecondsSinceEpoch,
    );
    _loaded = true;
    _another();
  }

  void _another() {
    if (_seen.length >= _candidates.length) {
      _seen
        ..clear()
        ..addAll([?_current?.id]);
    }
    final next = SurpriseLogic.pick(_candidates, excluding: _seen);
    HapticFeedback.selectionClick();
    setState(() => _current = next);
    if (next != null) _seen.add(next.id);
  }

  void _read(SurpriseCandidate candidate) {
    final manga = candidate.item.manga;
    final chapters = visibleChapters(ref.read(chapterRepositoryProvider).chaptersOf(candidate.id), manga);
    final next = ChapterList.nextToRead(chapters);
    if (next != null) {
      openRecentChapter(context, ref, manga, next);
    } else {
      openRecentManga(context, manga);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final current = _current;
    final Widget body;
    if (current != null) {
      body = AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: Tween<double>(begin: 0.9, end: 1).animate(animation), child: child),
        ),
        child: KeyedSubtree(key: ValueKey(current.id), child: _card(current)),
      );
    } else if (_loaded) {
      body = Padding(
        padding: const EdgeInsets.only(top: 60),
        child: EmptyStateView(
          icon: CupertinoIcons.shuffle,
          title: context.l10n.librarySurpriseEmptyTitle,
          message: context.l10n.librarySurpriseEmptyMessage,
        ),
      );
    } else {
      body = const Padding(padding: EdgeInsets.only(top: 80), child: Center(child: CupertinoActivityIndicator()));
    }
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(middle: Text(context.l10n.librarySurpriseMe), backgroundColor: palette.background),
      child: SafeArea(child: SingleChildScrollView(child: Center(child: body))),
    );
  }

  Widget _card(SurpriseCandidate candidate) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final manga = candidate.item.manga;
    final headers = ref.watch(sourceByIdProvider(manga.source))?.headers ?? const <String, String>{};
    final unread = candidate.item.unread;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: DecoratedBox(
          decoration: ShapeDecoration(color: card, shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(24))),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                Semantics(
                  button: true,
                  label: context.l10n.librarySurpriseOpen(manga.title),
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => openRecentManga(context, manga),
                    child: Container(
                      width: 180,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 6))],
                      ),
                      child: AspectRatio(aspectRatio: 2 / 3, child: CoverImage(url: manga.thumbnailUrl, headers: headers, radius: 12)),
                    ),
                  ),
                ),
                Text(manga.title, textAlign: TextAlign.center, style: IosType.title2.bold.copyWith(color: palette.onSurface)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Icon(candidate.reason.icon, size: 15, color: palette.readableAccent(card)),
                    Flexible(
                      child: Text(candidate.reason.title(context.l10n), style: IosType.subheadline.semibold.copyWith(color: palette.readableAccent(card))),
                    ),
                  ],
                ),
                Text(
                  context.l10n.librarySurpriseChaptersWaiting(unread),
                  style: IosType.subheadline.copyWith(color: palette.secondaryText),
                ),
                Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: CupertinoButton(
                        color: palette.primary,
                        borderRadius: BorderRadius.circular(25),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        onPressed: () => _read(candidate),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            Icon(CupertinoIcons.book_fill, size: 17, color: palette.onPrimary),
                            Text(context.l10n.librarySurpriseRead, style: IosType.body.semibold.copyWith(color: palette.onPrimary)),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: CupertinoButton(
                        color: palette.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(25),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        onPressed: _candidates.length < 2 ? null : _another,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            Icon(CupertinoIcons.shuffle, size: 17, color: palette.readableAccent(card)),
                            Text(context.l10n.librarySurpriseAnother, style: IosType.body.semibold.copyWith(color: palette.readableAccent(card))),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
