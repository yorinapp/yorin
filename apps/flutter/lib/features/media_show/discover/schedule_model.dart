/// The airing schedule's logic (port of `ScheduleModel`): the week, day parts, status, countdowns.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../catalog/catalog_models.dart';
import '../catalog/catalog_providers.dart' show aniListClientProvider;
import '../media_target.dart';
import 'discover_layout.dart' show discoverPrefsProvider;
import '../../../l10n/l10n.dart';

enum DayPart {
  morning('Morning'),
  afternoon('Afternoon'),
  evening('Evening');

  const DayPart(this.englishTitle);
  final String englishTitle;

  String get title => switch (this) {
        morning => currentL10n().mediaMorning,
        afternoon => currentL10n().mediaAfternoon,
        evening => currentL10n().mediaEvening,
      };
}

enum AiringStatus { upcoming, live, aired }

abstract final class ScheduleModel {
  /// The failure toast when a reminder can't be set (iOS `ScheduleRow.toggleReminder`).
  static String get notificationsOff => currentL10n().mediaNotificationsOff;

  static const liveWindow = Duration(minutes: 30);

  static DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Yesterday to five days ahead: the strip of day chips.
  static List<DateTime> week(DateTime today) {
    final start = startOfDay(today);
    return [for (var i = -1; i <= 5; i++) DateTime(start.year, start.month, start.day + i)];
  }

  /// The day's start and the next day's start.
  static (DateTime, DateTime) bounds(DateTime day) {
    final start = startOfDay(day);
    return (start, DateTime(start.year, start.month, start.day + 1));
  }

  static DayPart part(DateTime date) => date.hour < 12
      ? DayPart.morning
      : date.hour < 18
          ? DayPart.afternoon
          : DayPart.evening;

  static List<({DayPart part, List<AiringEntry> entries})> group(
    List<AiringEntry> entries, {
    required bool libraryOnly,
    required Set<int> library,
  }) {
    final kept = [for (final e in entries) if (!libraryOnly || library.contains(e.media.id)) e]
      ..sort((a, b) => a.airingAt.compareTo(b.airingAt));
    final grouped = <DayPart, List<AiringEntry>>{};
    for (final e in kept) {
      grouped.putIfAbsent(part(e.airingAt), () => []).add(e);
    }
    return [for (final p in DayPart.values) if (grouped[p] != null) (part: p, entries: grouped[p]!)];
  }

  static AiringStatus status(DateTime airingAt, DateTime now) {
    if (now.isBefore(airingAt)) return AiringStatus.upcoming;
    return now.difference(airingAt) < liveWindow ? AiringStatus.live : AiringStatus.aired;
  }

  static String? countdown(DateTime airingAt, DateTime now) =>
      now.isBefore(airingAt) ? MediaCountdown.left(airingAt.difference(now).inSeconds) : null;

  static AiringEntry? firstUpcoming(List<({DayPart part, List<AiringEntry> entries})> groups, DateTime now) {
    for (final g in groups) {
      for (final e in g.entries) {
        if (status(e.airingAt, now) != AiringStatus.aired) return e;
      }
    }
    return null;
  }

  /// "E5 · in 2h 10m", "E5 · LIVE", "E5 · 9:30 PM".
  static String posterCaption(AiringEntry entry, DateTime now) {
    final when = switch (status(entry.airingAt, now)) {
      AiringStatus.upcoming => countdown(entry.airingAt, now) ?? '',
      AiringStatus.live => currentL10n().mediaLive,
      AiringStatus.aired => timeText(entry.airingAt),
    };
    return 'E${entry.episode} · $when';
  }

  /// Not yet aired first, then the ones that aired, each in time order.
  static List<AiringEntry> todayOrder(List<AiringEntry> entries, DateTime now) {
    final sorted = [...entries];
    sorted.sort((a, b) {
      final left = status(a.airingAt, now) == AiringStatus.aired;
      final right = status(b.airingAt, now) == AiringStatus.aired;
      return left == right ? a.airingAt.compareTo(b.airingAt) : (left ? 1 : -1);
    });
    return sorted;
  }

