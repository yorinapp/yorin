import 'dart:typed_data';

import '../wire.dart';

/// The wire layout shared by manga, anime and novel tracks: 1 syncId and 2 libraryId always
/// written (Mihon and J2K declare libraryId without a default and reject a track without it),
/// 3 the old 32-bit media id (read only), 4–12, and 100 the media id.
class TrackFields {
  TrackFields({
    required this.syncId,
    required this.libraryId,
    required this.mediaId,
    required this.trackingUrl,
    required this.title,
    required this.last,
    required this.total,
    required this.score,
    required this.status,
    required this.started,
    required this.finished,
    required this.isPrivate,
  });

  final int syncId, libraryId, mediaId, total, status, started, finished;
  final String trackingUrl, title;
  final double last, score;
  final bool isPrivate;

  /// [readLegacyId] is false for novel tracks, whose field 3 is reserved.
  factory TrackFields.decode(List<int> bytes, {bool readLegacyId = true}) {
    var syncId = 0,
        libraryId = 0,
        mediaId = 0,
        legacyId = 0,
        total = 0,
        status = 0;
    var started = 0, finished = 0;
    var trackingUrl = '', title = '';
    var last = 0.0, score = 0.0;
    var isPrivate = false;
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          syncId = r.readInt();
        case 2:
          libraryId = r.readInt();
        case 3 when readLegacyId:
          legacyId = r.readInt();
        case 4:
          trackingUrl = r.readString();
        case 5:
          title = r.readString();
        case 6:
          last = r.readFloat();
        case 7:
          total = r.readInt();
        case 8:
          score = r.readFloat();
        case 9:
          status = r.readInt();
        case 10:
          started = r.readInt();
        case 11:
          finished = r.readInt();
        case 12:
          isPrivate = r.readBool();
        case 100:
          mediaId = r.readInt();
        default:
          r.skip();
      }
    }
    return TrackFields(
      syncId: syncId,
      libraryId: libraryId,
      mediaId: mediaId == 0 ? legacyId : mediaId,
      trackingUrl: trackingUrl,
      title: title,
      last: last,
      total: total,
      score: score,
      status: status,
      started: started,
      finished: finished,
      isPrivate: isPrivate,
    );
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeInt(1, syncId, always: true);
    w.writeInt(2, libraryId, always: true);
    w.writeString(4, trackingUrl);
    w.writeString(5, title);
    w.writeFloat(6, last);
    w.writeInt(7, total);
    w.writeFloat(8, score);
    w.writeInt(9, status);
    w.writeInt(10, started);
    w.writeInt(11, finished);
    w.writeBool(12, isPrivate);
    w.writeInt(100, mediaId);
  });
}
