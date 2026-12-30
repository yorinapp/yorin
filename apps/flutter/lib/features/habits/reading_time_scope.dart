/// Counts reading time while a reader is on screen (iOS `ReaderModel`'s `ReadingClock`): starts when the reader
/// opens, counts each touch, key or scroll as a page turn, stops while the app is in the background and saves when
/// the reader closes, plus once a minute so a crash loses little.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import 'reading_time_recorder.dart';

class ReadingTimeScope extends ConsumerStatefulWidget {
  const ReadingTimeScope({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<ReadingTimeScope> createState() => _ReadingTimeScopeState();
}

class _ReadingTimeScopeState extends ConsumerState<ReadingTimeScope> {
  ReadingTimeRecorder? _recorder;
  AppLifecycleListener? _lifecycle;
  Timer? _flush;

  @override
  void initState() {
    super.initState();
    // Incognito reading leaves no trace, the time included (iOS skips the clock too).
    final incognito = ref.read(settingsStoreProvider).value?.get(SettingKeys.incognitoMode) ?? false;
    if (incognito) return;
    try {
      _recorder = ReadingTimeRecorder(ref.read(statsRepositoryProvider))..resume();
    } catch (_) {
      return; // No database yet (tests).
    }
    _lifecycle = AppLifecycleListener(onPause: () => _recorder?.pause(), onResume: () => _recorder?.resume());
    _flush = Timer.periodic(const Duration(minutes: 1), (_) => _safe(() => _recorder?.flush()));
  }

  void _safe(void Function() work) {
    try {
      work();
    } catch (_) {
      // The database closed under us; nothing to save then.
    }
  }

  void _activity() => _recorder?.activity();

  @override
  void dispose() {
    _flush?.cancel();
    _lifecycle?.dispose();
    _safe(() => _recorder?.pause());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_recorder == null) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerUp: (_) => _activity(),
      onPointerSignal: (_) => _activity(),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, _) {
          _activity();
          return KeyEventResult.ignored;
        },
        child: widget.child,
      ),
    );
  }
}
