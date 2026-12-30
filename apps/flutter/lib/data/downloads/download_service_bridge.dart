/// The Android download foreground service (`DownloadBridge.kt`, channel `app.yorin/download_service`): while chapters
/// or episodes download, a `dataSync` foreground service keeps the process alive and shows the progress notification
/// with Pause / Resume / Cancel all (native `DownloadNotifier`, `DownloadWorker`). Dart owns the numbers and texts.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../settings/setting_keys.dart';
import '../settings/settings_providers.dart';
import 'chapter_download_manager.dart';
import 'download_providers.dart';
import 'media_download_center.dart';
import 'media_download_models.dart';

/// What the service shows.
class DownloadServiceState {
  const DownloadServiceState({required this.title, this.text, this.progress = 0, this.max = 0, this.paused = false});
  final String title;
  final String? text;
  final int progress;
  final int max;
  final bool paused;

  @override
  bool operator ==(Object other) =>
      other is DownloadServiceState &&
      other.title == title &&
      other.text == text &&
      other.progress == progress &&
      other.max == max &&
      other.paused == paused;

  @override
  int get hashCode => Object.hash(title, text, progress, max, paused);
}

/// The notification for the chapter queue [snapshot] and the unfinished episodes [media], or null when nothing runs.
/// [hideContent] is native `hide_notification_content`: no titles.
DownloadServiceState? downloadServiceStateFor(
  ChapterDownloadSnapshot snapshot,
  List<MediaDownloadItem> media, {
  bool hideContent = false,
  L10n? l10n,
}) {
  final text = l10n ?? currentL10n();
  final chapters = snapshot.queue;
  final episodes = [
    for (final m in media)
      if (m.phase == MediaDownloadPhase.downloading || m.phase == MediaDownloadPhase.queued || m.phase == MediaDownloadPhase.preparing) m,
  ];
  if (chapters.isEmpty && episodes.isEmpty) return null;
  final chapterPaused = chapters.isNotEmpty && chapters.every((i) => i.phase == ChapterDownloadPhase.paused || i.phase == ChapterDownloadPhase.failed);
  if (chapterPaused && episodes.isEmpty) {
    // Only failed items left is the error notification's business, not a running service.
    if (chapters.every((i) => i.phase == ChapterDownloadPhase.failed)) return null;
    return DownloadServiceState(title: text.notifyDownloadsPaused, text: text.notifyDownloadsPausedInfo, paused: true);
  }
  final current = chapters.where((i) => i.phase == ChapterDownloadPhase.downloading).firstOrNull;
  if (current != null) {
    final pages = text.notifyDownloadingPages(current.done, current.total);
    if (hideContent) {
      return DownloadServiceState(title: text.notifyDownloadingQueue(chapters.length + episodes.length), progress: current.done, max: current.total);
    }
    return DownloadServiceState(
      title: _chop('${_chop(current.manga.title, 15)} - ${current.chapter.name}', 30),
      text: pages,
      progress: current.done,
      max: current.total,
    );
  }
  final episode = episodes.where((i) => i.phase == MediaDownloadPhase.downloading).firstOrNull ?? episodes.firstOrNull;
  if (episode != null) {
    final percent = (episode.progress * 100).round();
    return DownloadServiceState(
      title: hideContent ? text.notifyDownloadingQueue(chapters.length + episodes.length) : _chop(episode.mediaTitle, 30),
      text: hideContent ? null : text.coreDownloadDownloadingPercent(percent),
      progress: percent,
      max: 100,
    );
  }
  return DownloadServiceState(title: text.notifyDownloadingQueue(chapters.length), max: 0);
}

String _chop(String s, int n) => s.length <= n ? s : '${s.substring(0, n - 1)}…';

/// The platform side; a fake in tests.
abstract interface class DownloadServicePort {
  Future<void> update(DownloadServiceState state, {required String channelName, required String pause, required String resume, required String cancel});
  Future<void> stop();
  void onAction(void Function(String name) handler);
}

