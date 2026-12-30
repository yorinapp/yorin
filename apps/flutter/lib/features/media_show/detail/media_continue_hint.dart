/// "Continue at 12:31 · iPad" on a title page (port of `WatchContinueHint` and `WatchPositionSync.hint(from:)`):
/// what an account device is playing now, when that episode is here, past its first seconds.
library;

import '../../../data/account/cloud_row.dart' show CloudKeys, CloudMediaKind;
import '../../../data/account/continue_on.dart';
import '../../../data/db/media_records.dart';
import '../../../l10n/l10n.dart';

class WatchContinueHint {
  const WatchContinueHint({
    required this.episodeId,
    required this.episodeNumber,
    required this.positionMs,
    required this.deviceName,
    required this.updatedAt,
    this.savesPosition = false,
  });

  final int episodeId;
  final double episodeNumber;
  final int positionMs;
  final String deviceName;
  final int updatedAt;

  /// From a Continue on record: this device doesn't have the position yet, so continuing saves it first.
  final bool savesPosition;

  /// "Continue at 12:31 · iPad".
  String get text => textIn(currentL10n());

  String textIn(L10n l10n) => l10n.mediaContinueAt(clock(positionMs), deviceName);

  /// "12:31", "1:02:05".
  static String clock(int ms) {
    final total = ms < 0 ? 0 : ms ~/ 1000;
    final hours = total ~/ 3600;
    final minutes = total % 3600 ~/ 60;
    final seconds = total % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:${two(minutes)}:${two(seconds)}' : '$minutes:${two(seconds)}';
  }

  /// Continue on: the account's now-playing record for the title as a hint, when its episode is here. The position
  /// runs on for a playing video. [offset] is the server clock minus this device's.
  static WatchContinueHint? fromRecord(
    NowPlayingRecord record, {
    required MediaRecord media,
    required List<MediaEpisodeRecord> episodes,
    required int nowMs,
    required int offset,
  }) {
    if (record.kind != NowPlayingKind.media || record.state == NowPlayingState.finished) return null;
    final kind = CloudMediaKind.fromCode(media.kind.code);
    final episode = episodes.where((e) {
      final key = CloudKeys.episode(kind: kind, season: e.seasonNumber, mediaSeason: media.seasonNumber, number: e.episodeNumber);
      return key == record.unitKey;
    }).firstOrNull;
    final id = episode?.id;
    if (episode == null || id == null) return null;
    final position = ContinueOn.estimatedPosition(record, nowMs);
    if (position < 5000) return null;
    return WatchContinueHint(
      episodeId: id,
      episodeNumber: episode.episodeNumber,
      positionMs: position,
      deviceName: record.deviceName,
      updatedAt: record.at - offset,
      savesPosition: true,
    );
  }
}
