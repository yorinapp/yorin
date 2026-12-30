import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The chapter "Continue reading" opens (iOS `ContinueReading.Target`).
@immutable
class ContinueReadingTarget {
  const ContinueReadingTarget({required this.mangaId, required this.chapterId, required this.title});
  final int mangaId;
  final int chapterId;
  final String title;

  @override
  bool operator ==(Object other) =>
      other is ContinueReadingTarget &&
      other.mangaId == mangaId &&
      other.chapterId == chapterId &&
      other.title == title;

  @override
  int get hashCode => Object.hash(mangaId, chapterId, title);
}

/// The most recently read manga with something left: its unfinished chapter, or the next unread one after a
/// finished chapter; null when there is none. The history repository implements it (Phase 2); until it is
/// overridden there is nothing to continue.
final continueReadingTargetProvider = Provider<Future<ContinueReadingTarget?> Function()>(
  (ref) =>
      () async => null,
);