class ChannelDownloadServicePort implements DownloadServicePort {
  ChannelDownloadServicePort() : _channel = const MethodChannel('app.yorin/download_service');
  final MethodChannel _channel;

  @override
  Future<void> update(DownloadServiceState state, {required String channelName, required String pause, required String resume, required String cancel}) =>
      _channel.invokeMethod('update', {
        'title': state.title,
        'text': state.text,
        'progress': state.progress,
        'max': state.max,
        'paused': state.paused,
        'channelName': channelName,
        'pauseLabel': pause,
        'resumeLabel': resume,
        'cancelLabel': cancel,
      });

  @override
  Future<void> stop() => _channel.invokeMethod('stop');

  @override
  void onAction(void Function(String name) handler) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'action') handler((call.arguments as Map)['name'] as String);
    });
  }
}

/// Runs the service for the queues; null off Android. Watch once at startup.
final downloadServiceBridgeProvider = Provider<DownloadServiceBridge?>((ref) {
  if (!Platform.isAndroid) return null;
  final bridge = DownloadServiceBridge(
    port: ChannelDownloadServicePort(),
    manager: ref.watch(chapterDownloadManagerProvider),
    media: () => ref.read(mediaDownloadCenterProvider).value,
    hideContent: () => ref.read(settingsStoreProvider).value?.get(SettingKeys.hideNotificationContent) ?? false,
  )..start();
  ref.listen(mediaDownloadCenterProvider, (_, next) => next.whenData(bridge.watchMedia));
  ref.onDispose(bridge.dispose);
  return bridge;
});

class DownloadServiceBridge {
  DownloadServiceBridge({required this.port, required this.manager, required this.media, required this.hideContent});

  final DownloadServicePort port;
  final ChapterDownloadManager manager;
  final MediaDownloadCenter? Function() media;
  final bool Function() hideContent;

  StreamSubscription<ChapterDownloadSnapshot>? _chapters;
  StreamSubscription<void>? _episodes;
  DownloadServiceState? _last;
  Timer? _timer;
  var _running = false;

  void start() {
    port.onAction(_action);
    _chapters = manager.changes.listen((_) => _schedule());
    watchMedia(media());
  }

  void watchMedia(MediaDownloadCenter? center) {
    if (center == null) return;
    _episodes?.cancel();
    _episodes = center.changes.listen((_) => _schedule());
    _schedule();
  }

  void _action(String name) {
    final center = media();
    switch (name) {
      case 'pause':
        manager.pauseAll();
        center?.pauseAll();
      case 'resume':
        manager.resumeAll();
        center?.resumeAll();
      case 'cancel':
        manager.clearQueue();
        center?.pauseAll();
    }
    _schedule(immediately: true);
  }

  /// Progress comes for every page: show it about once a second, as native does.
  void _schedule({bool immediately = false}) {
    if (immediately) {
      _timer?.cancel();
      _timer = null;
      unawaited(_push());
      return;
    }
    _timer ??= Timer(const Duration(milliseconds: 800), () {
      _timer = null;
      unawaited(_push());
    });
  }

  Future<void> _push() async {
    final l10n = currentL10n();
    final state = downloadServiceStateFor(manager.snapshot, media()?.active ?? const [], hideContent: hideContent(), l10n: l10n);
    if (state == _last) return;
    _last = state;
    try {
      if (state == null) {
        if (_running) await port.stop();
        _running = false;
      } else {
        await port.update(
          state,
          channelName: l10n.notifyChannelDownloaderProgress,
          pause: l10n.notifyActionPause,
          resume: l10n.notifyActionResume,
          cancel: l10n.notifyActionCancelAll,
        );
        _running = true;
      }
    } on PlatformException {
      // No service (a launch Android refused): the queue still runs while the process lives.
    } on MissingPluginException {
      // A host without the channel (tests).
    }
  }

  void dispose() {
    _timer?.cancel();
    _chapters?.cancel();
    _episodes?.cancel();
  }
}