  static String reminderKey(AiringEntry entry) => '${entry.media.id}:${entry.episode}';

  /// "9:30 PM".
  static String timeText(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  static const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  static String weekday(DateTime d) => _weekdays[d.weekday - 1];
  static String shortWeekday(DateTime d) => _weekdays[d.weekday - 1].substring(0, 3);
  static String monthDay(DateTime d) => '${_months[d.month - 1]} ${d.day}';
}

/// Modern Browse's Schedule shelf: its order and badges (iOS `BrowseScheduleLogic`), kept pure for tests.
abstract final class BrowseScheduleLogic {
  static const limit = 30;

  /// Today's episodes still to come (live ones first in time order), then the rest of the week by air time, at most
  /// [limit]. Episodes that already aired drop out.
  static List<({AiringEntry entry, String badge, bool isLive})> slots(List<AiringEntry> entries, DateTime now) {
    final (_, endOfToday) = ScheduleModel.bounds(now);
    final upcoming = [for (final e in entries) if (ScheduleModel.status(e.airingAt, now) != AiringStatus.aired) e]
      ..sort((a, b) => a.airingAt.compareTo(b.airingAt));
    final today = [for (final e in upcoming) if (e.airingAt.isBefore(endOfToday)) e];
    final later = [for (final e in upcoming) if (!e.airingAt.isBefore(endOfToday)) e];
    return [
      for (final e in [...today, ...later].take(limit))
        (entry: e, badge: badge(e.airingAt, now), isLive: ScheduleModel.status(e.airingAt, now) == AiringStatus.live),
    ];
  }

  /// "LIVE", "in 2h 14m" today, "Tomorrow 6:30 PM", "Wed 6:30 PM".
  static String badge(DateTime date, DateTime now) {
    if (ScheduleModel.status(date, now) == AiringStatus.live) return currentL10n().mediaLive;
    final time = ScheduleModel.timeText(date);
    final today = ScheduleModel.startOfDay(now);
    final day = ScheduleModel.startOfDay(date);
    if (day == today) return ScheduleModel.countdown(date, now) ?? time;
    if (day == DateTime(today.year, today.month, today.day + 1)) return currentL10n().mediaTomorrowAt(time);
    return '${ScheduleModel.shortWeekday(date)} $time';
  }
}

/// The week's airing schedule from AniList for Modern Browse (iOS `ModernScheduleStore`): today through six days
/// ahead, adult titles only when Discover shows them, kept for 30 minutes.
final modernScheduleProvider = FutureProvider<List<AiringEntry>>((ref) async {
  final link = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 30), link.close);
  ref.onDispose(timer.cancel);
  final adult = ref.watch(discoverPrefsProvider.select((p) => p.adult));
  final start = ScheduleModel.startOfDay(DateTime.now());
  final end = DateTime(start.year, start.month, start.day + 7);
  final list = await ref.read(aniListClientProvider).schedule(start, end);
  return [for (final e in list) if (adult || !e.media.isAdult) e];
});

/// Episode reminders: a local notification when an episode airs. The platform side is a plugin (wiring:
/// `flutter_local_notifications`); [EpisodeReminderScheduler] is the seam.
abstract interface class EpisodeReminderScheduler {
  /// Asks for permission when needed and schedules a notification at [at]; false when notifications are off.
  Future<bool> schedule({required String id, required String title, required String body, required DateTime at});

  Future<void> cancel(String id);
}

/// The default: notifications are not available until the app wires a scheduler.
class NoReminderScheduler implements EpisodeReminderScheduler {
  const NoReminderScheduler();

  @override
  Future<bool> schedule({required String id, required String title, required String body, required DateTime at}) async =>
      false;

  @override
  Future<void> cancel(String id) async {}
}

final episodeReminderSchedulerProvider = Provider<EpisodeReminderScheduler>((ref) => const NoReminderScheduler());

enum ReminderOutcome { on, off, notificationsOff }
