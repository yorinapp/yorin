import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/downloads/media_download_center.dart';
import 'package:yorin/data/downloads/media_download_models.dart';
import 'package:yorin/design/widgets/yorin_menu.dart';
import 'package:yorin/features/downloads/media_downloads_screen.dart';

class _Center extends Fake implements MediaDownloadCenter {}

MediaDownloadItem _item(MediaDownloadPhase phase, {String? error}) => MediaDownloadItem(
      episodeId: 1,
      mediaId: 2,
      sourceId: 3,
      mediaTitle: 'Show',
      mediaKind: 0,
      episodeTitle: 'E1',
      episodeNumber: 1,
      episodeUrl: 'u',
      queuedAt: 0,
      phase: phase,
      error: error,
    );

List<String> _labels(List<YorinMenuEntry> entries) => [
      for (final e in entries)
        switch (e) {
          YorinMenuAction(:final label) => label,
          YorinMenuHeader(:final text) => '# $text',
          _ => '-',
        },
    ];

void main() {
  final center = _Center();
  void choose() {}
  void play() {}

  test('iOS MediaDownloadActions: each phase its actions', () {
    expect(_labels(mediaDownloadActionEntries(center, _item(MediaDownloadPhase.preparing))), ['Cancel download']);
    expect(_labels(mediaDownloadActionEntries(center, _item(MediaDownloadPhase.downloading))), ['Pause', 'Cancel download']);
    expect(_labels(mediaDownloadActionEntries(center, _item(MediaDownloadPhase.waiting))), ['Pause', 'Cancel download']);
    expect(_labels(mediaDownloadActionEntries(center, _item(MediaDownloadPhase.paused))), ['Resume', 'Cancel download']);
    expect(_labels(mediaDownloadActionEntries(center, _item(MediaDownloadPhase.downloaded))), ['Delete download']);
    expect(
      _labels(mediaDownloadActionEntries(center, _item(MediaDownloadPhase.downloaded), play: play)),
      ['Play', 'Delete download'],
    );
  });

  test('a failed download: the error as the header, Retry, another source, Cancel', () {
    expect(
      _labels(mediaDownloadActionEntries(center, _item(MediaDownloadPhase.failed, error: 'No stream'), chooseSource: choose)),
      ['# No stream', 'Retry', 'Download from another source…', 'Cancel download'],
    );
    expect(
      _labels(mediaDownloadActionEntries(center, _item(MediaDownloadPhase.failed))),
      ['# Download failed', 'Retry', 'Cancel download'],
    );
  });
}
