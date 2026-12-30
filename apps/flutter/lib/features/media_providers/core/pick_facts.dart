import '../../../domain/media/media.dart';
import 'torrent_models.dart';

/// What the picker's chips filter on, for each kind of add-on row (`StreamPicker.facts(_ pick:, anime:)`).
abstract final class PickFacts {
  /// An add-on row's facts: web streams by their text, TorBox-cached torrents as Debrid, torrents as P2P.
  static StreamFacts of(StremioPick pick, {required bool anime}) => switch (pick) {
    WebPick(:final item) => StreamPicker.facts(item.stream, text: [item.detail, item.filename], anime: anime),
    TorBoxPick(:final torrent) => _torrent(torrent, PickerKind.debrid, anime),
    TorrentPick(:final torrent) => _torrent(torrent, PickerKind.p2p, anime),
  };

  static StreamFacts _torrent(StremioTorrent torrent, PickerKind kind, bool anime) => StreamPicker.torrentFacts(
    kind: kind,
    anime: anime,
    addonName: torrent.addonName,
    quality: torrent.quality,
    name: torrent.name,
    detail: torrent.detail,
    filename: torrent.filename,
  );
}
